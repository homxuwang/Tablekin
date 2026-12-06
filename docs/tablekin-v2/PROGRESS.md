# Tablekin 2.0 开发进度追踪（PROGRESS）

- **最后更新**：2026-12-06
- **当前阶段**：Phase 1 开发与自动化测试已完成，等待验收确认后进入 Phase 2

## 阶段进度表（2 / 9）

| 阶段 | 名称 | 优先级 | 状态 | 验收状态 | 备注 |
| --- | --- | --- | --- | --- | --- |
| Phase 0 | 项目审计与架构梳理 | P0 | **已完成** | 已确认 | 见 [AUDIT.md](./AUDIT.md) |
| Phase 1 | 基础体验、权限安全与跨端架构 | P0 | **已完成** | 待人工验收 | 见 [PHASE1_REPORT.md](./PHASE1_REPORT.md)；后端 9/9 + Flutter 14/14 通过 |
| Phase 2 | 私人餐厅与整体 UI/UX 升级 | P0 | 未开始 | — | 现代复古小馆 Design System、厨房个性化与分享卡 |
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
- 输出 `AUDIT.md`、`ROADMAP.md`、`PROGRESS.md`。

### Phase 1（2026-12-06）
- 新增 D1 增量迁移 `backend/migrations/0002_phase1_roles_invites_and_auth.sql`（仅本地验证，未动生产库）。
- 修复全部 P0 IDOR / OIDC / 权限越权问题，落地 `owner`/`chef`/`guest` 三角色与派生可用性接口 `/api/kitchens/:id/availability`。
- 加固 D1 `acceptOrder` 并发防超扣、`adjustStock` 幂等重放与乐观锁、`reorder` 冲突检测。
- 实现分角色/有效期/可撤销邀请链接及 H5 免下载点餐入口（`/invite/:code` + `/h5/api/*`），撤销立即失效。
- 新增 `/auth/wechat`、`/api/auth/link-code`、`/api/auth/link-claim`、`/api/push-tokens` 与完整订单/成员通知。
- 更新 Flutter 客户端模型、三套 Backend 适配器与成员/邀请/菜单/下厨/点单页面。
- 测试结果：`tsc --noEmit` 0 错误、后端集成测试 **9/9 通过**、`flutter analyze` 0 Error、`flutter test` **14/14 通过**。
