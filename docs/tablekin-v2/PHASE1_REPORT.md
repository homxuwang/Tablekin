# Tablekin 2.0 · Phase 1 交付报告、迁移方案与验收指引

- **完成日期**：2026-12-06
- **分支**：`ios`（基线提交 `0a05e4e`）
- **统一后端**：Cloudflare Workers + D1 + R2（`backend/`）

---

## 1. 本阶段完成的核心改动

### 1.1 安全与越权（IDOR）加固（`backend/src/index.ts`, `backend/src/crypto.ts`）
- **RBAC 三角色权限落地（`owner` / `chef` / `guest`）**：
  - 历史 `member` 记录通过增量迁移自动平滑映射为 `chef`（同时应用层兼容 `member` → `chef`），不破坏已有家庭/情侣共管数据；
  - `owner`：厨房设置、删除厨房、生成/撤销邀请链接、变更成员角色、移出成员；
  - `chef`：管理分类、菜品、排序、食材、库存流水、配方、查看厨房全部订单与缺料提醒、接单/拒单/出餐；
  - `guest`：仅可浏览授权菜单、查看派生可做份数（通过 `/api/kitchens/:id/availability`，**不暴露原始食材库存数量、预警阈值与私人菜谱**）、下单、撤回自己的待处理订单、提交评价、改自己称呼或退出厨房；严禁越权写菜品/库存/角色/查看他人订单。
- **修复 Phase 0 审计发现的全部 P0 漏洞**：
  - `GET /api/kitchens/badges`：严格限定仅返回调用者具备 `owner`/`chef` 管理权的厨房角标；
  - `POST /api/shortages/read`：严格限定仅更新调用者管理的厨房的缺料提醒；
  - `GET /api/ratings`：严格按 `canViewKitchen` 过滤授权厨房，禁止读取非授权私密厨房评价；
  - `POST /api/kitchens/public-dish-counts`：按 `canViewKitchen` 隔离私密厨房计数；
  - `GET /api/kitchens/:id/dishes` / `GET /api/dishes/:id` / `GET /api/dishes/search`：非管理者隐藏 `is_public = 0` 菜品，且对 `is_recipe_public = 0` 强制脱敏 `recipe: ''`；
  - `POST /api/orders`：服务端校验菜品归属/上下架、采用数据库权威菜名、校验就餐日期（北京时间今天起 365 天内）与时间段；
  - `verifyRs256OidcToken`：禁止在 `GOOGLE_CLIENT_IDS` / `APPLE_BUNDLE_ID` 为空时跳过 `aud` 校验（未配置时明确返回 `503 oidc_not_configured`）；仅在 `email_verified === true` 时按邮箱关联老账号。

### 1.2 D1 并发与幂等加固
- **接单扣库存（`POST /api/orders/:id/accept`）**：先以条件语句 `UPDATE orders SET status = 'accepting' WHERE id = ? AND status = 'pending'` 原子抢占订单，再逐项执行 `UPDATE ingredients SET stock = ROUND(stock - ?, 1) WHERE id = ? AND ROUND(stock, 1) >= ?`，任意一项竞争失败立即回滚已扣食材并恢复 `pending` 状态，防止双击接单和并发抢库存导致超扣或负库存。
- **库存调整（`POST /api/ingredients/:id/stock`）**：
  - 传入 `requestId` 时先查 `stock_logs` 实现幂等重放（返回 `replayed: true`）；
  - `delta` 改用 SQL 原子累加；`recount` 改用条件乐观锁 `WHERE id = ? AND ROUND(stock, 1) = ?`，冲突返回 `409 stock_changed:<现库存>:<预期库存>`；
  - 写入 `kitchen_id`、`actor_id`、`order_id` 审计字段。
- **菜单排序（`POST /api/kitchens/:id/reorder`）**：恢复 `expectedIds` 并发冲突校验，不一致返回 `409 sort_conflict`。

