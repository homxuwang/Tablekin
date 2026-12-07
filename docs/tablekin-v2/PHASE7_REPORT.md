# Tablekin 2.0 · Phase 7 交付报告（美食回忆录与生活记录）

- **完成日期**：2026-12-07
- **分支**：`ios`（基于 Phase 6 提交 `c274a3b`）
- **核心目标**：落地默认私密且具细粒度可见性控制的美食回忆录体系，支持从已完成点单/多人饭局一键幂等沉淀回忆、同桌参与者共同补充照片与留言、时间轴/用餐日历/照片墙多视图浏览与筛选、菜品故事与真实制作历史统计，以及基于真实数据的月度/年度复古 PNG 回忆分享卡。

---

## 一、核心交付清单

### 1. D1 增量迁移
- 新增 [0008_phase7_food_memories.sql](../../backend/migrations/0008_phase7_food_memories.sql)：
  - `dishes.story`：菜品主厨故事与制作心得字段。
  - `meal_memories`：美食回忆主表，默认 `visibility = 'private'`（支持 `private` / `participants` / `friends`），并通过部分唯一索引 `idx_meal_memories_order` 与 `idx_meal_memories_event` 保证同一订单或同一饭局一键沉淀回忆幂等不重复。
  - `memory_dishes`、`memory_participants`、`memory_photos`、`memory_notes`：记录当晚菜单、同桌参与者、协作上传照片及同桌留言。

### 2. 后端回忆录、菜品故事与隐私权限控制（Workers）
- 更新 [index.ts](../../backend/src/index.ts)：
  - **严格可见性与屏蔽拦截 (`getMemoryAccess`)**：
    - 新建回忆默认 `private`（仅作者可见）；切换 `participants` 后仅同桌参与者可浏览并共同上传照片/发表留言；切换 `friends` 后仅已互加好友可见。
    - 一旦与作者存在双向拉黑关系（`isBlockedBetween`），即使曾为好友或参与者也立即阻断（`403`）。
    - 上传照片复用 R2 `POST /api/images/upload?kind=memory`，并强制校验 `imagePath.startsWith("${uid}/")` 防止跨用户 R2 路径窃取。
  - **核心 API**：
    - `GET /api/memories`（支持按 `kitchenId`、`dishId`、`participantId`、`month`、`year`、`scope` 筛选，严格经过 `getMemoryAccess` 过滤）。
    - `POST /api/memories`、`POST /api/memories/from-order/:orderId`（幂等返回 `already_exists`）、`POST /api/memories/from-meal-event/:eventId`（幂等返回 `already_exists`）。
    - `GET/PATCH/DELETE /api/memories/:id`（仅作者可修改可见性、标题/故事或删除）。
    - `POST/DELETE /api/memories/:id/photos`、`POST/DELETE /api/memories/:id/notes`（协作传图与留言，上传者/作者可删除）。
    - `GET /api/memories/summary?year=YYYY&month=MM`：100% 基于本人参与/创建的真实回忆聚合统计（记录餐次、尝过菜品数、照片数、留言数、高频拿手菜、最常同桌饭友、氛围分布与活跃日期，绝无虚构数据）。
    - `GET/PATCH /api/dishes/:id/story`：返回菜品主厨故事、真实已完成制作次数、可见回忆数、评分与制作历史时间线（私密回忆绝不向其他用户泄露）；仅厨房 `owner`/`chef` 可编辑故事。

### 3. Flutter 美食回忆录与全链路入口集成
- 新增 [food_memories_screen.dart](../../lib/screens/food_memories_screen.dart)：
  - `FoodMemoriesScreen`：内置 **时间轴 / 用餐日历 / 照片墙** 三视图切换、按厨房与同桌好友筛选、手动「记一顿」表单（默认 `private` 仅自己可见）。
  - `FoodMemoryDetailScreen`：展示当晚菜单、同桌参与者、作者一键调整可见范围、同桌共同传图（`餐桌相册`）与即时留言（`同桌留言`）。
  - `MemoryShareCardSheet`：支持 **月度回忆卡** 与 **年度回忆录** 切换，基于 `RepaintBoundary` 导出 3x 高清复古纸感 PNG 分享卡。
  - `showCaptureMemorySheet`：可复用一键沉淀弹窗（默认私密，可勾选同桌/好友可见）。
- 全链路入口接入：
  - [dish_detail_screen.dart](../../lib/screens/dish_detail_screen.dart)：新增「菜品故事与制作记录」区块（主厨可编辑故事心得、展示真实制作次数、回忆写真与历史时间线跳转）。
  - [order_detail_screen.dart](../../lib/screens/order_detail_screen.dart)：已完成订单新增「沉淀为美食回忆」主按钮。
  - [meal_events_screen.dart](../../lib/screens/meal_events_screen.dart)：已确认/已结束饭局新增「沉淀为美食回忆（支持同桌传图留言）」入口。
  - [settings_screen.dart](../../lib/screens/settings_screen.dart)（「我的」Tab）：新增「美食生活与社交」卡片，直达美食回忆录、月度/年度回忆分享卡与好友请客中心。
- 同步更新数据层：[models.dart](../../lib/models/models.dart)、[kitchen_backend.dart](../../lib/services/kitchen_backend.dart)、[cloudflare_backend.dart](../../lib/services/cloudflare_backend.dart)、[local_demo_backend.dart](../../lib/services/local_demo_backend.dart)（预置 2 篇演示回忆与招牌菜故事）、[supabase_backend.dart](../../lib/services/supabase_backend.dart)、[error_messages.dart](../../lib/utils/error_messages.dart)。

---

## 二、测试与验证结果

| 验证项 | 命令 | 结果 |
| --- | --- | --- |
| 本地 D1 迁移 (`0008_phase7_food_memories.sql`) | `npm run db:migrate:local` | **通过（17 条 SQL 全部执行成功）** |
| 后端 TypeScript 类型检查 | `cd backend && npm run typecheck` | **0 errors** |
| 后端集成测试（Phase 1–7） | `cd backend && npm test` | **15/15 passed**（新增 [phase7.test.mjs](../../backend/tests/phase7.test.mjs)，覆盖默认私密隔离、订单/饭局一键幂等沉淀、参与者协作 R2 传图与留言、跨用户 R2 路径注入拦截、拉黑即时收回权限、菜品故事与真实统计不泄露私密回忆、年度汇总统计与条件筛选） |
| Flutter 静态分析 | `flutter analyze --no-fatal-infos` | **0 errors, 0 warnings** |
| Flutter 单元与组件测试 | `flutter test` | **25/25 passed**（含 Phase 7 Demo 回忆录全流程单测，以及 `FoodMemoriesScreen` 三视图、`FoodMemoryDetailScreen`、`MemoryShareCardSheet`、`DishDetailScreen` 菜品故事渲染测试） |

### 如实说明未验证项
- 未执行远程生产 Cloudflare D1 迁移（`--remote`）或部署生产 Worker。
- 未在真实 iOS 真机上验证 `image_picker` 相册选图与系统分享面板导出 PNG 卡片的交互体验。
