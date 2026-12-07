# Tablekin（一桌人）2.0 智能体交接文档（HANDOFF）

- **交接日期**：2026-12-07
- **代码仓库**：`https://github.com/homxuwang/Tablekin`（本地路径 `/Users/homxuw/code/Tablekin`）
- **唯一开发分支**：`ios`（已同步推送至 `origin/ios`）
- **架构与产品蓝图来源**：`https://chatgpt.com/share/6b152fdf-4340-83e9-b375-8d66d0c3b134` 及仓库内 `docs/tablekin-v2/AUDIT.md`、`ROADMAP.md`、`PROGRESS.md`、`PHASE1_REPORT.md` ~ `PHASE8_REPORT.md`。

---

## 一、核心约束与红线（请务必遵守）

1. **分支策略**：直接在 `ios` 分支工作，不要另开新功能分支；每阶段改动验证通过并经用户确认后直接提交推送至 `origin/ios`。
2. **统一后端**：统一后端位于 `backend/`（Cloudflare Workers + Hono + D1 + R2）。
3. **生产变更保护**：**未经用户明确许可，严禁执行** `wrangler d1 migrations apply DB --remote`、严禁 `wrangler deploy` 部署生产 Worker、严禁操作线上 WorkBuddy Cloud 或修改线上生产数据。
4. **密钥安全**：严禁提交 `.dev.vars`、API Key、JWT Secret 或任何私钥凭证到 Git。
5. **诚实汇报**：严禁编造测试或真机验证结果；未验证项（如远程 D1、生产部署、iOS 真机、微信真机、App Store IAP 真机扣费）必须明确标出。
6. **产品克制原则**：不引入陌生人社交/约饭、商业私厨收款/AA 分账转账、外卖配送、无限刷公开信息流；核心点菜、好友、多人饭局与美食回忆录永久免费。

---

## 二、已完成交付总览（Phase 0 – Phase 8，全部已推 `origin/ios`）

| 阶段 | 提交 Hash | 核心交付内容 | 对应迁移 / 测试 |
| --- | --- | --- | --- |
| **Phase 0** | `0a05e4e` | 双端审计（`ios` vs `wechat`）、基线整理、路线图文档 | `docs/tablekin-v2/AUDIT.md`, `ROADMAP.md`, `PROGRESS.md` |
| **Phase 1** | `50d45cd` | `owner`/`chef`/`guest` RBAC、全量 P0 IDOR/OIDC/并发原子更新加固、分角色可撤销邀请链接、H5 免下载点餐页、跨端账号绑定架构 | `0002_phase1_roles_invites_and_auth.sql` / `phase1.test.mjs` |
| **Phase 2** | `9fc70e4` | 现代复古餐厅菜单 Design System（浅色纸感/深色暖棕）、小馆资料/营业状态/招牌菜、4 Tab 真实导航、4 模板 3x PNG 分享卡、可跳过 4 步新手引导 | `0003_phase2_private_bistro.sql` / `phase2.test.mjs` |
| **Phase 3** | `ca93f4c` | Provider 抽象 AI 建菜引擎（`backend/src/ai.ts`，支持 OpenAI-compatible 与本地家常菜降级解析）、未确认草稿隔离表、限流/日配额、R2 流上传修复、`AiMenuWizardScreen` | `0004_phase3_ai_menu_drafts.sql` / `phase3.test.mjs` |
| **Phase 4** | `5ac5e97` | 厨房级三库存模式（`light`/`smart`/`exact`）、未来预约单缺料放行 + `stock_reservations` 预留/核销/释放闭环、确定性可做菜推荐与不强行合并异构单位的多订单采购清单（`backend/src/inventory.ts`）、`PrepShoppingScreen` | `0005_phase4_inventory_prep_procurement.sql` / `phase4.test.mjs` |
| **Phase 5** | `83f0c85` | 独立好友码与好友关系（`friendships`）、双向屏蔽/举报即时拦截、熟人串门首页、美食许愿池（可转草稿/预约单）、请客邀请函 RSVP、菜品点赞/收藏/轻表情、有限熟人动态（`FriendsSocialScreen`、`WishPoolScreen`） | `0006_phase5_friends_wishes_invites_social.sql` / `phase5.test.mjs` |
| **Phase 6** | `c274a3b` | 独立 `MealEvent` 多人饭局状态机、邀请码加入、RSVP/忌口、候选菜提名与投票、主厨敲定最终菜单（原子 `confirming` 锁 + 唯一关联单 `idx_orders_meal_event` + 复用 Phase 4 预留与采购 + `409` 幂等防重扣）、聚餐分工带菜（无付款/AA）、`MealEventsScreen` | `0007_phase6_meal_events.sql` / `phase6.test.mjs` |
| **Phase 7** | `239f264` | 默认私密（`private` / `participants` / `friends`）美食回忆录、订单/饭局一键幂等沉淀、参与者 R2 协作传图与留言、时间轴/用餐日历/照片墙三视图、菜品故事与真实制作历史、月度/年度真实统计 3x PNG 回忆分享卡、`FoodMemoriesScreen` | `0008_phase7_food_memories.sql` / `phase7.test.mjs` |
| **Phase 8** | *(本次提交)* | 6 套数据驱动 Theme Engine（3 套免费 + 3 套 Plus）、服务端 Entitlement 强门控（Plus 主题写入校验 + 4 倍 AI 配额）、生产 fail-closed 票据验签框架与交易防重放、双重白名单匿名漏斗埋点、`ThemePlusScreen` 与隐私开关 | `0009_phase8_themes_entitlements_analytics.sql` / `phase8.test.mjs` |

