# Tablekin 2.0 开发进度追踪（PROGRESS）

- **最后更新**：2026-12-06
- **当前阶段**：Phase 2 开发与自动化测试已完成，等待验收确认后进入 Phase 3

## 阶段进度表（3 / 9）

| 阶段 | 名称 | 优先级 | 状态 | 验收状态 | 备注 |
| --- | --- | --- | --- | --- | --- |
| Phase 0 | 项目审计与架构梳理 | P0 | **已完成** | 已确认 | 见 [AUDIT.md](./AUDIT.md) |
| Phase 1 | 基础体验、权限安全与跨端架构 | P0 | **已完成** | 已推 `origin/ios` (`50d45cd`) | 见 [PHASE1_REPORT.md](./PHASE1_REPORT.md) |
| Phase 2 | 私人餐厅与整体 UI/UX 升级 | P0 | **已完成** | 待人工验收 | 见 [PHASE2_REPORT.md](./PHASE2_REPORT.md)；后端 10/10 + Flutter 15/15 通过 |
| Phase 3 | AI 极速创建菜单 | P0 | 未开始 | — | 优先自然语言批量建菜 + 拍照识菜 |
| Phase 4 | 轻量化库存、智能备菜与采购 | P1 | 未开始 | — | 复用已有 `link_ingredients` 与 `expires_at` |
| Phase 5 | 好友厨房与熟人美食互动 | P1 | 未开始 | — | 复用已有 `dish_ratings` |
| Phase 6 | 多人饭局与聚餐协作 | P1 | 未开始 | — | 依赖 Phase 4 & 5 |
| Phase 7 | 美食回忆录与生活记录 | P2 | 未开始 | — | 依赖 Phase 5 & 6 |
| Phase 8 | 个性化主题、商业化与运营 | P2 | 未开始 | — | 待核心留存验证后启动 |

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
- 测试结果：`tsc --noEmit` 0 错误、后端测试 **10/10 通过**、`flutter analyze` 0 Error、`flutter test` **15/15 通过**。
