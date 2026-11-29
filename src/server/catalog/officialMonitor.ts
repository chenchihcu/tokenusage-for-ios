import type { Env, ModelCatalogItem } from '../../worker/env';

export type VendorSyncStatus = 'ok' | 'missing_key' | 'error' | 'curated';

export interface CatalogAuditSnapshot {
  fetchedAt: string;
  verifiedDate: string;
  models: ModelCatalogItem[];
  added: string[];
  removed: string[];
  sources: Record<ModelCatalogItem['provider'], VendorSyncStatus>;
  errors?: Partial<Record<ModelCatalogItem['provider'], string>>;
}

const SSRF_ALLOWED_DOMAINS = [
  'generativelanguage.googleapis.com',
  'api.openai.com',
  'api.x.ai',
  'api.anthropic.com',
  'api2.cursor.sh',
];

export function validateUpstreamUrl(targetUrl: string): boolean {
  try {
    const url = new URL(targetUrl);
    if (
      url.hostname === 'localhost' ||
      url.hostname === '127.0.0.1' ||
      url.hostname.startsWith('192.168.') ||
      url.hostname.startsWith('10.') ||
      url.hostname.startsWith('172.')
    ) {
      return false;
    }
    return SSRF_ALLOWED_DOMAINS.includes(url.hostname);
  } catch {
    return false;
  }
}

const DEPRECATED_OR_NON_AGENT_PATTERNS: RegExp[] = [
  /gpt-3\.5/i,
  /gpt-4(?!o|$)/i,
  /^gpt-4o/i,
  /^o1/i,
  /^o3-mini/i,
  /davinci|babbage|curie|ada/i,
  /claude-[12]/i,
  /claude-3-/i,
  /gemini-1\./i,
  /gemini-2\.0/i,
  /grok-[123]\b/i,
  /(audio|realtime|tts|transcribe|image|search|embedding|moderation|computer-use|instruct|ft:|-exp\b|thinking-exp)/i,
];

const ALIAS_DROPPED_IDS = new Set<string>([
  'gpt-5.6',
  'gpt-5.5-cyber',
  'gemini-3.5-flash',
  'gemini-3.7-flash',
]);

export function isModelActiveForAgent(id: string, provider?: ModelCatalogItem['provider']): boolean {
  const lower = id.toLowerCase();
  if (ALIAS_DROPPED_IDS.has(lower)) return false;
  if (DEPRECATED_OR_NON_AGENT_PATTERNS.some((p) => p.test(lower))) return false;

  const numMatch = lower.match(/\d+(?:\.\d+)?/);
  const ver = numMatch ? parseFloat(numMatch[0]) : 0;

  const resolvedProvider: ModelCatalogItem['provider'] | undefined =
    provider ??
    (lower.startsWith('claude-')
      ? 'Anthropic'
      : lower.startsWith('gpt-') || lower.includes('codex')
        ? 'OpenAI'
        : lower.startsWith('gemini-')
          ? 'Google'
          : lower.startsWith('grok-')
            ? 'xAI'
            : lower.startsWith('cursor-')
              ? 'Cursor'
              : undefined);

  switch (resolvedProvider) {
    case 'Anthropic':
      return lower.startsWith('claude-') && ver >= 4;
    case 'OpenAI':
      if (lower.includes('codex')) return true;
      return lower.startsWith('gpt-') && ver >= 5;
    case 'Google':
      return lower.startsWith('gemini-') && ver >= 2.5;
    case 'xAI':
      return lower.startsWith('grok-') && ver >= 4;
    case 'Cursor':
      return true;
    default:
      return false;
  }
}

export function purgeDeprecatedModels(models: ModelCatalogItem[]): ModelCatalogItem[] {
  return models.filter(
    (m) => m.status === 'active' && isModelActiveForAgent(m.id, m.provider)
  );
}

interface ModelOverride {
  name?: string;
  context_window?: number;
  supports_live?: boolean;
  supports_thinking?: boolean;
  thinking_budget_max?: number;
  cost_per_m_input?: number;
  cost_per_m_output?: number;
}

