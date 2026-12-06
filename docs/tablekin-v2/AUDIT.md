# Tablekin 2.0 · Phase 0 项目审计与架构梳理报告

- **审计日期**：2026-12-06
- **仓库地址**：`git@github.com:homxuwang/Tablekin.git`
- **本地路径**：`/Users/homxuw/code/Tablekin`
- **基线提交**：
  - `origin/ios` = `381cda1`（本地 `ios` 分支已与远端同步，但存在**大量未提交的本地迭代工作**：44 个已修改文件 + 新增 `backend/` Cloudflare Workers 后端及多个 Flutter 页面/服务）
  - `origin/wechat` = `072f089`（本地 `wechat` 分支已与远端同步）
- **验证状态**：
  - `flutter test`（本地 `ios` 工作区）：**13/13 通过**
  - `cd backend && npx tsc --noEmit`：**通过（0 错误）**
  - **未验证项**（明确标注）：线上 Cloudflare Worker / D1 / R2 实际部署状态、WorkBuddy Cloud 线上库表及真机微信端、Supabase 线上实例、iOS 真机 Apple/Google 登录及推送。

> **重要发现**：参考对话中 ChatGPT 的分析仅基于 GitHub 远端 `origin/ios`（`381cda1`）和 `origin/wechat`（`072f089`）的静态代码，**尚未包含本地 `ios` 工作区已经开发完成的大量改动**（包括 Cloudflare Workers + D1 + R2 自建后端、Sign in with Apple / Google、默认私密厨房开关 `ENABLE_PUBLIC_KITCHENS`、每厨房食材联动开关 `link_ingredients`、食材保质期 `expires_at`、菜品评分与统计 `dish_ratings` / `StatsScreen`、上新红点提醒、账号注销等）。本报告以**当前本地真实源码 + `wechat` 分支真实源码**为准，重新校准了现状与后续 Phase 1–8 的工作量。

---

## 1. 当前已实现功能清单（按源码核实）

| 功能域 | `origin/ios` (`381cda1`) | 本地未提交 `ios` + `backend/` | `wechat` (`072f089`) |
| --- | --- | --- | --- |
| 账号与认证 | 邮箱密码（Supabase Auth）+ 本地体验模式 | **新增** Sign in with Apple / Google + 邮箱密码（Cloudflare Workers HS256 JWT + PBKDF2）+ 自助注销账号（`DELETE /api/auth/account`）+ 预配置 `API_BASE_URL` 编译参数（Release 隐藏开发配置） | 微信静默登录（`wx.login` → WorkBuddy Cloud `signInWithWechat`） |
| 多厨房体系 | 创建/编辑/删除/加入多个厨房 | 同左 + 封面上传/清除 + **默认关闭公开广场**（`ENABLE_PUBLIC_KITCHENS=false`，新建厨房默认私密） | 创建/编辑/删除/加入多个厨房（含公开/私密） |
| 邀请与成员 | 邀请码查看/重置、凭码入伙、成员列表、改昵称、移除/退出 | 同左（仍仅 `owner` / `member` 两种角色） | 同左 + 微信分享卡片直接带 `code` 进 `pages/join/join` |
| 分类与菜品 | 多图、分类、标签、做法、上下架、拖拽排序 | 同左 + `updated_at` 上新红点提示 + 独立菜品管理页（`dishes_manage_screen.dart`） | 同左 + 独立排序页（`pages/sort/sort`）+ 行内排序删除 |
| 食材与库存 | 食材增删改、入库（`delta`）、盘点（`recount` 乐观锁）、流水、低库存预警、配方绑定、可做份数计算 | 同左 + **每厨房可关闭食材联动**（`link_ingredients`）+ **食材保质期**（`expires_at` / 临期与过期拦截） | 同左（不含 `link_ingredients` 与 `expires_at`） |
| 好友点菜与订单 | 购物车、份数、预约日期（含未来 365 天）与时间段（`asap`/`point`/`range`）、已看/接单/拒单/出餐/撤回 | 同左 + 缺料上报（`shortage_alerts`）+ 站内未读通知 | 同左（含完整数据库原子 RPC 校验） |
| 菜品评价与统计 | 无 | **新增** 订单/菜品 1–5 星评分与评语（`dish_ratings`）+ 单厨房/全局统计页（`stats_screen.dart`） | 无 |
| 实时更新 | Supabase Realtime 订阅 | Cloudflare 后端改为 **20 秒轮询** + App 切回前台自动刷新 | 页面 `onShow` + `utils/live-refresh.js` 轮询 |
| 视觉风格 | 暖色系初版 | **改为纯黑白极简风**（`#000000` / `#F2F2F7`，与复古小馆定位存在明显偏离） | 温暖奶油米白 + 陶土橙（`#F7F4EF` / `#DF5E16`）+ 4 张暖色占位插画 |

