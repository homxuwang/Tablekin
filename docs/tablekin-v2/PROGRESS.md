# Tablekin 2.0 开发进度追踪（PROGRESS）

- **最后更新**：2026-12-07
- **当前阶段**：Phase 0–8 全部完成并已推送至 `origin/ios`（见 [HANDOFF.md](./HANDOFF.md) 了解后续生产部署与跨端上线任务）

## 阶段进度表（9 / 9）

| 阶段 | 名称 | 优先级 | 状态 | 验收状态 | 备注 |
| --- | --- | --- | --- | --- | --- |
| Phase 0 | 项目审计与架构梳理 | P0 | **已完成** | 已确认 | 见 [AUDIT.md](./AUDIT.md) |
| Phase 1 | 基础体验、权限安全与跨端架构 | P0 | **已完成** | 已推 `origin/ios` (`50d45cd`) | 见 [PHASE1_REPORT.md](./PHASE1_REPORT.md) |
| Phase 2 | 私人餐厅与整体 UI/UX 升级 | P0 | **已完成** | 已推 `origin/ios` (`9fc70e4`) | 见 [PHASE2_REPORT.md](./PHASE2_REPORT.md) |
| Phase 3 | AI 极速创建菜单 | P0 | **已完成** | 已推 `origin/ios` (`ca93f4c`) | 见 [PHASE3_REPORT.md](./PHASE3_REPORT.md) |
| Phase 4 | 轻量化库存、智能备菜与采购 | P1 | **已完成** | 已推 `origin/ios` (`5ac5e97`) | 见 [PHASE4_REPORT.md](./PHASE4_REPORT.md) |
| Phase 5 | 好友厨房与熟人美食互动 | P1 | **已完成** | 已推 `origin/ios` (`83f0c85`) | 见 [PHASE5_REPORT.md](./PHASE5_REPORT.md) |
| Phase 6 | 多人饭局与聚餐协作 | P1 | **已完成** | 已推 `origin/ios` (`c274a3b`) | 见 [PHASE6_REPORT.md](./PHASE6_REPORT.md) |
| Phase 7 | 美食回忆录与生活记录 | P2 | **已完成** | 已推 `origin/ios` (`239f264`) | 见 [PHASE7_REPORT.md](./PHASE7_REPORT.md) |
| Phase 8 | 个性化主题、商业化与运营 | P2 | **已完成** | 已推 `origin/ios` | 见 [PHASE8_REPORT.md](./PHASE8_REPORT.md)；后端 16/16 + Flutter 27/27 通过 |

---

## 阶段完成记录

### Phase 0（2026-12-06）
- 完成双端代码与本地未提交改动审计，整理基线提交 `0a05e4e` 并推送至 `origin/ios`。

### Phase 1（2026-12-06）
- 落地 `owner`/`chef`/`guest` RBAC、修复全部 P0 IDOR/OIDC/并发缺陷、分角色可撤销邀请链接与 H5 免下载点餐、跨端账号合并，推送至 `origin/ios` (`50d45cd`)。

### Phase 2（2026-12-06）
- 升级为现代复古餐厅菜单 Design System（浅色纸感 + 深色暖棕 + 3 套小馆氛围预设）。
- 新增 D1 增量迁移 `0003_phase2_private_bistro.sql`（营业状态、主厨介绍、店铺故事、可预约时段、主题、菜单样式、招牌菜），并同步至 H5 点餐页。
- 重做小馆主页（招牌菜推荐、列表/大图切换、打烊保护）、升级 4 Tab 真实导航、新增 4 模板高清 PNG 菜单分享卡与可跳过 4 步开店引导。
- 测试结果：`tsc --noEmit` 0 错误、后端测试 **10/10 通过**、`flutter analyze` 0 Error、`flutter test` **15/15 通过**；已推送至 `origin/ios` (`9fc70e4`)。

### Phase 3（2026-12-07）
- 新增 D1 增量迁移 `0004_phase3_ai_menu_drafts.sql`（`ai_menu_batches`、`ai_dish_drafts`、`ai_usage_logs`），确保未确认 AI 草稿与正式菜单/库存表严格隔离。
- 新增服务端 Provider 抽象 AI 引擎 `backend/src/ai.ts`（支持 OpenAI-compatible 云端模型与本地中式家常菜兜底解析），托管密钥、严格 JSON Schema 校验、跨用户 R2 路径隔离、突发限流与每日配额控制，并修复 `/api/images/upload` 无 `Content-Length` 流上传问题。
- 落地 `AiMenuWizardScreen`（一句话批量建菜、拍照/批量导图识菜、菜谱提取、草稿断点续审、显式确认落库且默认不自动关联库存扣减），并接入厨房管理页与菜品管理页。
- 测试结果：`tsc --noEmit` 0 错误、后端测试 **11/11 通过**、`flutter analyze` 0 Error / 0 Warning、`flutter test` **17/17 通过**；已推送至 `origin/ios` (`ca93f4c`)。