### 1.3 分角色邀请链接、撤销与 H5 免下载点餐（`backend/src/h5.ts`）
- 新增 `kitchen_invite_links` 表及接口：
  - `GET /api/kitchens/:id/invites`、`POST /api/kitchens/:id/invites`（支持 `role: 'guest' | 'chef'`、有效期 `expiresInDays`、最大使用次数 `maxUses`）、`DELETE /api/invites/:id`；
  - `GET /invite/:code` 与 `GET /k/:code`：
    - `guest` 邀请链接直接展示移动端 H5 点菜页（支持分类浏览、派生可做份数、购物车、就餐时间、提交点单、查看/撤回自己的点单，无需下载 App）；
    - `chef` 邀请链接仅展示引导至 App 凭码加入页，严禁通过 H5 访客会话授予共同主厨权限；
  - H5 访客会话使用受限 JWT（`scope: 'h5_guest'`，绑定单一 `kitchenId` 与 `inviteId`），在所有 `/api/*` 路由上被强制拒绝（`403`）；
  - **撤销即刻生效**：`DELETE /api/invites/:id` 同步撤销 `kitchen_invite_links` 与关联 `h5_guest_sessions`，已打开的 H5 访客与新访客均立即收到 `403 invite_revoked` / `410 Gone`；
  - 针对加入厨房、H5 会话创建与 H5 下单增加了基于 D1 `rate_limits` 表的防滥用限流。

### 1.4 跨端用户体系与通知补齐
- 新增 `POST /auth/wechat`（对接微信 `jscode2session`，未配置 `WECHAT_APP_ID`/`WECHAT_APP_SECRET` 时返回 `503 wechat_auth_not_configured`）；
- 新增 `POST /api/auth/link-code` 与 `POST /api/auth/link-claim`，支持跨端/多登录方式合并至同一主用户 ID（迁移厨房、成员关系、订单、评分、通知，避免重复账号）；
- 补齐订单全生命周期通知：下单（通知店主+共管主厨）、已看、接单、出餐、拒单（均通知食客）、新成员入伙（通知店主）、缺料上报（通知店主+共管主厨）；
- 新增 `POST/DELETE /api/push-tokens` 预留 APNs/微信推送注册表；`/config` 诚实返回 `apnsEnabled: false` 与 `notificationMode: "in_app_polling_fallback"`，未将轮询宣称为系统推送。

### 1.5 Flutter iOS 客户端同步升级
- `lib/models/models.dart`：新增 `KitchenInviteLink`、`Kitchen/KitchenMember` 的 `isChef`/`isGuest`/`canManage`/`roleText`（店主 / 共同主厨 / 食客），`DishAvailability` 支持派生可用性标志；
- `lib/services/kitchen_backend.dart`、`cloudflare_backend.dart`、`local_demo_backend.dart`、`supabase_backend.dart`：实现分角色邀请、撤销邀请、修改成员角色与派生可用性接口；
- `lib/screens/members_screen.dart`：支持区分生成「食客点菜链接（免下载）」与「共同主厨邀请码」、选择有效期、复制链接/分享、一键撤销、以及店主切换成员角色（共同主厨 ⇄ 食客）；
- `lib/screens/join_kitchen_screen.dart`：支持直接粘贴完整邀请链接（`https://.../invite/CODE` 或 `tablekin://join?code=CODE`）自动提取邀请码；
- `lib/screens/menu_screen.dart`、`chef_screen.dart`、`orders_screen.dart`、`order_detail_screen.dart`、`lib/state/app_state.dart`：按 `canManage` 精细区分管理入口、角标、收到的点单与食客视图（食客进入菜单不再请求原始食材表与配方表）。

---

## 2. 数据库迁移与回滚方案