---

## 2. 当前未实现或不完整功能清单

### 2.1 工程、安全与架构缺口（最高优先级）
1. **角色权限粒度不足（无 `guest` 食客角色）**：
   - `backend/src/index.ts`、`supabase/migrations/001_init.sql` 与 `wechat` 均仅支持 `owner` 与 `member`。
   - 任何通过邀请码加入的朋友都成为 `member`，**拥有增删改菜品、删分类、改库存、接单/拒单/出餐、查看全部他人订单与私人菜谱的权限**。
2. **Cloudflare 后端多处越权（IDOR）与校验漏洞**（本次源码审计新发现）：
   - `GET /api/kitchens/badges`（`backend/src/index.ts:474`）：未校验调用者是否为目标厨房成员，任意登录用户可窥探任意私密厨房待处理订单数与缺料数。
   - `POST /api/shortages/read`（`backend/src/index.ts:1851`）：未校验厨房成员归属，任意登录用户可标记他人厨房缺料提醒为已读。
   - `GET /api/ratings`（`backend/src/index.ts:1950`）：未校验 `canViewKitchen`，任意登录用户可拉取任意私密厨房（乃至全库）评价。
   - `POST /api/kitchens/public-dish-counts`（`backend/src/index.ts:449`）：在 `ENABLE_PUBLIC_KITCHENS=false` 时仍返回非成员厨房中 `is_public=1` 的菜品计数。
   - `GET /api/kitchens/:id/dishes` 与 `GET /api/dishes/:id`：当 `is_recipe_public=0` 时未对非管理者屏蔽 `recipe` 字段。
   - `POST /api/orders`（`backend/src/index.ts:1470`）：未校验 `dishId` 是否属于 `kitchenId`、是否 `is_available=1`、未从库中取权威 `dish_name`、未校验 `orderDate` 合法范围。
   - `POST /api/orders/:id/finish` 与 `/reject`：未向食客写入 `notifications`（与 Supabase RPC 行为不一致）。
   - `verifyRs256OidcToken`（`backend/src/crypto.ts:188`）：当 `GOOGLE_CLIENT_IDS` 为空（当前 `wrangler.jsonc` 默认即为空字符串）时跳过 `aud` 校验，存在跨应用 token 混用风险；Apple/Google 按 `email` 自动关联老账号时未校验 `email_verified`。
3. **Cloudflare D1 并发与幂等缺口**：
   - `POST /api/orders/:id/accept`（`backend/src/index.ts:1608`）：先 SELECT 后 JS 算余额再 `DB.batch` 写回，缺少 `WHERE status = 'pending'` 与 `WHERE stock >= ?` 条件更新及变更行数校验；并发接单或双单抢同一食材可能重复扣减或扣成负数。
   - `POST /api/ingredients/:id/stock`（`backend/src/index.ts:1310`）：未先按 `requestId` 查重放，重试同一 `requestId` 会直接触发唯一索引异常（500）；未对 `stock` 做条件乐观更新。
   - `POST /api/kitchens/:id/reorder`（`backend/src/index.ts:1137`）：忽略了客户端传入的 `expectedIds` 并发冲突校验。
4. **双端数据未互通**：
   - 微信小程序仍硬编码连接 WorkBuddy Cloud（`mp-api.app.workbuddy.host`），iOS 本地工作区已切向 Cloudflare Workers（`tablekin-api`），同时仓库中仍遗留未接线的 `supabase_backend.dart` 与 `supabase/migrations/`。
