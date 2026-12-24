# Project Rules (`tokenusage`)

> 本檔記錄僅適用本專案的執行與驗證紅線；跨專案與核心規範見全域 `00-core-rules` 與 [CLAUDE.md](CLAUDE.md)。

## UI Acceptance Gate (`.ui-gate.json`：web 與 `ios` 區段)

- **規則**：改動 `ios-native/` 後，用 `scripts/verify-mac.sh ui`（即 `ui-gate.mjs --platform ios`）跑 iOS UI gate，修到 `[UI GATE ios] PASS` 為止；`notVerified` 列出的條件（需實機）在回報中寫「未驗證（需實機）」，不可說通過。
  - **檢查**：`node ~/.agents/skills/validate-app-ui/scripts/ui-gate.mjs --check --json` 為 valid，且 `.ui-gate/ios/result.json` 的 G0–G5 皆為 pass。
  - **出處**：spec 2026-11-27-04（institution-governance）。

- **規則**：不要同時執行 `npm run verify:ui`（`ui-gate.mjs`）與 `xcodebuild` / `scripts/verify-mac.sh ios`；先等其中一個完成再跑另一個。
  - **檢查**：`.ui-gate/result.json` 的 `env.load1 <= env.cpus * 3`，且未出現 `runner-timeout` / `exit timeout`。
  - **出處**：`f94cdb8c`（`2026-11-28T04-04` `load1=568.7`）、`1a419a2a`（`2026-11-28T05-02` `load1=243.8`）。

- **規則**：不要直接對 `.ui-gate/run/playwright.gate.config.mjs` 執行 `--update-snapshots=all` 覆寫 `tests/ui-baseline/`；有意圖的視覺改動必須先建立並鎖定 `.ui-gate/intent.json`（`--lock-intent`），檢視報告差異後再執行 `--accept <p1,p2>` 或 `--accept-intended`。
  - **檢查**：`git diff` 若含 `tests/ui-baseline/*.png`，`.ui-gate/intent.lock.json` 必須存在且與 `.ui-gate/intent.json` SHA-256 一致。
  - **出處**：`1a419a2a`（`task-208`、`task-212`、`task-284`）。

## Git & Worker Release Guards

- **規則**：在已有其他未提交修改的工作樹中執行針對性 `git add <path>` 前，先檢查 `git diff <path>`，確認不夾帶本次任務以外的未審查改動。
  - **檢查**：`git diff --cached --stat` 只含本次審查範圍的檔案與區塊。
  - **出處**：`2dc14202`（2026-11-28，commit `896128c` 夾帶前置工作樹改動）。

- **規則**：`src/worker/index.ts` 新增任何會寫入 KV/D1 或強制觸發上游 API 的端點或參數（例如 `POST /api/models/sync`、`?force=true`）時，必須套用 `bearerMatches(request, env.SYNC_TOKEN)` 驗證。
  - **檢查**：未攜帶有效 `Authorization: Bearer` 呼叫上述路由回傳 `401`，且已納入 `tests/flows/sync-api.flow.spec.ts`。
  - **出處**：`2dc14202`（2026-11-28 release audit）。

## Code Review Rules

審查 PR 時逐項核對；任一項不符就要求修正，不以「之後再補」放行。規則依據：`README.md`、`package.json`、`.github/workflows/` 與本檔既有紅線（2026-12-24 盤點）。

### 判定邏輯與資料真實性
- 只顯示真實資料：畫面只能呈現 `/api/quotas` 或各服務實際查詢回傳的資料，不得加入內建範例數字、假額度或推測值充當現況。
- 缺資料要明示狀態，不得補猜：無資料顯示「尚無額度資料」／「未設定」；供應商未提供免費重置次數顯示「不提供」；重置時間已過但尚無新資料顯示「已到重置時間」，不得誤標 FREE。
- 告警判定維持 README 定義（只看剩餘 ≤ 20%）；改動門檻、剩餘比例或免費重置次數的計算時，PR 必須說明依據並附對應測試。
- 舊 Capacitor 外殼 `ios/` 已於 v1.4.0 移除；新功能只進 `ios-native/`（正式版）或 `src/`（網站版／Worker），不得在已移除的外殼上續作。

### 時區
- 日期、重置時間與「資料時間」的顯示與判定以 `Asia/Taipei` 為準；審查 UTC 轉換、跨日與重置時刻前後的邊界，避免用 UTC 日期直接判定是否已重置。

### 成本與上游呼叫閘門
- `src/worker/index.ts` 新增會寫入 KV/D1 或強制觸發上游 API 的端點或參數（例如 `POST /api/models/sync`、`?force=true`），必須套用 `bearerMatches(request, env.SYNC_TOKEN)` 驗證；未攜帶有效 `Authorization: Bearer` 必須回 `401`，並納入 `tests/flows/sync-api.flow.spec.ts`。
- 提高更新頻率、新增輪詢或強制同步前，PR 必須說明對上游服務額度與 Worker 用量的影響；不得以無上限重試或高頻輪詢換取即時性。
- 登入憑證、`SYNC_TOKEN` 與各服務 token 不得寫入 repo、log 或截圖；驗證失敗一律 fail-closed（拒絕執行），不得 fallback 成放行或使用範例資料。

### 權限與刪除（fail-closed）
- 涉及帳號登入、資料刪除、KV/D1 寫入或 Worker 部署（`npm run worker:deploy`）的改動，權限或前置條件不明時先停下確認，不得預設放行。
- 刪除或覆寫既有資料前必須有明確範圍與確認；審查時檢查是否有誤刪其他帳號／服務資料的路徑。

### 測試與合併流程
- 改 `ios-native/**`：PR 會觸發 `build-ios.yml`（未簽名 IPA 建置）與 `ios-simulator-screenshots.yml`（模擬器單元測試與截圖）；兩者未綠不得合併。另依本檔 UI Acceptance Gate 跑 `scripts/verify-mac.sh ui` 到 `[UI GATE ios] PASS`，`notVerified` 項目在回報中寫「未驗證（需實機）」，不得宣稱實機通過。
- 改 `scripts/sdk-probe.sh` 或 `sdk-probe.yml`：確認 `sdk-probe.yml` 結果；該 workflow 只在 probe 相關路徑變更時觸發。
- 改網站版／Worker（`src/`）：本 repo 沒有對應的 GitHub Actions workflow，PR 必須附本機驗證證據，至少 `npm run build` 與 `npm run test:e2e`（Playwright）的結果；UI 改動另跑 `npm run verify:ui`，且不得與 `xcodebuild` 同時執行（見本檔 UI gate 規則）。
- 不得直接以 `--update-snapshots=all` 覆寫 `tests/ui-baseline/`；視覺改動依本檔 intent lock 流程處理。
- 文件-only PR 不會觸發上述 iOS workflow（paths 過濾）；回報時寫明未觸發原因，不得宣稱 CI 已驗證程式行為。
- 合併前確認 diff 只含本次審查範圍，不夾帶工作樹中其他未審查改動（見本檔 Git 規則）。
