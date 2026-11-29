import { test, expect } from '../ui-gate/gate-fixture.mjs';
import { quotaRows } from '../ui-gate/fixtures.mjs';

// Real Worker + local D1 (no route mocks): the sync endpoint stores rows that the UI then shows.
test('sync API: pushed quotas are stored and still shown after a reload', async ({ page }) => {
  // `npm run test:e2e` serves only `vite preview` (no Worker); the UI gate serves wrangler dev + D1.
  test.skip(!process.env.UI_GATE_RUNTIME, 'needs the Worker + D1 server that the UI gate starts (npm run verify:ui)');
  const res = await page.request.post('/api/quotas/sync', {
    headers: { Authorization: 'Bearer ui-gate-token' },
    data: { quotas: quotaRows(new Date().toISOString()) },
  });
  expect(res.ok(), await res.text()).toBeTruthy();
  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Codex', exact: true }).first()).toBeVisible();
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Codex', exact: true }).first()).toBeVisible();
  await page.getByRole('navigation', { name: '快速操作' }).getByRole('button').filter({ hasText: '更新' }).click();
  await expect(page.getByRole('status').filter({ hasText: '已同步' })).toBeVisible();
});

test('models sync API: mutating sync and ?force=true require SYNC_TOKEN bearer auth', async ({ page }) => {
  test.skip(!process.env.UI_GATE_RUNTIME, 'needs the Worker + D1 server that the UI gate starts (npm run verify:ui)');
  const unauthPost = await page.request.post('/api/models/sync');
  expect(unauthPost.status()).toBe(401);
  const unauthForce = await page.request.get('/api/models/catalog?force=true');
  expect(unauthForce.status()).toBe(401);
  const authPost = await page.request.post('/api/models/sync', {
    headers: { Authorization: 'Bearer ui-gate-token' },
  });
  expect(authPost.status()).toBe(200);
  const body = await authPost.json();
  expect(body.success).toBe(true);
  expect(Array.isArray(body.models)).toBe(true);
});