5. **系统推送缺失**：
   - iOS 尚无 APNs 推送；微信端尚无订阅消息；双方目前仅靠站内未读表 + 轮询/切前台刷新。
6. **分享与免下载点餐未打通**：
   - iOS 目前仅分享纯文本邀请码，无 Universal Link / 邀请链接 / 二维码 / H5 免下载点餐入口，邀请链接无有效期或角色区分。

### 2.2 Tablekin 2.0 产品功能缺口（Phase 2–8）
- **Phase 2（私人餐厅 & UI/UX）**：厨房缺少 `theme`、主厨简介、店铺故事、招牌菜标记、营业状态（今日营业/接受预约/暂时打烊）、可预约时段、分享图片卡片；iOS 视觉当前是纯黑白，未建立复古暖色 Design System；缺少首次引导；底部导航仍为 3 Tab（点菜/下厨/点单）。
- **Phase 3（AI 极速建菜单）**：完全未实现（无自然语言批量建菜、拍照识菜、批量导图、菜谱截图解析、AI 菜品插画及 Provider 抽象层）。
- **Phase 4（智能库存与采购）**：仅有精确库存 + 简单的 `link_ingredients` 二元开关；缺少三模式（轻量/智能/精确）、未来预约缺料放行+待采购需求、库存预留（`reserve` / 取消释放 / 出餐核销）、智能推荐可做菜、多订单合并采购清单。
- **Phase 5（好友厨房与熟人互动）**：已有基础评分（`dish_ratings`）；缺少独立好友关系、收藏/最近访问厨房、美食许愿池、主厨请客邀请函、菜品点赞/收藏/轻表情、有限好友厨房动态、温暖人情味文案统一。
- **Phase 6（多人饭局）**：完全未实现（无 `MealEvent` / 参与者 / 候选菜 / 投票 / 最终菜单确认 / 聚餐分工任务）。
- **Phase 7（美食回忆录）**：完全未实现（无餐后记录、时间轴、用餐日历、照片墙、菜品故事聚合、年度回忆卡片）。
- **Phase 8（主题引擎与商业化）**：完全未实现（无 Theme Engine、Entitlement Service、IAP/合规支付、隐私合规埋点）。

---

## 3. 两端数据模型及 API 对照表

### 3.1 后端栈与核心表对照

| 概念 | `wechat`（WorkBuddy Cloud / PostgreSQL） | `ios` 历史方案（Supabase PostgreSQL） | 本地 `ios` 新方案（Cloudflare Workers + D1 + R2） | 差异与对齐说明 |
| --- | --- | --- | --- | --- |
| 用户表 | WorkBuddy Auth `users`（UUID） | `auth.users`（UUID） | `users`（TEXT UUID, `email`, `password_hash`, `apple_sub`, `google_sub`） | D1 缺 `wechat_openid` / `wechat_unionid` 与账号绑定表 |
| `kitchens` | `id, owner_id, name, description, cover_path, is_public, created_at` | 同左 + 003 迁移 `link_ingredients` | 同左 + `is_public DEFAULT 0`, `link_ingredients DEFAULT 1` | 均无 `open_status`, `theme_id`, `chef_bio`, `story`, `inventory_mode` |
| `kitchen_invites` | 独立表，`invite_code`（仅 owner 通过 RPC 读/换） | 同左 | 同左（**当前任意 member 可 GET 邀请码**，需收口） | 需扩展为支持多邀请/角色（`chef` vs `guest`）/有效期/撤销 |
| `kitchen_members` | `id, kitchen_id, user_id, role('owner'/'member'), nickname` | 同左 | 同左 | 需平滑升级为 `owner` / `chef` / `guest`（兼容历史 `member`） |
| `categories` | `id, kitchen_id, owner_id, name, is_public, sort_order` | 同左 | 同左 | 基本一致 |
| `dishes` | `image_path, image_paths(text[]), tags(text[]), is_public, is_recipe_public, is_available, sort_order` | 同左 + 002 迁移 `updated_at` | 同左（`image_paths`/`tags` 为 JSON 字符串，`updated_at`） | 一致，仅 SQLite 存 JSON 字符串 |
| `ingredients` | `id, kitchen_id, owner_id, name, unit, stock, alert_threshold, sort_order` | 同左 + 003 迁移 `expires_at` | 同左（含 `expires_at`） | WeChat 缺 `expires_at` |
| `dish_ingredients` | `kitchen_id, dish_id, ingredient_id, amount` | 同左 | 同左 | 一致 |
| `stock_logs` | `kitchen_id, owner_id, ingredient_id, actor_id, order_id, mode, change, balance, reason, request_id` | 同左 | 精简：`ingredient_id, mode, change, balance, reason, request_id`（缺 `kitchen_id`/`actor_id`/`order_id`） | D1 建议补齐 `kitchen_id`, `actor_id`, `order_id` 便于审计与撤销 |
| `orders` / `order_items` | `status(pending/accepted/done/rejected/cancelled)`, `order_date`, `meal_time_*`, `acked/decided/done/cancelled_at` | 同左 | 同左 | 高度一致 |
| `shortage_alerts` | 有 | 有 | 有 | 一致 |
| `notifications` | 有（通过 `mark_notifications_read` RPC） | 有 | 有 | 一致 |
| `dish_ratings` | **无** | 002 迁移新增 | 0001 初始化已含 | WeChat 暂未接入 |
| 图片存储 | WorkBuddy Storage（签名 URL） | Supabase Storage（签名 URL） | Cloudflare R2（`/images/:key` 公开代理） | 需明确私密图片访问策略 |