### 2.1 增量迁移脚本
- 文件：[0002_phase1_roles_invites_and_auth.sql](file:///Users/homxuw/code/Tablekin/backend/migrations/0002_phase1_roles_invites_and_auth.sql)
- 本地执行验证：已通过 `wrangler d1 migrations apply DB --local` 验证通过（`0001_init.sql` + `0002_phase1_roles_invites_and_auth.sql` 均 ✅）。
- **生产部署注意**：本阶段**未执行**生产远程迁移（`--remote`）。确认发布时请先备份远程 D1，再执行：
  ```bash
  cd backend
  npx wrangler d1 migrations apply DB --remote
  ```

### 2.2 回滚方案（如需回退 Phase 1 变更）
1. 回滚 Worker 代码至基线提交 `0a05e4e` 并重新部署；
2. D1 新增表可安全删除且不影响 0001 历史数据：
   ```sql
   DROP TABLE IF EXISTS device_push_tokens;
   DROP TABLE IF EXISTS rate_limits;
   DROP TABLE IF EXISTS h5_guest_sessions;
   DROP TABLE IF EXISTS kitchen_invite_links;
   DROP TABLE IF EXISTS account_link_codes;
   UPDATE kitchen_members SET role = 'member' WHERE role = 'chef';
   ```
   （`users` / `stock_logs` 新增的可空列对旧版 Worker 查询完全无害，无需重建表。）

### 2.3 微信小程序切接统一后端建议方案（待后续确认实施）
- 现网 `wechat` 分支继续保留连接 WorkBuddy Cloud，本次未作生产切换；
- 切换步骤建议：
  1. 在 Cloudflare Worker 配置 `WECHAT_APP_ID` 与 `wrangler secret put WECHAT_APP_SECRET`；
  2. 在 `wechat` 分支新增 `utils/cf-api.js` 适配器（对齐 `/auth/wechat` 与 `/api/*` 契约），在微信公众平台配置 `request` 合法域名为 Worker 生产域名；
  3. 对已有 WorkBuddy Cloud 历史用户/厨房数据制定一次性导出导入脚本（或灰度新用户直连 Cloudflare），经真机端到端验证后再发布小程序审核。

---

## 3. 自动化测试与静态检查结果

| 检查项 | 命令 | 结果 |
| --- | --- | --- |
| 后端 TypeScript 检查 | `cd backend && npm run typecheck` | **通过（0 错误）** |
| 后端 Phase 1 集成/权限/并发/H5 测试（真实本地 Worker + D1） | `cd backend && npm test` | **9/9 通过（0 失败）** |
| Flutter 静态分析 | `flutter analyze` | **0 个 Error**（仅 64 条原有 SDK 废弃 import 等 info 提示） |
| Flutter 单元与组件测试 | `flutter test` | **14/14 通过**（含新增 Phase 1 RBAC/邀请/撤销/可用性测试） |

### 明确标注未验证项
- 未执行远程 Cloudflare D1 生产迁移与线上 Worker 部署；
- 未在真实微信小程序环境中验证 `WECHAT_APP_SECRET` 与微信 `jscode2session`；
- 未在真机 iOS 上验证 Apple/Google OIDC、Universal Link 与 APNs 推送证书。

---

## 4. 人工验收步骤
1. **本地联调启动**：
   ```bash
   cd backend
   npm run db:migrate:local
   npm run dev
   ```
2. **权限隔离验收**：
   - 账号 A 创建厨房，添加 1 道含私密菜谱（`isRecipePublic=false`）的菜品与食材库存；
   - 账号 A 在「成员与邀请」生成「食客点菜链接」，账号 B 通过链接或邀请码加入；
   - 确认账号 B 角色显示为「食客」，在菜单可点菜、看不到私密菜谱与库存入口、在「下厨」页不显示「管理」按钮；
   - 账号 A 将账号 B 调整为「共同主厨」，确认账号 B 可看到管理入口、食材与收到的点单，但仍不能删除厨房或撤销邀请。
3. **H5 免下载点餐与撤销验收**：
   - 在手机或桌面浏览器直接打开 `http://127.0.0.1:8787/invite/<食客邀请码>`；
   - 浏览菜单、选菜、填写称呼并提交点单，确认账号 A 在 App「点单 → 找我做的」收到新点单及未读提醒；
   - 账号 A 在 App 中撤销该邀请链接，刷新 H5 页面，确认立即提示「邀请链接已失效」且无法继续下单。
