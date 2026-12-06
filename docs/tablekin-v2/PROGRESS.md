# Tablekin 2.0 开发进度追踪（PROGRESS）

- **最后更新**：2026-12-06
- **当前阶段**：Phase 0 已完成，等待确认后进入 Phase 1

## 阶段进度表（1 / 9）

| 阶段 | 名称 | 优先级 | 状态 | 验收状态 | 备注 |
| --- | --- | --- | --- | --- | --- |
| Phase 0 | 项目审计与架构梳理 | P0 | **已完成** | 待人工审阅 | 已输出 `AUDIT.md`、`ROADMAP.md`、`PROGRESS.md` |
| Phase 1 | 基础体验、权限安全与跨端架构 | P0 | 未开始 | — | 需先处理本地 `ios` 未提交改动基线 |
| Phase 2 | 私人餐厅与整体 UI/UX 升级 | P0 | 未开始 | — | 需将本地黑白主题升级为复古暖色 Design System |
| Phase 3 | AI 极速创建菜单 | P0 | 未开始 | — | 优先自然语言批量建菜 + 拍照识菜 |
| Phase 4 | 轻量化库存、智能备菜与采购 | P1 | 未开始 | — | 复用已有 `link_ingredients` 与 `expires_at` |
| Phase 5 | 好友厨房与熟人美食互动 | P1 | 未开始 | — | 复用已有 `dish_ratings` |
| Phase 6 | 多人饭局与聚餐协作 | P1 | 未开始 | — | 依赖 Phase 4 & 5 |
| Phase 7 | 美食回忆录与生活记录 | P2 | 未开始 | — | 依赖 Phase 5 & 6 |
| Phase 8 | 个性化主题、商业化与运营 | P2 | 未开始 | — | 待核心留存验证后启动 |

---

## Phase 0 完成记录（2026-12-06）

### 已完成工作
- 已执行 `git fetch --all --prune`，核实本地 `ios`（`381cda1`）与 `wechat`（`072f089`）均已同步远端最新提交；保护了本地 `ios` 分支上的 44 个未提交修改文件及新增 `backend/` 目录。
- 已完成 `ios`（含本地未提交改动与 `backend/` Cloudflare Workers 后端）和 `wechat` 双分支源码审计。
- 已运行基线静态检查与单元测试：
  - `flutter test`：13/13 通过
  - `cd backend && npx tsc --noEmit`：0 错误通过
- 已生成：
  - [AUDIT.md](./AUDIT.md)
  - [ROADMAP.md](./ROADMAP.md)
  - [PROGRESS.md](./PROGRESS.md)

### 待决策事项（进入 Phase 1 前）
1. **本地未提交改动处理**：是否先将当前 `ios` 分支上未提交的本地迭代（Cloudflare 后端 + Apple/Google 登录 + 评分 + 食材开关/保质期等）整理提交为一个基线 commit，再基于其创建 `feat/tablekin-v2-phase-1` 分支？
2. **统一后端确认**：是否确认以 `backend/`（Cloudflare Workers + D1 + R2）作为 iOS、微信小程序与 H5 的唯一长期统一后端（并保留 `wechat` 现网 WorkBuddy Cloud 不擅自迁移，待联调验证后再切流）？
3. **视觉方向确认**：当前本地 `ios` 分支已改为纯黑白极简风，Phase 2 是否按参考对话切换为「现代复古小馆」暖色系（奶油白、暖棕、橄榄绿）？