const MODEL_OVERRIDES: Record<string, ModelOverride> = {
  'gpt-6.2-astra': {
    name: 'GPT-6.2 Astra (Frontier Reasoning)',
    context_window: 1_050_000,
    supports_thinking: true,
    thinking_budget_max: 65536,
    cost_per_m_input: 2.5,
    cost_per_m_output: 10.0,
  },
  'gpt-6.2-sol': {
    name: 'GPT-6.2 Sol (Workhorse Coding)',
    context_window: 1_050_000,
    supports_thinking: true,
    thinking_budget_max: 32768,
    cost_per_m_input: 1.25,
    cost_per_m_output: 5.0,
  },
  'gpt-6.1-terra': {
    name: 'GPT-6.1 Terra',
    context_window: 1_050_000,
    supports_thinking: true,
    thinking_budget_max: 32768,
    cost_per_m_input: 1.25,
    cost_per_m_output: 5.0,
  },
  'gpt-6-luna': {
    name: 'GPT-6 Luna',
    context_window: 1_050_000,
    supports_thinking: false,
    cost_per_m_input: 0.1,
    cost_per_m_output: 0.4,
  },
  'gpt-6.1-sol': {
    name: 'GPT-6.1 Sol (Workhorse Coding)',
    context_window: 128_000,
    supports_thinking: true,
    thinking_budget_max: 32768,
    cost_per_m_input: 1.25,
    cost_per_m_output: 5.0,
  },
  'gpt-6-astra': {
    name: 'GPT-6 Astra (Frontier Intelligence)',
    context_window: 200_000,
    supports_thinking: true,
    thinking_budget_max: 65536,
    cost_per_m_input: 2.5,
    cost_per_m_output: 10.0,
  },
  'gemini-3.8-flash': {
    name: 'Gemini 3.8 Flash (High Reasoning)',
    context_window: 1_000_000,
    supports_thinking: true,
    thinking_budget_max: 65536,
    cost_per_m_input: 0.075,
    cost_per_m_output: 0.3,
  },
  'gemini-3.8-live': {
    name: 'Gemini 3.8 Live (Audio & Vision Stream)',
    context_window: 2_000_000,
    supports_live: true,
    supports_thinking: true,
    thinking_budget_max: 32768,
    cost_per_m_input: 0.125,
    cost_per_m_output: 0.5,
  },
  'claude-fable-5-1': {
    name: 'Claude Fable 5.1 (Long-Running Agent)',
    context_window: 1_000_000,
    supports_thinking: true,
    thinking_budget_max: 64000,
    cost_per_m_input: 4.0,
    cost_per_m_output: 20.0,
  },
  'claude-sonnet-4-5': {
    name: 'Claude Sonnet 4.5 (Hybrid Thinking)',
    context_window: 200_000,
    supports_thinking: true,
    thinking_budget_max: 64000,
    cost_per_m_input: 3.0,
    cost_per_m_output: 15.0,
  },
  'grok-4.5': {
    name: 'Grok 4.5 Full Reasoning',
    context_window: 128_000,
    supports_thinking: true,
    thinking_budget_max: 32768,
    cost_per_m_input: 0.5,
    cost_per_m_output: 2.0,
  },
};