### 3.2 API 契约对照

| 能力 | `wechat` (`utils/api.js`) | 本地 `ios` (`CloudflareKitchenBackend`) | 关键差异 |
| --- | --- | --- | --- |
| 登录 | `wx.login` → `cloud.auth.signInWithWechat` | `/auth/signup`, `/auth/signin`, `/auth/apple`, `/auth/google` | Cloudflare 暂未实现 `/auth/wechat` |
| 建厨房 | `rpc('create_kitchen_atomic')` | `POST /api/kitchens` | D1 逻辑一致 |
| 邀请码 | `rpc('get_kitchen_invite')` / `reset_kitchen_invite` / `join_kitchen_by_code` | `GET /api/kitchens/:id/invite`, `POST .../invite/reset`, `POST /api/kitchens/join` | D1 `GET invite` 权限过宽（member 也能读） |
| 排序 | `rpc('reorder_kitchen_items')`（带 `expected_ids` 冲突检测） | `POST /api/kitchens/:id/reorder` | D1 忽略了 `expectedIds` |
| 调库存 | `rpc('adjust_stock_atomic')`（行锁+幂等重放） | `POST /api/ingredients/:id/stock` | D1 缺少重放返回与原子条件更新 |
| 下单/接单/出餐/拒单/撤单 | `*_order_atomic` 系列 RPC（服务端完整校验+事务扣库存） | `POST /api/orders` 及 `/:id/{ack,accept,finish,reject,cancel}` | D1 缺少下单菜品校验、并发防超扣及 finish/reject 通知 |
| 评分与统计 | 无 | `POST/GET /api/ratings`, `GET /api/stats/dishes`, `GET /api/stats/kitchens` | 仅 iOS 本地有 |

---

## 4. 登录、用户身份与权限体系分析

1. **当前身份割裂**：
   - 微信端使用 WorkBuddy Cloud 分配的 UUID（绑定微信 OpenID）；
   - iOS 本地使用 Cloudflare D1 `users` 表的独立 UUID（支持 Email / Apple / Google）。
   - **两端用户 ID 无法直接互通**。
