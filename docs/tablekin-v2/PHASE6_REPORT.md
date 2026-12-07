# Tablekin 2.0 · Phase 6 交付报告（多人饭局与聚餐协作）

- **完成日期**：2026-12-07
- **分支**：`ios`（基于 Phase 5 提交 `83f0c85`）
- **核心目标**：建立独立于单人点单的 `MealEvent` 多人饭局模型，落地饭局状态机、邀请码/好友加入、RSVP 与忌口备注、多人候选菜提名与投票、主厨敲定最终菜单与份数（幂等复用 Phase 4 库存预留与多订单采购清单，绝不重复扣减）、聚餐分工带菜/买菜认领与完成打卡；严格不引入真实付款、AA 分账或转账能力。

---

## 一、核心交付清单

### 1. D1 增量迁移
- 新增 [0007_phase6_meal_events.sql](../../backend/migrations/0007_phase6_meal_events.sql)：
  - `orders.meal_event_id`：可空外键列 + `UNIQUE` 部分索引 `idx_orders_meal_event ON orders(meal_event_id) WHERE meal_event_id IS NOT NULL`，从数据库层保证同一场饭局最多只生成 1 张关联总单，彻底防止并发或重复确认导致的库存双预留/双扣减。
  - `meal_events`：饭局主表（`planning` / `voting` / `confirming` / `confirmed` / `completed` / `cancelled` 状态机、专属邀请码 `code`、日期时间、地点备注与 `linked_order_id`）。
  - `meal_participants`：饭局参与者与 RSVP 表（`host` / `co_host` / `guest`，`going` / `maybe` / `declined` + 忌口/饮食备注）。
  - `meal_candidate_dishes` 与 `meal_votes`：候选菜池（支持厨房菜单菜品或自由提名）与唯一投票表 `UNIQUE(candidate_id, user_id)`。
  - `meal_menu_items`：主厨敲定的最终菜单与份数明细表。
  - `meal_tasks`：聚餐分工带菜/采购表（`bring_dish` / `buy_ingredient` / `bring_drink` / `prep`，支持 `open` / `claimed` / `done`；零收款/零 AA 字段）。

### 2. 后端多人饭局协作接口与幂等闭环（Workers）
- 更新 [index.ts](../../backend/src/index.ts)：
  - **饭局列表与创建**：`GET /api/meal-events`、`POST /api/kitchens/:id/meal-events`（仅厨房 `owner`/`chef` 可发起，支持创建时直接邀请好友及预置候选菜，并向受邀好友发送站内通知）。
  - **加入、详情与 RSVP**：`POST /api/meal-events/join`（按饭局码加入，拦截拉黑关系与已取消/已结束饭局）、`GET /api/meal-events/:id`（参与者或厨房管理者可见）、`POST /api/meal-events/:id/rsvp`（更新赴约状态与忌口备注）。
  - **共同选菜与投票**：`POST /api/meal-events/:id/candidates`（添加候选菜并自动投票）、`DELETE /api/meal-events/:id/candidates/:candidateId`、`POST /api/meal-events/:id/candidates/:candidateId/vote`（切换投票，仅 `planning`/`voting` 阶段开放）。
  - **主厨敲定最终菜单（原子幂等 + 复用 Phase 4）**：`POST /api/meal-events/:id/confirm-menu`：
    - 使用条件更新 `UPDATE meal_events SET status = 'confirming' WHERE id = ? AND status IN ('planning', 'voting')` 作为原子锁；重复确认或并发确认直接返回 `409 meal_event_already_confirmed`。
    - 自动创建单张关联 `orders`（`meal_event_id = eventId`）与 `order_items`，并直接复用 Phase 4 引擎（未来饭局走 `stock_reservations` 预留 + 缺口自动写入 `shopping_list_items`；当日精准模式走条件扣减；异常时自动回滚至 `voting`）。
  - **结束与取消闭环**：`POST /api/meal-events/:id/complete`（幂等核销关联订单的库存预留并标记订单与饭局完成）；`POST /api/meal-events/:id/cancel`（自动释放 `stock_reservations` 并清理该关联单自动生成的未勾选采购项）。
  - **聚餐分工带菜**：`POST /api/meal-events/:id/tasks`、`POST /api/meal-events/:id/tasks/:taskId/claim`、`POST /api/meal-events/:id/tasks/:taskId/done`、`DELETE /api/meal-events/:id/tasks/:taskId`。

### 3. Flutter 多人饭局协作界面与入口集成
- 新增 [meal_events_screen.dart](../../lib/screens/meal_events_screen.dart)：
  - `MealEventsScreen`：展示我发起和参与的饭局列表、支持「输入饭局码加入」、以及「发起饭局」底部表单（挑选受邀好友与初始候选菜）。
  - `MealEventDetailScreen`：饭局信息头卡（含一键复制饭局码、状态标签、关联备菜采购直达入口）、RSVP 与忌口管理、共同选菜与投票（支持从厨房菜单挑选或自定义提名）、主厨「敲定最终菜单与份数」弹窗（带 Phase 4 预留与待采购反馈）、聚餐分工带菜认领/打卡/删除，以及完成与取消饭局操作。
- 集成首页与点单入口：
  - 更新 [home_screen.dart](../../lib/screens/home_screen.dart)：在首页新增「多人饭局」暖色动态卡片（有进行中饭局时直达详情并提供「全部」入口；无进行中饭局时提供快捷入口）。
  - 更新 [orders_screen.dart](../../lib/screens/orders_screen.dart)：点单页顶栏右侧新增「多人饭局」胶囊入口。
- 同步更新数据层：[models.dart](../../lib/models/models.dart)、[kitchen_backend.dart](../../lib/services/kitchen_backend.dart)、[cloudflare_backend.dart](../../lib/services/cloudflare_backend.dart)、[local_demo_backend.dart](../../lib/services/local_demo_backend.dart)（预置演示饭局 `#951` `EVT2026A`）、[supabase_backend.dart](../../lib/services/supabase_backend.dart)、[error_messages.dart](../../lib/utils/error_messages.dart)。

---

## 二、测试与验证结果

| 验证项 | 命令 | 结果 |
| --- | --- | --- |
| 本地 D1 迁移 (`0007_phase6_meal_events.sql`) | `npm run db:migrate:local` | **通过（17 条 SQL 全部执行成功）** |
| 后端 TypeScript 类型检查 | `cd backend && npm run typecheck` | **0 errors** |
| 后端集成测试（Phase 1–6） | `cd backend && npm test` | **14/14 passed**（新增 [phase6.test.mjs](../../backend/tests/phase6.test.mjs)，覆盖饭局创建/邀好友、邀请码加入、RSVP、提名与投票、分工认领/完成、主厨敲定最终菜单并复用 Phase 4 预留与采购、二次确认 `409` 幂等拦截、饭局结束核销预留不双扣、饭局取消释放预留与自动清理采购项） |
| Flutter 静态分析 | `flutter analyze --no-fatal-infos` | **0 errors, 0 warnings** |
| Flutter 单元与组件测试 | `flutter test` | **23/23 passed**（含 Phase 6 Demo 饭局全流程/幂等单测，以及 `MealEventsScreen` 与 `MealEventDetailScreen` 组件渲染测试） |

### 如实说明未验证项
- 未执行远程生产 Cloudflare D1 迁移（`--remote`）或部署生产 Worker。
- 未在多台真实 iOS 设备间联调多人实时刷新与远程推送通知。