export const CURATED_FRONTIER_FALLBACK: ModelCatalogItem[] = [
  // OpenAI (Codex)
  {
    id: 'gpt-6.2-astra',
    name: 'GPT-6.2 Astra (Frontier Reasoning)',
    provider: 'OpenAI',
    context_window: 1_050_000,
    supports_live: false,
    supports_thinking: true,
    thinking_budget_max: 65536,
    cost_per_m_input: 2.5,
    cost_per_m_output: 10.0,
    status: 'active',
    verified_date: '2026-11-28',
    source: 'curated',
  },
  {
    id: 'gpt-6.2-sol',
    name: 'GPT-6.2 Sol (Workhorse Coding)',
    provider: 'OpenAI',
    context_window: 1_050_000,
    supports_live: false,
    supports_thinking: true,
    thinking_budget_max: 32768,
    cost_per_m_input: 1.25,
    cost_per_m_output: 5.0,
    status: 'active',
    verified_date: '2026-11-28',
    source: 'curated',
  },
  {
    id: 'gpt-5-codex',
    name: 'GPT-5 Codex (Agentic Coding)',
    provider: 'OpenAI',
    context_window: 200_000,
    supports_live: false,
    supports_thinking: true,
    thinking_budget_max: 32768,
    cost_per_m_input: 1.25,
    cost_per_m_output: 10.0,
    status: 'active',
    verified_date: '2026-11-28',
    source: 'curated',
  },
  // Google (Antigravity)
  {
    id: 'gemini-3.8-flash',
    name: 'Gemini 3.8 Flash (High Reasoning)',
    provider: 'Google',
    context_window: 1_000_000,
    supports_live: false,
    supports_thinking: true,
    thinking_budget_max: 65536,
    cost_per_m_input: 0.075,
    cost_per_m_output: 0.3,
    status: 'active',
    verified_date: '2026-11-28',
    source: 'curated',
  },
  {
    id: 'gemini-3.6-flash',
    name: 'Gemini 3.6 Flash (Agile Workhorse)',
    provider: 'Google',
    context_window: 1_000_000,
    supports_live: false,
    supports_thinking: true,
    thinking_budget_max: 32768,
    cost_per_m_input: 0.075,
    cost_per_m_output: 0.3,
    status: 'active',
    verified_date: '2026-11-28',
    source: 'curated',
  },
  // Anthropic (Claude Code)
  {
    id: 'claude-fable-5-1',
    name: 'Claude Fable 5.1 (Long-Running Agent)',
    provider: 'Anthropic',
    context_window: 1_000_000,
    supports_live: false,
    supports_thinking: true,
    thinking_budget_max: 64000,
    cost_per_m_input: 4.0,
    cost_per_m_output: 20.0,
    status: 'active',
    verified_date: '2026-11-28',
    source: 'curated',
  },
  {
    id: 'claude-sonnet-4-5',
    name: 'Claude Sonnet 4.5 (Hybrid Thinking)',
    provider: 'Anthropic',
    context_window: 200_000,
    supports_live: false,
    supports_thinking: true,
    thinking_budget_max: 64000,
    cost_per_m_input: 3.0,
    cost_per_m_output: 15.0,
    status: 'active',
    verified_date: '2026-11-28',
    source: 'curated',
  },
  // xAI (Grok)
  {
    id: 'grok-4.5',
    name: 'Grok 4.5 Full Reasoning',
    provider: 'xAI',
    context_window: 128_000,
    supports_live: false,
    supports_thinking: true,
    thinking_budget_max: 32768,
    cost_per_m_input: 0.5,
    cost_per_m_output: 2.0,
    status: 'active',
    verified_date: '2026-11-28',
    source: 'curated',
  },
  // Cursor (no public models endpoint)
  {
    id: 'cursor-fast',
    name: 'Cursor Composer (Fast Edit)',
    provider: 'Cursor',
    context_window: 128_000,
    supports_live: false,
    supports_thinking: false,
    cost_per_m_input: 0.0,
    cost_per_m_output: 0.0,
    status: 'active',
    verified_date: '2026-11-28',
    source: 'curated',
  },
  {
    id: 'cursor-agent',
    name: 'Cursor Autonomous Agent',
    provider: 'Cursor',
    context_window: 200_000,
    supports_live: false,
    supports_thinking: true,
    thinking_budget_max: 32768,
    cost_per_m_input: 0.0,
    cost_per_m_output: 0.0,
    status: 'active',
    verified_date: '2026-11-28',
    source: 'curated',
  },
];

function stripDatedDuplicates(models: ModelCatalogItem[]): ModelCatalogItem[] {
  const byProviderAndId = new Set(models.map((m) => `${m.provider}:${m.id}`));
  return models.filter((m) => {
    const match = m.id.match(/-(\d{8}|\d{4}-\d{2}-\d{2})$/);
    if (!match) return true;
    const base = m.id.slice(0, m.id.length - match[0].length);
    return !byProviderAndId.has(`${m.provider}:${base}`);
  });
}