### Phase 4（2026-12-07）
- 新增 D1 增量迁移 `0005_phase4_inventory_prep_procurement.sql`（`inventory_mode`、`prep_status`、`stock_status`、`stock_reservations`、`shopping_list_items`）及确定性备菜与安全采购合并引擎 `backend/src/inventory.ts`。
- 落地厨房级三库存模式（新厨房表单默认轻量模式）、未来预约单缺料放行与库存预留/核销/释放闭环、临期优先与只差 1–2 样可做菜推荐，以及不强行合并异构单位的多订单采购清单。
- 新增 Flutter `PrepShoppingScreen` 并升级厨房管理、食材页、新建厨房表单与购物车预约放行逻辑。
- 测试结果：`tsc --noEmit` 0 错误、后端测试 **12/12 通过**、`flutter analyze` 0 Error / 0 Warning、`flutter test` **19/19 通过**；已推送至 `origin/ios` (`5ac5e97`)。

### Phase 5（2026-12-07）
- 新增 D1 增量迁移 `0006_phase5_friends_wishes_invites_social.sql`（个人好友码、`friendships`、`user_blocks`、`user_reports`、`dish_wishes`、`treat_invitations`、`dish_reactions`）。
- 升级服务端 `canViewKitchen` 以支持好友串门与拉黑即时阻断；落地独立好友管理、有限熟人动态、许愿池（支持转菜单草稿或预约单）、请客邀请函 RSVP 及菜品点赞/收藏/轻表情互动。
- 新增 Flutter `FriendsSocialScreen` 与 `WishPoolScreen`，并集成至首页串门视图、菜单页、菜品详情页与厨房管理页。
- 测试结果：`tsc --noEmit` 0 错误、后端测试 **13/13 通过**、`flutter analyze` 0 Error / 0 Warning、`flutter test` **21/21 通过**；已推送至 `origin/ios` (`83f0c85`)。

### Phase 6（2026-12-07）
- 新增 D1 增量迁移 `0007_phase6_meal_events.sql`（`orders.meal_event_id` 唯一部分索引、`meal_events`、`meal_participants`、`meal_candidate_dishes`、`meal_votes`、`meal_menu_items`、`meal_tasks`）。
- 落地独立多人饭局状态机、邀请码加入、RSVP 与忌口备注、共同选菜与投票、主厨敲定最终菜单（原子 `confirming` 锁 + 唯一关联单 + 复用 Phase 4 库存预留与采购清单 + `409` 幂等防重扣）、结束核销与取消释放、以及无付款/无 AA 的聚餐分工带菜体系。
- 新增 Flutter `MealEventsScreen` 与 `MealEventDetailScreen`，并接入首页动态卡片与点单页顶栏入口。
- 测试结果：`tsc --noEmit` 0 错误、后端测试 **14/14 通过**、`flutter analyze` 0 Error / 0 Warning、`flutter test` **23/23 通过**；已推送至 `origin/ios` (`c274a3b`)。

### Phase 7（2026-12-07）
- 新增 D1 增量迁移 `0008_phase7_food_memories.sql`（`dishes.story`、`meal_memories` 含订单/饭局部分唯一索引与默认 `private`、`memory_dishes`、`memory_participants`、`memory_photos`、`memory_notes`）。
- 落地严格默认私密与细粒度可见性控制（`private` / `participants` / `friends` + 拉黑即时收回 + R2 路径归属校验）、订单/饭局一键幂等沉淀回忆、同桌共同传图与留言、菜品故事与真实制作历史、以及真实聚合月度/年度统计接口。
- 新增 Flutter `FoodMemoriesScreen`（时间轴/用餐日历/照片墙 + 筛选）、`FoodMemoryDetailScreen`、`MemoryShareCardSheet`（月度/年度 3x PNG 复古分享卡），并接入菜品详情、订单详情、饭局详情与「我的」页面。
- 测试结果：`tsc --noEmit` 0 错误、后端测试 **15/15 通过**、`flutter analyze` 0 Error / 0 Warning、`flutter test` **25/25 通过**；已推送至 `origin/ios` (`239f264`)。

### Phase 8（2026-12-07）
- 新增 D1 增量迁移 `0009_phase8_themes_entitlements_analytics.sql`（`user_entitlements`、`purchase_receipts` 交易唯一防重放、`analytics_events` 最小匿名漏斗埋点）。
- 落地数据驱动 6 套主题引擎（3 套永久免费 + 3 套 Plus 进阶，不复制业务页面代码）、服务端 Entitlement 强门控（Plus 主题写入校验 + 4 倍 AI 日配额）、fail-closed 合规支付验签框架，以及严禁上传菜谱与照片的双重白名单匿名埋点。
- 新增 Flutter `ThemePlusScreen`（实时主题预览、多厨房应用、透明 Tablekin Plus 权益中心与恢复购买），并在「我的」与厨房管理页接入入口及隐私统计开关。
- 测试结果：`tsc --noEmit` 0 错误、后端测试 **16/16 通过**、`flutter analyze` 0 Error / 0 Warning、`flutter test` **27/27 通过**。
