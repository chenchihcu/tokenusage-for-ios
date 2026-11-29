import { Env, ProviderQuotaRecord, ModelCatalogItem } from './env';
import { securityHeaders as allowlistedHeaders } from '../shared/cors';
import {
  CatalogAuditSnapshot,
  CURATED_FRONTIER_FALLBACK,
  purgeDeprecatedModels,
  refreshOfficialCatalog,
} from '../server/catalog/officialMonitor';

export { purgeDeprecatedModels };
export const ACTIVE_FRONTIER_MODELS: ModelCatalogItem[] = CURATED_FRONTIER_FALLBACK;


/** Constant-time check of `Authorization: Bearer <secret>` (hashing first equalises lengths). */
async function bearerMatches(request: Request, secret: string): Promise<boolean> {
  const header = request.headers.get('Authorization') ?? '';
  const given = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
  const encoder = new TextEncoder();
  const [a, b] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(given)),
    crypto.subtle.digest('SHA-256', encoder.encode(secret)),
  ]);
  const subtle = crypto.subtle as SubtleCrypto & {
    timingSafeEqual(a: ArrayBuffer, b: ArrayBuffer): boolean;
  };
  return given.length > 0 && subtle.timingSafeEqual(a, b);
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);

    // 1. 安全標頭。只反射允許的 App / 開發 origin，不使用 *。
    const securityHeaders = {
      ...allowlistedHeaders(request.headers.get('Origin')),
      'X-Request-Id': crypto.randomUUID(),
    };

    if (request.method === 'OPTIONS') {
      return new Response(null, { headers: securityHeaders });
    }

    if (url.pathname === '/api/antigravity/refresh' && ['GET', 'POST'].includes(request.method)) {
      const js = (body: object, status = 200) => new Response(JSON.stringify(body), {
        status,
        headers: { ...securityHeaders, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
      });
      if (!env.ANTIGRAVITY_REFRESH_TOKEN || !env.SYNC_TOKEN || !env.DB) {
        return js({ error: 'Refresh unavailable' }, 503);
      }
      const phone = request.method === 'POST';
      const secret = phone ? env.ANTIGRAVITY_REFRESH_TOKEN : env.SYNC_TOKEN;
      if (!(await bearerMatches(request, secret))) return js({ error: 'Unauthorized' }, 401);

      try {
        if (phone) {
          const now = new Date();
          const cutoff = new Date(now.getTime() - 60_000).toISOString();
          await env.DB.prepare(`
            INSERT INTO antigravity_refresh (singleton, requested_at) VALUES (1, ?)
            ON CONFLICT(singleton) DO UPDATE SET requested_at = excluded.requested_at
            WHERE antigravity_refresh.requested_at <= ?
          `).bind(now.toISOString(), cutoff).run();
        }
        const row = await env.DB.prepare(
          'SELECT requested_at FROM antigravity_refresh WHERE singleton = 1'
        ).first<{ requested_at: string }>();
        return js({ requested_at: row?.requested_at ?? null }, phone ? 202 : 200);
      } catch {
        return js({ error: 'Refresh unavailable' }, 503);
      }
    }

    // 3. API 路由: 取得各 AI 平台額度清單 (GET /api/quotas)
    if (url.pathname === '/api/quotas' && request.method === 'GET') {
      try {
        let quotas: ProviderQuotaRecord[] = [];
        if (env.DB) {
          try {
            const res = await env.DB.prepare('SELECT * FROM provider_quotas').all<ProviderQuotaRecord>();
            if (res.results && res.results.length > 0) {
              quotas = res.results;
            }
          } catch {
            // D1 連線或欄位異常時優雅降級
          }
        }

        // No built-in sample rows: an empty table returns an empty list, and the app says 「尚無額度資料」.

        const bodyStr = JSON.stringify({ success: true, data: quotas });
        
        // ETag 支援與 304 快取加速
        const etag = `"${Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(bodyStr)))).slice(0, 8).map(b => b.toString(16).padStart(2, '0')).join('')}"`;
        if (request.headers.get('If-None-Match') === etag) {
          return new Response(null, { status: 304, headers: { ...securityHeaders, ETag: etag } });
        }

        return new Response(bodyStr, {
          headers: {
            ...securityHeaders,
            'Content-Type': 'application/json',
            'ETag': etag,
            'Cache-Control': 'public, max-age=5'
          }
        });
      } catch (err: any) {
        return new Response(JSON.stringify({ success: false, error: err.message }), {
          status: 500,
          headers: { ...securityHeaders, 'Content-Type': 'application/json' }
        });
      }
    }

    // 4. API 路由: 本機同步推播端點 (POST /api/quotas/sync)
    if (url.pathname === '/api/quotas/sync' && request.method === 'POST') {
      // The phone shows whatever is stored here, so writes need the secret once it is set.
      if (env.SYNC_TOKEN && !(await bearerMatches(request, env.SYNC_TOKEN))) {
        return new Response(JSON.stringify({ success: false, error: 'Unauthorized' }), {
          status: 401,
          headers: { ...securityHeaders, 'Content-Type': 'application/json' }
        });
      }
      try {
        const payload = await request.json() as { quotas?: ProviderQuotaRecord[] };
        const items = payload.quotas || [];
        if (!Array.isArray(items) || items.length === 0) {
          return new Response(JSON.stringify({ success: false, error: 'Empty quotas payload' }), {
            status: 400,
            headers: { ...securityHeaders, 'Content-Type': 'application/json' }
          });
        }

        if (env.DB) {
          for (const item of items) {
            await env.DB.prepare(`
              INSERT OR REPLACE INTO provider_quotas (
                provider_id, name, plan_name, total_quota, used_quota, remaining_percent, reset_time, status, metrics_json, token_pools_json, fetched_at, updated_at
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
            `).bind(
              item.provider_id,
              item.name,
              item.plan_name,
              item.total_quota,
              item.used_quota,
              item.remaining_percent,
              item.reset_time,
              item.status || 'active',
              item.metrics_json || null,
              item.token_pools_json || null,
              item.fetched_at || new Date().toISOString()
            ).run();
          }
        }

        return new Response(JSON.stringify({ success: true, count: items.length }), {
          headers: { ...securityHeaders, 'Content-Type': 'application/json' }
        });
      } catch (err: any) {
        return new Response(JSON.stringify({ success: false, error: err.message }), {
          status: 500,
          headers: { ...securityHeaders, 'Content-Type': 'application/json' }
        });
      }
    }

    // 5. API 路由: 讀取或同步官方模型型錄 (GET /api/models/catalog, POST /api/models/sync)
    if (
      (url.pathname === '/api/models/catalog' && request.method === 'GET') ||
      (url.pathname === '/api/models/sync' && request.method === 'POST')
    ) {
      try {
        const force = request.method === 'POST' || url.searchParams.get('force') === 'true';
        if (force && env.SYNC_TOKEN && !(await bearerMatches(request, env.SYNC_TOKEN))) {
          return new Response(JSON.stringify({ success: false, error: 'Unauthorized' }), {
            status: 401,
            headers: { ...securityHeaders, 'Content-Type': 'application/json' },
          });
        }
        const WEEKLY_MS = 7 * 86_400_000;
        let snapshot: CatalogAuditSnapshot | null = null;

        if (env.KV_CATALOG) {
          const raw = await env.KV_CATALOG.get('catalog:latest', 'json');
          if (raw && typeof raw === 'object' && Array.isArray((raw as CatalogAuditSnapshot).models)) {
            snapshot = raw as CatalogAuditSnapshot;
          }
        }

        const isStale =
          !snapshot ||
          !snapshot.fetchedAt ||
          Date.now() - Date.parse(snapshot.fetchedAt) >= WEEKLY_MS;

        if (force || isStale || !snapshot) {
          snapshot = await refreshOfficialCatalog(env, snapshot);
          if (env.KV_CATALOG) {
            await env.KV_CATALOG.put('catalog:latest', JSON.stringify(snapshot), { expirationTtl: 14 * 86400 });
            await env.KV_CATALOG.put(
              'catalog:audit_log',
              JSON.stringify({
                fetchedAt: snapshot.fetchedAt,
                verifiedDate: snapshot.verifiedDate,
                count: snapshot.models.length,
                added: snapshot.added,
                removed: snapshot.removed,
                sources: snapshot.sources,
                errors: snapshot.errors,
              }),
              { expirationTtl: 30 * 86400 }
            );
          }
        } else {
          snapshot = { ...snapshot, models: purgeDeprecatedModels(snapshot.models) };
        }

        return new Response(
          JSON.stringify({
            success: true,
            count: snapshot.models.length,
            fetchedAt: snapshot.fetchedAt,
            verifiedDate: snapshot.verifiedDate,
            added: snapshot.added,
            removed: snapshot.removed,
            sources: snapshot.sources,
            models: snapshot.models,
          }),
          {
            headers: { ...securityHeaders, 'Content-Type': 'application/json' },
          }
        );
      } catch (err: any) {
        return new Response(JSON.stringify({ success: false, error: err.message }), {
          status: 500,
          headers: { ...securityHeaders, 'Content-Type': 'application/json' },
        });
      }
    }

    // 6. 靜態資源前端託管 (Cloudflare Workers Static Assets)
    if (env.ASSETS) {
      return env.ASSETS.fetch(request);
    }

    return new Response('OpenTokenUsage Edge Worker Active', {
      headers: { ...securityHeaders, 'Content-Type': 'text/plain; charset=utf-8' }
    });
  },

  async scheduled(_event: ScheduledEvent, env: Env, ctx: ExecutionContext): Promise<void> {
    ctx.waitUntil(
      (async () => {
        let previous: CatalogAuditSnapshot | null = null;
        if (env.KV_CATALOG) {
          const raw = await env.KV_CATALOG.get('catalog:latest', 'json');
          if (raw && typeof raw === 'object' && Array.isArray((raw as CatalogAuditSnapshot).models)) {
            previous = raw as CatalogAuditSnapshot;
          }
        }
        const snapshot = await refreshOfficialCatalog(env, previous);
        if (env.KV_CATALOG) {
          await env.KV_CATALOG.put('catalog:latest', JSON.stringify(snapshot), { expirationTtl: 14 * 86400 });
          await env.KV_CATALOG.put(
            'catalog:audit_log',
            JSON.stringify({
              fetchedAt: snapshot.fetchedAt,
              verifiedDate: snapshot.verifiedDate,
              count: snapshot.models.length,
              added: snapshot.added,
              removed: snapshot.removed,
              sources: snapshot.sources,
              errors: snapshot.errors,
            }),
            { expirationTtl: 30 * 86400 }
          );
        }
      })()
    );
  }
};
