# Tablekin 2.0 · Phase 4 交付报告（轻量化库存、智能备菜与采购）

- **完成日期**：2026-12-07
- **分支**：`ios`（基于 Phase 3 提交 `ca93f4c`）
- **核心目标**：落地厨房级三库存模式（`light` / `smart` / `exact`）、区分即时单与未来预约单（预约缺料放行 + 库存预留 + 出餐核销 + 取消释放）、确定性规则可做菜推荐（含临期优先）以及多订单安全合并采购清单。

---

## 一、核心交付清单

### 1. D1 增量迁移
- 新增 [0005_phase4_inventory_prep_procurement.sql](../../backend/migrations/0005_phase4_inventory_prep_procurement.sql)：
  - `kitchens.inventory_mode`（`light` / `smart` / `exact`，存量厨房向后兼容：`link_ingredients = 0` 自动归为 `light`，其余保留 `exact`）。
  - `dishes.prep_status`（`ready` / `need_buy` / `reservation` / `unavailable`，轻量模式下手动标记菜品今日状态）。
  - `ingredients.stock_status`（`in_stock` / `low` / `out` / `unknown`，智能模式下定性余量状态，按历史数值自动回填）。
  - `stock_reservations`：预约单库存预留表（`UNIQUE(order_id, ingredient_id)`，状态机 `reserved` → `consumed` / `released`，幂等防重）。
  - `shopping_list_items`：厨房采购清单表（支持手动添加与多订单自动汇总项，支持勾选已买与一键同步入库）。

### 2. 确定性备菜引擎与安全采购合并（Workers）
- 新增 [inventory.ts](../../backend/src/inventory.ts)：
  - **安全单位归一化与多订单采购合并 (`mergeProcurementNeeds`)**：仅对同名且同维度可可靠换算的单位（如 `g`/`克`/`kg`/`斤`、`ml`/`毫升`/`L`）或完全相同的计数单位进行累加；不同维度单位（如 `500g` 与 `2条`）**绝不强行合并**，自动分列并标注 `unit_unmerged: true`。
  - **纯确定性备菜推荐 (`computePrepRecommendations`)**：输出 4 类清单——`expiring_priority`（临期食材优先做）、`can_make_now`（现在就能做）、`almost_ready`（只差 1–2 样食材）与 `need_buy`（需买菜/接受预约）。
- 更新 [index.ts](../../backend/src/index.ts)：
  - 新增模式/状态接口：`PATCH /api/kitchens/:id/inventory-mode`、`PATCH /api/dishes/:id/prep-status`、`PATCH /api/ingredients/:id/status`。
  - 升级 `computeDishAvailabilityMap`：按 `light` / `smart` / `exact` 差异化计算可做性，精确模式自动扣除有效 `stock_reservations` 预留量。
  - 升级订单生命周期：
    - `POST /api/orders/:id/accept`：`light` 模式直接放行；`smart` 模式直接接单并将缺料项加入采购清单；`exact` 模式区分即时单（扣除预留后校验可用余量并原子扣减）与**未来预约单（`order_date > today` 缺料放行，现有余量写入 `stock_reservations` 锁定，缺口自动进入 `shopping_list_items`）**。
    - `POST /api/orders/:id/finish`：幂等核销该订单的 `reserved` 预留记录为 `consumed` 并真实扣减库存写流水，重复调用不重复扣减。
    - 新增 `POST /api/orders/:id/release`：主厨取消已接预约单时自动释放预留（`released`）并清理该单未勾选自动采购项。
  - 新增备菜与采购接口（均严格限制 `owner` / `chef` 访问）：`GET /api/kitchens/:id/prep/recommendations`、`GET /api/kitchens/:id/shopping-list`、`POST /api/kitchens/:id/shopping-list/generate`、`POST /api/kitchens/:id/shopping-list/items`、`PATCH /api/shopping-list/items/:itemId`（支持 `restock: true` 买好一键入库）、`DELETE /api/shopping-list/items/:itemId`、`POST /api/kitchens/:id/shopping-list/clear-checked`。

### 3. Flutter 客户端与交互升级
- 新增 [prep_shopping_screen.dart](../../lib/screens/prep_shopping_screen.dart)（智能备菜与多订单采购中心）：
  - 顶部模式指示与一键切换；「今日可做推荐」支持临期优先、只差 1–2 样一键加采购、轻量模式一键切换菜品状态；「多订单采购清单」支持从进行中订单一键合并生成、不同单位独立提示、手动记一笔、勾选并一键入库、清空已买。
- 升级 [kitchen_form_screen.dart](../../lib/screens/kitchen_form_screen.dart)：新厨房默认选择 `light`（轻量模式·推荐），支持 `轻量` / `智能` / `精确` 三模式自由切换。
- 升级 [manage_screen.dart](../../lib/screens/manage_screen.dart)：新增「智能备菜与采购清单」入口，并将原二元开关升级为「库存管理模式」三模式选择器。
- 升级 [ingredients_screen.dart](../../lib/screens/ingredients_screen.dart)：智能模式下支持 1-tap 切换定性状态（家里有/快用完/没有了/不确定）；精确模式下清晰展示「预约已预留 X · 当前可用 Y」。
- 升级 [cart_screen.dart](../../lib/screens/cart_screen.dart) & [order_detail_screen.dart](../../lib/screens/order_detail_screen.dart)：未来日期预约单即使部分食材暂缺也允许顺畅提交预约；主厨接预约单后清晰反馈预留项与自动加入采购清单数量。
- 同步更新数据层：[models.dart](../../lib/models/models.dart)、[kitchen_backend.dart](../../lib/services/kitchen_backend.dart)、[cloudflare_backend.dart](../../lib/services/cloudflare_backend.dart)、[local_demo_backend.dart](../../lib/services/local_demo_backend.dart)、[supabase_backend.dart](../../lib/services/supabase_backend.dart)、[error_messages.dart](../../lib/utils/error_messages.dart)。

---

## 二、测试与验证结果

| 验证项 | 命令 | 结果 |
| --- | --- | --- |
| 本地 D1 迁移 (`0005_phase4_inventory_prep_procurement.sql`) | `npm run db:migrate:local` | **通过（12 条 SQL 全部执行成功）** |
| 后端 TypeScript 类型检查 | `cd backend && npm run typecheck` | **0 errors** |
| 后端集成测试（Phase 1 + 2 + 3 + 4） | `cd backend && npm test` | **12/12 passed**（覆盖三模式切换、RBAC、预约缺料放行+预留锁库+即时单防超卖+取消释放+出餐幂等核销、不兼容单位防强合并、采购一键入库） |
| Flutter 静态分析 | `flutter analyze --no-fatal-infos` | **0 errors, 0 warnings** |
| Flutter 单元与组件测试 | `flutter test` | **19/19 passed**（含 Demo 三模式/预约/预留/采购入库测试及 `PrepShoppingScreen` 组件渲染测试） |

### 如实说明未验证项
- 未执行远程生产 Cloudflare D1 迁移（`--remote`）或部署生产 Worker。
- 未在 iOS 真机上实测跨设备并发接预约单与即时单的交互提示。
