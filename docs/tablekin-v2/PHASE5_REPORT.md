# Tablekin 2.0 · Phase 5 交付报告（好友厨房与熟人美食互动）

- **完成日期**：2026-12-07
- **分支**：`ios`（基于 Phase 4 提交 `5ac5e97`）
- **核心目标**：建立独立于厨房成员的好友关系体系（含屏蔽与举报防骚扰）、落地熟人“串门”首页与有限熟人动态、美食许愿池（支持转菜单草稿或预约单）、请客邀请函（带 RSVP 回复）以及菜品点赞/收藏/轻表情互动。

---

## 一、核心交付清单

### 1. D1 增量迁移
- 新增 [0006_phase5_friends_wishes_invites_social.sql](../../backend/migrations/0006_phase5_friends_wishes_invites_social.sql)：
  - `users.friend_code`：个人专属好友码（避免暴露邮箱地址即可互相加好友）。
  - `friendships`：独立好友关系表（规范化 `UNIQUE(user_low, user_high)` 避免重复双向记录，支持 `pending` / `accepted` / `declined`）。
  - `user_blocks` 与 `user_reports`：双向屏蔽关系与举报记录表。
  - `dish_wishes`：美食许愿池表（支持选既有菜或自定义菜名、期望日期、主厨回复及转换关联 `created_dish_id` / `created_order_id`）。
  - `treat_invitations`：请客邀请函表（含专属邀请函编码、日期时间、推荐菜品、RSVP 状态与留言）。
  - `dish_reactions`：菜品轻互动表（`like` / `favorite` / `yummy` / `want`，`UNIQUE(dish_id, user_id, kind)`）。

### 2. 后端社交与安全权限体系（Workers）
- 更新 [index.ts](../../backend/src/index.ts)：
  - **严格可见性与屏蔽拦截 (`canViewKitchen` / `isBlockedBetween` / `areFriends`)**：已互加且未被屏蔽的好友可直接“串门”浏览对方厨房公开菜单与许愿；一旦任一方拉黑对方，好友关系立即解除、待回复请客函自动取消、厨房访问与动态立即全面阻断（`403`）。
  - **独立好友与安全接口**：`GET /api/friends/my-code`、`GET /api/friends`、`POST /api/friends/request`（支持双向同时申请自动通过）、`POST /api/friends/:id/respond`、`DELETE /api/friends/:id`、`POST /api/users/block`、`DELETE /api/users/block/:targetUserId`、`POST /api/users/report`。
  - **串门与有限好友动态**：`GET /api/social/visit-kitchens`（明确区分 `friend_kitchens` / `joined_kitchens` / `my_kitchens`）、`GET /api/social/feed`（严格上限 20 条，仅展示熟人厨房上新、许愿与请客动态，绝无陌生人流与无限刷流）。
  - **美食许愿池**：`GET/POST /api/kitchens/:id/wishes`、`POST /api/wishes/:wishId/respond`（仅 `owner` / `chef` 可操作；支持 `accept` / `defer` / `decline`，接受时可选一键转为私密菜单草稿或未来预约单并通知许愿好友）。
  - **请客邀请函**：`GET /api/treat-invitations`、`POST /api/kitchens/:id/treat-invitations`、`POST /api/treat-invitations/:id/rsvp`（接受赴约时自动授予该厨房 `guest` 访问权限，方便直接逛菜单点菜）、`POST /api/treat-invitations/:id/cancel`。
  - **菜品轻互动与收藏夹**：`GET /api/dishes/:id/reactions`、`POST /api/dishes/:id/reactions/toggle`、`GET /api/social/favorites`（复用既有 `dish_ratings` 作为吃后评价体系）。

### 3. Flutter 熟人互动与温暖界面
- 新增 [friends_social_screen.dart](../../lib/screens/friends_social_screen.dart)（好友与请客中心）：
  - **我的好友**：专属好友码复制、输入好友码加好友、同意/忽略申请、删除好友、屏蔽/解除屏蔽、提交举报。
  - **请客邀请函**：现代复古电子请客邀请卡（支持主厨挑选好友、时间、暖心留言与推荐菜单发出；受邀好友一键「欣然赴约」或「改天再约」）。
  - **我的收藏**：集中展示跨好友厨房收藏的菜品，点击直达详情。
- 新增 [wish_pool_screen.dart](../../lib/screens/wish_pool_screen.dart)（美食许愿池）：支持点选既有菜品或自定义许愿；主厨端支持「答应安排（可选转菜单草稿/转未来预约单）」、「改天再做」、「这次婉拒」。
- 升级 [home_screen.dart](../../lib/screens/home_screen.dart)：顶栏新增好友与请客入口、优先展示好友私房小馆、展示待回复请客邀请函暖色横幅及有限「熟人餐桌小动态」（最多 5 条）。
- 升级 [dish_detail_screen.dart](../../lib/screens/dish_detail_screen.dart)（新增 `👍 点赞` / `🔖 收藏` / `🤤 太香了` / `🥢 想吃` 实时互动条）、[menu_screen.dart](../../lib/screens/menu_screen.dart)（顶栏「许愿池」入口）、[manage_screen.dart](../../lib/screens/manage_screen.dart)（主厨「美食许愿池」入口）。
- 同步更新数据层：[models.dart](../../lib/models/models.dart)、[kitchen_backend.dart](../../lib/services/kitchen_backend.dart)、[cloudflare_backend.dart](../../lib/services/cloudflare_backend.dart)、[local_demo_backend.dart](../../lib/services/local_demo_backend.dart)、[supabase_backend.dart](../../lib/services/supabase_backend.dart)、[error_messages.dart](../../lib/utils/error_messages.dart)。

---

## 二、测试与验证结果

| 验证项 | 命令 | 结果 |
| --- | --- | --- |
| 本地 D1 迁移 (`0006_phase5_friends_wishes_invites_social.sql`) | `npm run db:migrate:local` | **通过（22 条 SQL 全部执行成功）** |
| 后端 TypeScript 类型检查 | `cd backend && npm run typecheck` | **0 errors** |
| 后端集成测试（Phase 1–5） | `cd backend && npm test` | **13/13 passed**（覆盖好友码申请/通过、串门权限隔离、菜品点赞收藏、许愿池转草稿+转预约、请客邀请函 RSVP、有限好友动态、举报与拉黑即时阻断） |
| Flutter 静态分析 | `flutter analyze --no-fatal-infos` | **0 errors, 0 warnings** |
| Flutter 单元与组件测试 | `flutter test` | **21/21 passed**（含 Demo 社交闭环测试及 `FriendsSocialScreen` / `WishPoolScreen` 组件测试） |

### 如实说明未验证项
- 未执行远程生产 Cloudflare D1 迁移（`--remote`）或部署生产 Worker。
- 未在多台 iOS 真机上联调好友跨账号推送通知（当前保留站内通知轮询降级方案）。