2. **统一后端建议（需人工确认后再实施迁移）**：
   - **推荐方向**：以本地已成型的 **Cloudflare Workers + D1 + R2 (`backend/`)** 作为统一跨端 API 后端（iOS + 微信小程序 + H5 访客共享同一套业务逻辑与数据契约），同时为 `backend/` 新增微信登录端点（`POST /auth/wechat`，校验微信 `jscode2session`，保存 `wechat_openid`/`wechat_unionid`）及账号绑定机制（支持同一用户在微信与 iOS 间绑定邮箱/手机号或一次性绑定码合并身份）。
   - **前提与约束**：不擅自迁移或关闭现有线上 WorkBuddy Cloud / Supabase 数据；在微信小程序切后端前必须输出数据迁移/双写/灰度方案并经产品负责人确认。
   - **备选清理**：确认以 Cloudflare Workers 为主力后端后，应在 Phase 1 评估是否保留 `supabase_backend.dart` 作为可选适配器或归档，避免长期维护三套后端漂移。
3. **目标 RBAC 权限矩阵（Phase 1 必做）**：

| 权限项 | `owner`（店主） | `chef`（共管主厨） | `guest`（食客，邀请默认） | 非成员（公开厨房/H5 访客） |
| --- | --- | --- | --- | --- |
| 编辑/删除厨房、管理成员角色、重置/撤销邀请 | ✓ | ✗ | ✗ | ✗ |
| 创建/编辑/删除菜品、分类、排序 | ✓ | ✓ | ✗ | ✗ |
| 查看/修改食材库存、库存流水、缺料提醒 | ✓ | ✓ | ✗（仅看菜品是否可点/可做份数摘要） | ✗ |
| 查看私人菜谱（`is_recipe_public=0`） | ✓ | ✓ | ✗ | ✗ |
| 浏览授权菜单、下单、撤回自己待处理订单、评价 | ✓ | ✓ | ✓ | 公开或有效邀请链接受限会话 |
| 查看所有厨房订单、已看/接单/拒单/出餐 | ✓ | ✓ | ✗（仅看自己订单） | ✗ |

- **历史数据兼容规则**：已有 `kitchen_members.role = 'member'` 的历史共有人记录**默认映射/保留为 `chef` 权限**（不破坏已有家庭/情侣共同管菜单的习惯）；新建“邀请食客”通道写入 `role = 'guest'`，“邀请共同主厨”通道写入 `role = 'chef'`。

---

## 5. 数据库结构与兼容性分析

1. **D1（SQLite）特性与注意事项**：
   - `wrangler.jsonc` 已绑定 `database_id: ad422cf1-acb1-4312-b3ae-b88371740c16` 与 `migrations_dir: "migrations"`。**严禁修改已有 `0001_init.sql`**，所有后续变更必须使用递增迁移文件（`0002_*.sql`、`0003_*.sql`…）并附回滚说明。
   - SQLite 不支持 `SELECT ... FOR UPDATE`，但 D1 单库串行写入 + `DB.batch([...])` 在单事务内原子执行。并发安全必须通过 **条件 `UPDATE ... WHERE status = 'pending'` / `WHERE stock >= ?` + 检查 `meta.changes` 并在失败时回滚/补偿（或使用 D1/DO 事务保障）** 实现。
   - SQLite `PRAGMA foreign_keys = ON` 仅对当前连接生效，D1 每次 DELETE 依赖级联时需注意显式启用或显式删除子表。
2. **字段命名与前后端契约**：
   - 数据库表列统一 `snake_case`，JSON 响应建议保持现有字段不变（向后兼容），新增字段均设为可空或带安全默认值（如 `open_status TEXT NOT NULL DEFAULT 'open'`、`inventory_mode TEXT NOT NULL DEFAULT 'legacy'`）。
   - `kitchens.link_ingredients` 已在 `0001_init.sql` 存在；Phase 4 新增 `inventory_mode`（`light` / `smart` / `exact`）时，已有 `link_ingredients = 1` 且已录入食材的厨房自动映射为 `exact`，`link_ingredients = 0` 映射为 `light`，确保无缝兼容。

---

## 6. 可复用模块清单