function buildOfficialItem(
  id: string,
  provider: ModelCatalogItem['provider'],
  verifiedDate: string,
  extra?: Partial<ModelCatalogItem>
): ModelCatalogItem {
  const override = MODEL_OVERRIDES[id];
  return {
    id,
    name: override?.name ?? extra?.name ?? id,
    provider,
    context_window: override?.context_window ?? extra?.context_window ?? 200_000,
    supports_live: override?.supports_live ?? extra?.supports_live ?? false,
    supports_thinking: override?.supports_thinking ?? extra?.supports_thinking ?? true,
    thinking_budget_max: override?.thinking_budget_max ?? extra?.thinking_budget_max,
    cost_per_m_input: override?.cost_per_m_input ?? extra?.cost_per_m_input ?? 0,
    cost_per_m_output: override?.cost_per_m_output ?? extra?.cost_per_m_output ?? 0,
    status: 'active',
    verified_date: verifiedDate,
    source: 'official_api',
  };
}

async function fetchWithTimeout(url: string, init: RequestInit, timeoutMs = 10000): Promise<Response> {
  if (!validateUpstreamUrl(url)) {
    throw new Error(`Blocked upstream URL: ${url}`);
  }
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, { ...init, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

async function queryOpenAI(apiKey: string, verifiedDate: string): Promise<ModelCatalogItem[]> {
  const res = await fetchWithTimeout('https://api.openai.com/v1/models', {
    headers: { Authorization: `Bearer ${apiKey}` },
  });
  if (!res.ok) throw new Error(`OpenAI HTTP ${res.status}`);
  const body = (await res.json()) as { data?: Array<{ id: string }> };
  const items: ModelCatalogItem[] = [];
  for (const row of body.data ?? []) {
    if (!row.id || !isModelActiveForAgent(row.id, 'OpenAI')) continue;
    items.push(buildOfficialItem(row.id, 'OpenAI', verifiedDate));
  }
  return items;
}

async function queryAnthropic(apiKey: string, verifiedDate: string): Promise<ModelCatalogItem[]> {
  const res = await fetchWithTimeout('https://api.anthropic.com/v1/models', {
    headers: {
      'x-api-key': apiKey,
      'anthropic-version': '2023-06-01',
    },
  });
  if (!res.ok) throw new Error(`Anthropic HTTP ${res.status}`);
  const body = (await res.json()) as { data?: Array<{ id: string; display_name?: string }> };
  const items: ModelCatalogItem[] = [];
  for (const row of body.data ?? []) {
    if (!row.id || !isModelActiveForAgent(row.id, 'Anthropic')) continue;
    items.push(buildOfficialItem(row.id, 'Anthropic', verifiedDate, { name: row.display_name }));
  }
  return items;
}

async function queryGoogle(apiKey: string, verifiedDate: string): Promise<ModelCatalogItem[]> {
  const url = `https://generativelanguage.googleapis.com/v1beta/models?key=${encodeURIComponent(apiKey)}`;
  const res = await fetchWithTimeout(url, {});
  if (!res.ok) throw new Error(`Google HTTP ${res.status}`);
  const body = (await res.json()) as {
    models?: Array<{
      name: string;
      displayName?: string;
      inputTokenLimit?: number;
      supportedGenerationMethods?: string[];
    }>;
  };
  const items: ModelCatalogItem[] = [];
  for (const row of body.models ?? []) {
    const id = row.name.replace(/^models\//, '');
    const methods = row.supportedGenerationMethods ?? [];
    if (methods.length > 0 && !methods.includes('generateContent')) continue;
    if (!isModelActiveForAgent(id, 'Google')) continue;
    items.push(
      buildOfficialItem(id, 'Google', verifiedDate, {
        name: row.displayName,
        context_window: row.inputTokenLimit,
      })
    );
  }
  return items;
}

async function queryXAI(apiKey: string, verifiedDate: string): Promise<ModelCatalogItem[]> {
  const res = await fetchWithTimeout('https://api.x.ai/v1/models', {
    headers: { Authorization: `Bearer ${apiKey}` },
  });
  if (!res.ok) throw new Error(`xAI HTTP ${res.status}`);
  const body = (await res.json()) as { data?: Array<{ id: string }> };
  const items: ModelCatalogItem[] = [];
  for (const row of body.data ?? []) {
    if (!row.id || !isModelActiveForAgent(row.id, 'xAI')) continue;
    items.push(buildOfficialItem(row.id, 'xAI', verifiedDate));
  }
  return items;
}

export async function refreshOfficialCatalog(
  env: Partial<Env>,
  previous?: CatalogAuditSnapshot | null,
  now = new Date()
): Promise<CatalogAuditSnapshot> {
  const fetchedAt = now.toISOString();
  const verifiedDate = fetchedAt.slice(0, 10);

  const sources: Record<ModelCatalogItem['provider'], VendorSyncStatus> = {
    OpenAI: env.OPENAI_API_KEY ? 'ok' : 'missing_key',
    Anthropic: env.ANTHROPIC_API_KEY ? 'ok' : 'missing_key',
    Google: env.GEMINI_API_KEY ? 'ok' : 'missing_key',
    xAI: env.XAI_API_KEY ? 'ok' : 'missing_key',
    Cursor: 'curated',
  };
  const errors: Partial<Record<ModelCatalogItem['provider'], string>> = {};

  const prevModels = previous?.models ?? CURATED_FRONTIER_FALLBACK;
  const keepFallbackFor = (provider: ModelCatalogItem['provider']) =>
    purgeDeprecatedModels(prevModels.filter((m) => m.provider === provider));

  const results = await Promise.all([
    env.OPENAI_API_KEY
      ? queryOpenAI(env.OPENAI_API_KEY, verifiedDate).catch((err: unknown) => {
          sources.OpenAI = 'error';
          errors.OpenAI = err instanceof Error ? err.message : String(err);
          return keepFallbackFor('OpenAI');
        })
      : Promise.resolve(keepFallbackFor('OpenAI')),
    env.ANTHROPIC_API_KEY
      ? queryAnthropic(env.ANTHROPIC_API_KEY, verifiedDate).catch((err: unknown) => {
          sources.Anthropic = 'error';
          errors.Anthropic = err instanceof Error ? err.message : String(err);
          return keepFallbackFor('Anthropic');
        })
      : Promise.resolve(keepFallbackFor('Anthropic')),
    env.GEMINI_API_KEY
      ? queryGoogle(env.GEMINI_API_KEY, verifiedDate).catch((err: unknown) => {
          sources.Google = 'error';
          errors.Google = err instanceof Error ? err.message : String(err);
          return keepFallbackFor('Google');
        })
      : Promise.resolve(keepFallbackFor('Google')),
    env.XAI_API_KEY
      ? queryXAI(env.XAI_API_KEY, verifiedDate).catch((err: unknown) => {
          sources.xAI = 'error';
          errors.xAI = err instanceof Error ? err.message : String(err);
          return keepFallbackFor('xAI');
        })
      : Promise.resolve(keepFallbackFor('xAI')),
  ]);

  const cursorModels = CURATED_FRONTIER_FALLBACK.filter((m) => m.provider === 'Cursor').map(
    (m) => ({ ...m, verified_date: verifiedDate })
  );

  const combined = stripDatedDuplicates(
    purgeDeprecatedModels([...results.flat(), ...cursorModels])
  ).sort((a, b) => a.provider.localeCompare(b.provider) || a.id.localeCompare(b.id));

  const oldIds = new Set((previous?.models ?? []).map((m) => m.id));
  const newIds = new Set(combined.map((m) => m.id));
  const isFirst = !previous?.models?.length;

  return {
    fetchedAt,
    verifiedDate,
    models: combined,
    added: isFirst ? [] : [...newIds].filter((id) => !oldIds.has(id)).sort(),
    removed: isFirst ? [] : [...oldIds].filter((id) => !newIds.has(id)).sort(),
    sources,
    ...(Object.keys(errors).length > 0 ? { errors } : {}),
  };
}
