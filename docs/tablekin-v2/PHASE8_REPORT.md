# Tablekin 2.0 · Phase 8 交付报告（个性化主题、商业化与运营）

- **完成日期**：2026-12-07
- **分支**：`ios`（基于 Phase 7 提交 `239f264`）
- **核心目标**：落地数据驱动的通用 Theme Engine（6 套高质量氛围主题，不复制业务页面代码）、服务端 Entitlement Service 与 fail-closed 合规支付验签框架（明确承诺核心社交/点餐/饭局/回忆录永久免费），以及严禁上传私人菜谱与原始照片的最小必要漏斗埋点。

---

## 一、核心交付清单

### 1. D1 增量迁移
- 新增 [0009_phase8_themes_entitlements_analytics.sql](../../backend/migrations/0009_phase8_themes_entitlements_analytics.sql)：
  - `user_entitlements`：服务端权威权益表（`free` / `plus_monthly` / `plus_yearly`，状态、支付通道与到期时间）。
  - `purchase_receipts`：支付凭证防重放表（`UNIQUE(transaction_id)` 防止同一交易跨账号重复核销）。
  - `analytics_events`：最小漏斗埋点表（仅存加盐哈希 `user_id_hash`、白名单事件名与安全数值/枚举属性，绝无 PII、菜谱或图片路径）。

### 2. 后端 Theme Engine、Entitlement Service 与隐私安全埋点（Workers）
- 新增 [entitlements.ts](../../backend/src/entitlements.ts) 并集成至 [index.ts](../../backend/src/index.ts)：
  - **6 套数据驱动主题目录 (`GET /api/themes`)**：
    - 永久免费（3 套）：`retro_bistro`（复古小馆）、`warm_wood`（日式暖木食堂）、`olive_garden`（橄榄花园）。
    - Tablekin Plus 进阶（3 套）：`healing_journal`（治愈手帐风）、`midnight_izakaya`（深夜酒馆）、`french_patisserie`（法式烘焙沙龙）。
  - **服务端强门控（Entitlement Enforcement）**：
    - `POST /api/kitchens` 与 `PATCH /api/kitchens/:id` 严格校验：免费用户保存 Plus 主题直接返回 `403 entitlement_required`（未解锁可自由实时预览但不可越权写入）。
    - `getAiQuotaState` 动态接入 Entitlement：Plus 用户自动获得 **4 倍每日 AI 建菜配额**（如 `50 -> 200` 次/日）。
    - 核心功能（点菜、好友串门、许愿池、请客函、多人饭局、美食回忆录）永久免费。
  - **合规票据验签 (`GET /api/entitlements/me`、`POST /api/entitlements/verify-receipt`、`POST /api/entitlements/restore`)**：
    - 生产默认 **fail-closed**：未配置正式 App Store Server API / Google Play / 微信支付凭据时，调用正式通道返回 `503 billing_provider_not_configured`，绝不放行客户端伪造票据；仅在显式开启 `ALLOW_SANDBOX_BILLING=true` 时允许 `sandbox_dev` 沙盒测试通道，且通过 `UNIQUE(transaction_id)` 严格阻止跨账号重放（`409 transaction_already_claimed`）。
  - **隐私安全最小漏斗埋点 (`POST /api/analytics/events`、`GET /api/analytics/funnel`)**：
    - 双重严格白名单：仅接收 14 个核心漏斗事件名与 10 个安全枚举/数值属性键；服务端自动剥离任何 `recipe`、`story`、`image_path`、`email`、`note` 等敏感字段，且 `userId` 经 Web Crypto SHA-256 哈希截断存储。

### 3. Flutter 主题工坊、Plus 权益中心与隐私开关
- 升级 [app_theme.dart](../../lib/theme/app_theme.dart)：将 `KitchenThemePreset` 升级为 6 套完整数据驱动主题预设（含 `isPlus`、`paper`、`headerBg`、`ink`、`accent`、`badgeBg`、`cardRadius`），现有菜单、小馆主页、分享卡自动复用，不复制业务页面代码。
- 新增 [theme_plus_screen.dart](../../lib/screens/theme_plus_screen.dart)（`ThemePlusScreen`）：
  - 实时氛围预览卡 + 6 套主题网格选择 + 多厨房一键应用（未解锁 Plus 主题支持实时预览并清晰标示锁态）。
  - 透明的 Tablekin Plus 权益说明（醒目承诺核心功能永久免费）、订阅方案展示与「恢复购买」按钮。
- 升级 [app_state.dart](../../lib/state/app_state.dart)（新增 `analyticsOptIn` 持久化隐私开关与 `trackFunnelEvent` 静默上报）、[settings_screen.dart](../../lib/screens/settings_screen.dart)（「小馆主题与 Tablekin Plus」入口 + 「匿名体验改进统计」开关）、[manage_screen.dart](../../lib/screens/manage_screen.dart)（店主「小馆主题与氛围」快捷入口），以及全套数据层与错误文案：[models.dart](../../lib/models/models.dart)、[kitchen_backend.dart](../../lib/services/kitchen_backend.dart)、[cloudflare_backend.dart](../../lib/services/cloudflare_backend.dart)、[local_demo_backend.dart](../../lib/services/local_demo_backend.dart)、[supabase_backend.dart](../../lib/services/supabase_backend.dart)、[error_messages.dart](../../lib/utils/error_messages.dart)。

---

## 二、测试与验证结果

| 验证项 | 命令 | 结果 |
| --- | --- | --- |
| 本地 D1 迁移 (`0009_phase8_themes_entitlements_analytics.sql`) | `npm run db:migrate:local` | **通过（7 条 SQL 全部执行成功）** |
| 后端 TypeScript 类型检查 | `cd backend && npm run typecheck` | **0 errors** |
| 后端集成测试（Phase 1–8） | `cd backend && npm test` | **16/16 passed**（新增 [phase8.test.mjs](../../backend/tests/phase8.test.mjs)，覆盖 6 套主题目录、Plus 主题 `403` 门控、生产通道 `503` fail-closed 防伪造、沙盒验签解锁与 4 倍 AI 配额、跨账号交易 `409` 防重放、恢复购买、非法埋点 `400` 拦截与敏感字段静默剥离） |
| Flutter 静态分析 | `flutter analyze --no-fatal-infos` | **0 errors, 0 warnings** |
| Flutter 单元与组件测试 | `flutter test` | **27/27 passed**（含 Phase 8 Demo 主题门控/权益/统计开关单测，以及 `ThemePlusScreen` 组件渲染测试） |

### 如实说明未验证项
- 未执行远程生产 Cloudflare D1 迁移（`--remote`）或部署生产 Worker。
- 未接入真实 Apple App Store Connect StoreKit 2 / Google Play Billing / 微信支付商户正式签约凭据与沙盒真机扣费联调（当前生产通道按 fail-closed 返回 `503`，不产生任何真实扣费）。