| 平台/模块 | 文件路径 | 可直接复用的能力 |
| --- | --- | --- |
| 后端（Cloudflare Workers） | `backend/src/index.ts`, `backend/src/crypto.ts`, `backend/migrations/0001_init.sql` | Hono 路由骨架、JWT/PBKDF2/OIDC 验签、D1 全部核心表、R2 图片上传与分发、开关控制 |
| iOS 抽象接口与双模式 | `lib/services/kitchen_backend.dart`, `lib/services/cloudflare_backend.dart`, `lib/services/local_demo_backend.dart` | 清晰解耦的 `KitchenBackend` 抽象层、本地零配置体验模式 |
| iOS 状态与配置 | `lib/state/app_state.dart`, `lib/config/app_config.dart`, `lib/utils/availability.dart`, `lib/utils/meal_time.dart` | 购物车、红点已读状态、可做份数计算、就餐时段校验、编译期 Feature Flag |
| iOS 已有 UI 组件与测试 | `lib/widgets/common_widgets.dart`, `lib/screens/stats_screen.dart`, `test/widget_test.dart` | 通用卡片/空态/弹窗/Toast 组件、13 个端到端单测基线 |
| 微信端核心工具与测试 | `wechat:utils/meal-time.js`, `utils/dish-images.js`, `utils/dish-tags.js`, `utils/menu-sort.js`, `tests/*.test.cjs` | 成熟的业务纯函数、16 个测试文件、暖色系视觉参考与 4 张占位插画 |

---

## 7. 各阶段改造范围与依赖关系（校准版）

```mermaid
flowchart LR
  P0["Phase 0\n审计与基线"] --> P1["Phase 1\n权限/安全修复/邀请与跨端架构"]
  P1 --> P2["Phase 2\n私人餐厅/复古视觉/分享卡"]
  P1 --> P3["Phase 3\nAI 极速建菜单"]
  P1 --> P4["Phase 4\n三模式库存/预约预留/采购清单"]
  P2 --> P5["Phase 5\n好友厨房/许愿/请客邀请"]
  P4 --> P6["Phase 6\n多人饭局与聚餐协作"]
  P5 --> P6
  P5 --> P7["Phase 7\n美食回忆录与菜品故事"]
  P6 --> P7
  P2 --> P8["Phase 8\n主题引擎/商业化/运营数据"]
  P7 --> P8
```

- **Phase 1（校准后聚焦）**：由于 Cloudflare 后端、Apple/Google 登录、账号注销、默认私密开关、Release 隐藏开发设置已局部完成，本阶段重点转向：① **修复上述全部安全/IDOR/并发漏洞**；② **落地 `owner`/`chef`/`guest` 三角色权限与服务端校验**；③ **可撤销/分角色/带有效期邀请链接 + 二维码 + H5 免下载点餐入口**；④ **微信端接入统一后端的兼容方案（含 `/auth/wechat` 与账号绑定）**；⑤ **补齐订单通知（含 finish/reject）及推送方案评估**。
- **Phase 2（校准后聚焦）**：将本地 iOS 偏冷的纯黑白 `AppTheme` 升级为**现代复古小馆暖色 Design System**（对齐微信端暖色调与产品定位）；扩展 `Kitchen`（营业状态、店铺故事、主厨介绍、招牌菜、封面/头像）；重做顾客视角的私人小馆主页；实现可保存分享的菜单/邀请图片卡片；增加轻量新手引导；规划渐进式导航升级（仅为已上线功能露入口）。
- **Phase 3**：后端独立 AI Service（Provider 抽象，绝不泄露 Key 到客户端）+ 自然语言批量建菜（首期优先）+ 拍照/批量导图识菜 + 菜谱截图导入 + AI 示意图插画，所有结果先落草稿经用户确认。
- **Phase 4**：在已有 `link_ingredients` 和 `expires_at` 基础上扩展为 `light`（默认新厨房）/ `smart` / `exact` 三模式；未来预约订单允许缺料提交并生成待采购需求；精确模式增加预留/核销/取消释放事务；多订单汇总采购清单与确定性可做菜推荐。
- **Phase 5**：独立好友关系 + 收藏/最近访问厨房 + 美食许愿池 + 主厨请客邀请函 + 菜品点赞/收藏（复用已有 `dish_ratings` 评价）+ 有限厨房动态 + 熟人化文案改造。
- **Phase 6**：独立 `MealEvent` 领域模型（参与者、候选菜、投票、最终确认菜单、分工任务）+ `orders.meal_event_id` 兼容关联 + 复用 Phase 4 采购与库存预留。
- **Phase 7**：从已完成订单/饭局自动沉淀美食记录、用餐日历/时间轴/照片墙、菜品故事（联动已有 `dish_ratings` 与订单计数）、年度回忆卡片与严格隐私隔离。
- **Phase 8**：数据驱动 Theme Engine、服务端 Entitlement Service（IAP / 合规支付）、最小必要运营埋点（不默认开启收费）。