### 当前自动化验证基线（全部通过）
- **后端类型检查**：`cd backend && npm run typecheck` → **0 errors**
- **后端集成测试**：`cd backend && npm test` → **16/16 passed**（基于本地真实 Wrangler + D1 + R2，覆盖 `phase1.test.mjs` ~ `phase8.test.mjs`）
- **Flutter 静态分析**：`flutter analyze --no-fatal-infos` → **0 errors, 0 warnings**
- **Flutter 单测与组件测试**：`flutter test` → **27/27 passed**（`test/widget_test.dart`）

---

## 三、待后续智能体继续完成的任务清单（Remaining Tasks）

所有核心产品功能（Phase 0–8）的代码、本地 D1 迁移与自动化测试已全部完成。剩余工作主要集中在**生产环境发布、真机端到端联调、外部服务接入、以及微信小程序跨端对齐**：

### 1. 生产环境部署与远程 D1 迁移（需用户确认后再执行）
- [ ] **检查生产环境变量与 Secrets**（Cloudflare Workers）：
  - 必需：`JWT_SECRET`、`ENABLE_PUBLIC_KITCHENS="false"`、`PUBLIC_WEB_ORIGIN`（用于生成邀请链接与 H5 菜单地址）。
  - OAuth：`APPLE_BUNDLE_ID`、`GOOGLE_CLIENT_IDS`（逗号分隔 iOS/Web Client IDs）、`WECHAT_APP_ID` + Secret `WECHAT_APP_SECRET`。
  - AI 服务（可选，未配置时自动降级本地中式家常菜解析）：`AI_PROVIDER`（`auto` / `openai_compatible` / `local`）、`AI_API_BASE_URL`、`AI_API_KEY`（Secret）、`AI_TEXT_MODEL`、`AI_VISION_MODEL`、`AI_DAILY_QUOTA`（默认 `50`，Plus 会员自动 4 倍）。
  - 计费开关：生产环境保持 `ALLOW_SANDBOX_BILLING` 未设置或 `"false"`（fail-closed）。
- [ ] **远程 D1 迁移（务必先备份现有生产 D1 数据）**：
  - 按顺序对生产库应用 `0002` ~ `0009`（先用 `wrangler d1 migrations list DB --remote` 核对当前已应用版本）。
- [ ] **部署 Cloudflare Worker**：`cd backend && npm run deploy` 并做冒烟验证（`/health`、`/config`、`/api/themes`、H5 `/invite/:code`）。

### 2. iOS 真机编译、联调与 App Store 上架准备
- [ ] **配置构建参数并编译 iOS**：检查 `ios/Runner.xcodeproj` 签名、Bundle ID、隐私权限说明（相册/相机用于 AI 识菜与回忆录传图）、Universal Link（`applinks:<PUBLIC_WEB_ORIGIN>`）。
- [ ] **真机端到端联调**：
  - 使用 `--dart-define=TABLEKIN_API_BASE_URL=https://<your-worker-domain>` 连接真实 Cloudflare Worker；
  - 验证 Sign in with Apple / Google 登录真机回调；
  - 验证 `image_picker` 拍照/批量导图 → R2 上传 → AI 建菜草稿审核 → 确认落库；
  - 验证 H5 邀请链接在微信/Safari 内打开免下载浏览与点菜；
  - 验证 `SharePlus` 导出 3x PNG 菜单分享卡与月度/年度回忆卡到系统相册/微信；
  - 验证深色暖棕模式与 6 套主题在不同屏幕尺寸（iPhone SE / Pro Max）上的视觉细节。
- [ ] **APNs 远程推送（可选增强）**：目前后端保留站内通知轮询作为稳定降级方案；如需要离线推送，接入 APNs 证书/Token 并实现设备 Token 注册与推送发送。

### 3. 正式应用内购买（IAP / StoreKit 2 / 微信支付）接入
- [ ] 在 App Store Connect 创建自动续期订阅商品：`tablekin_plus_monthly`、`tablekin_plus_yearly`。
- [ ] 在 Flutter 端引入 `in_app_purchase` 发起原生 StoreKit 2 购买并获取 JWS signed transaction，传给 `POST /api/entitlements/verify-receipt`。
- [ ] 在 `backend/src/index.ts` 的 `POST /api/entitlements/verify-receipt` 中接入 Apple App Store Server API（校验 JWS 签名、bundleId、originalTransactionId、expiresDate）及 App Store Server Notifications V2 Webhook 处理续订/退款/撤销。

### 4. 微信小程序（`wechat` 分支）对齐统一后端（如用户决定推进）
- [ ] `wechat` 分支目前仍停留在旧版独立 WorkBuddy Cloud 架构（详见 `docs/tablekin-v2/AUDIT.md`）。
- [ ] 如需双端互通：将小程序登录切接 `backend/` 的 `POST /auth/wechat` 与账号绑定接口，并复用 Phase 1–8 的统一 Cloudflare Workers API 与 D1 数据。

### 5. 可选体验微调与回归测试
- [ ] 为 `KitchenFormScreen` 的主题选择器同步展示全部 6 套主题（当前在 `ThemePlusScreen` 展示全部 6 套并支持多厨房一键应用，`KitchenFormScreen` 仍保留原有 3 套基础主题入口，可按需统一）。
- [ ] 在真实设备上测试多人并发投票、多订单合并采购清单与多人协作上传回忆照片的实时刷新体验。

---

## 四、常用本地开发与验证命令

```bash
# 1. 后端本地迁移 + 类型检查 + 16 项全量集成测试
cd /Users/homxuw/code/Tablekin/backend
npm run db:migrate:local
npm run typecheck
npm test

# 2. 启动本地 Cloudflare Worker 开发服务
npm run dev

# 3. Flutter 静态分析 + 27 项全量测试
cd /Users/homxuw/code/Tablekin
flutter analyze --no-fatal-infos
flutter test
```