---

## 8. 技术风险与解决方案

| 风险 | 严重度 | 影响 | 解决方案 |
| --- | --- | --- | --- |
| 本地 `ios` 分支有 44 个未提交修改 + 整个 `backend/`，尚未纳入版本基线 | **高** | 后续按阶段建分支开发容易与未提交改动混杂，难以回滚 | **执行 Phase 1 前先请用户确认并提交/整理当前本地改动为独立基线提交**，再按 Phase 建特性分支 |
| Cloudflare D1 缺乏 `FOR UPDATE` 行锁，现有接单扣库存存在并发超扣风险 | **高** | 高并发/双击接单导致库存负数或重复扣减 | 改用条件 SQL 更新（`WHERE status='pending'`、`WHERE stock >= ?`）+ `DB.batch` 原子回滚校验，必要时按厨房维度引入 Cloudflare Durable Object 串行协调器 |
| `backend/src/index.ts` 多处未校验成员权限（badges/shortages/ratings）及 Google OIDC `aud` 放行 | **高（P0 安全）** | 跨厨房信息泄露与越权写入 | 列入 Phase 1 首个子任务立即修复并编写自动化越权单测覆盖 |
| 微信端（WorkBuddy Cloud）与 iOS 端（Cloudflare）用户/数据割裂 | **高** | 无法实现“iOS 建厨房 → 微信点菜”核心传播闭环 | 在 Phase 1 产出统一契约与 `/auth/wechat` + 账号绑定方案，经确认后渐进迁移小程序 API 层 |
| R2 图片通过 `/images/:key` 公开代理 | **中** | 若图片 URL 泄露，私密厨房照片可被未授权访问 | 短期保持 UUID 不可猜测路径；Phase 1/7 为私密回忆照片引入短时签名 Token 或鉴权代理 |
| 微信端 `wechat` 分支与 `ios` 分支分处独立 Git 历史树，单仓单目录无法同时检出 | **中** | 双端并行改代码需频繁切分支 | 推荐使用 `git worktree` 并行检出 `wechat` 与 `ios`，或长期演进为 Monorepo（经确认后） |

---

## 9. 推荐开发顺序与验收标准

### 推荐分批节奏
- **第 0 步（前置）**：确认并提交本地 `ios` 现有未提交改动，建立干净 Git 基线。
- **第一批（可邀请亲友真机使用）**：`Phase 1`（安全/权限修复 + `owner/chef/guest` + 邀请链接与 H5 免下载点餐 + 跨端登录对齐）→ `Phase 2`（复古小馆暖色 Design System + 私人厨房升级 + 菜单分享卡）。
- **第二批（显著降低建菜与维护门槛）**：`Phase 3`（先做自然语言批量建菜 + 拍照识菜）→ `Phase 4`（轻量默认模式 + 预约缺料放行 + 采购清单）。
- **第三批（建立差异化护城河）**：`Phase 5`（好友厨房/许愿/请客）→ `Phase 6`（多人饭局）。
- **第四批（长期留存与变现）**：`Phase 7`（美食回忆录）→ `Phase 8`（主题商店与权益体系）。

### 通用阶段验收门禁
- 每阶段完成后执行自动化测试（Flutter 单元测试 + Workers 后端接口/权限/并发测试 + 微信端 `npm test`）与静态检查（`flutter analyze` / `tsc --noEmit`）。
- 存在任何 **P0（数据丢失/安全越权/核心流程不可用）** 或 **P1（主要功能不完整/严重体验问题）** 时不标记验收通过。
- 每阶段结束输出变更清单、迁移脚本、测试结果与人工验收步骤，更新 `PROGRESS.md` 后暂停等待确认。
