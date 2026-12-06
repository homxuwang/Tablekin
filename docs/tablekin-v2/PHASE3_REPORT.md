# Tablekin 2.0 · Phase 3 交付报告（AI 极速创建菜单）

- **完成日期**：2026-12-07
- **分支**：`ios`（基于 Phase 2 提交 `9fc70e4`）
- **核心目标**：落地 Provider 抽象的服务端 AI 菜单引擎，支持**自然语言一句话批量建菜、拍照/批量导图识菜、菜谱文本/截图提取**，并严格执行**草稿隔离与显式确认落库**机制，确保未经确认的 AI 配方绝不污染正式菜单或自动扣减家里库存。

---

## 一、核心交付清单

### 1. D1 增量迁移（草稿暂存与配额表）
- 新增 [0004_phase3_ai_menu_drafts.sql](../../backend/migrations/0004_phase3_ai_menu_drafts.sql)：
  - `ai_menu_batches`：记录每次 AI 生成批次（`mode`：`text` / `photo` / `batch_photo` / `recipe_extract`、`provider`、`model`、`degraded`、`warning`、`status`：`draft` / `confirmed` / `discarded`）。
  - `ai_dish_drafts`：隔离存储未确认菜品草稿（`name`、`category_name`、`description`、`recipe`、`tags`、`image_paths`、`suggested_ingredients`、`is_signature`、`confidence`、`status`、`created_dish_id`）。
  - `ai_usage_logs`：按用户与北京时间自然日记录调用次数与降级状态，用于配额控制与可观测性（不存原始照片或密钥）。

### 2. Provider 抽象 AI 服务层（服务端托管密钥 + 严格 Schema 校验 + 降级）
- 新增 [ai.ts](../../backend/src/ai.ts)：
  - 抽象 4 类接口：`TextParserProvider`、`VisionProvider`、`RecipeExtractionProvider`、`ImageGenerationProvider`。
  - **云端 Provider (`OpenAiCompatibleAiProvider`)**：仅从 Worker Secret 读取 `AI_API_KEY`（绝不下发前端，也不写入 `wrangler.jsonc`），支持 OpenAI / DeepSeek / 通义千问 / OpenRouter 等 OpenAI-compatible 接口；支持 `25s` 超时中断、JSON 严格提取与异常自动降级。
  - **本地确定性引擎 (`RuleBasedFallbackProvider`)**：在未配置云端密钥或云端异常时自动生效——内置中式家常菜知识库与自然语言分词/前缀清洗/分类匹配/菜谱结构化提取；拍照识菜未配置视觉模型时诚实降级为带原图的可编辑草稿并提示核对。
  - **严格 Schema 校验 (`validateAiDishDraftList` & `sanitizeImagePaths`)**：对模型与兜底输出执行长度上限、数组条数、标签去重、HTML 清洗、置信度区间与 R2 路径合法性校验。

### 3. 后端 API、安全校验与预存修复
- 更新 [index.ts](../../backend/src/index.ts) 与 [wrangler.jsonc](../../backend/wrangler.jsonc)：
  - `GET /api/ai/status`：返回云端模型是否已配置、当前引擎、当日配额与剩余次数。
  - `POST /api/kitchens/:id/ai/parse-text`：一句话自然语言批量生成草稿（单次最多 20 道）。
  - `POST /api/kitchens/:id/ai/recognize-photos`：单图拍照识菜、批量导图（最多 9 张）与菜谱文本/截图提取。
  - `GET /api/kitchens/:id/ai/drafts`：查询未确认的草稿批次，支持断点续审。
  - `PATCH /api/ai/drafts/:draftId`：单项编辑或丢弃草稿。
  - `POST /api/kitchens/:id/ai/batches/:batchId/confirm`：显式确认批量入库（自动匹配/新建分类、创建正式菜品；**默认不关联 `dish_ingredients`**，仅在 `linkIngredients: true` 显式勾选时匹配已有食材库，且防重复提交 `409 ai_batch_already_confirmed`）。
  - `DELETE /api/kitchens/:id/ai/batches/:batchId`：放弃整批草稿。
  - **安全防护**：全部端点强制校验 `owner` / `chef`（`guest` 返回 `403 not_kitchen_manager`）；图片路径强制限制为调用者自身上传的 R2 前缀 `${uid}/...`（防止跨用户读取 R2 图片）；支持突发限流（15 次 / 5 分钟）与每日配额（`AI_DAILY_QUOTA`，默认 50 次/天，超限返回 `429 ai_quota_exceeded`）。
  - **顺带修复既有隐患**：`/api/images/upload` 改为先读取 `arrayBuffer()` 并校验实际字节大小 <= 10MB 后写入 R2，修复无 `Content-Length` 流上传在 workerd/R2 中报 `FixedLengthStream` 500 错误的问题。

### 4. Flutter 客户端极速建菜工作流
- 数据模型与接口：[models.dart](../../lib/models/models.dart)、[kitchen_backend.dart](../../lib/services/kitchen_backend.dart)、[cloudflare_backend.dart](../../lib/services/cloudflare_backend.dart)、[local_demo_backend.dart](../../lib/services/local_demo_backend.dart)、[supabase_backend.dart](../../lib/services/supabase_backend.dart)、[error_messages.dart](../../lib/utils/error_messages.dart)。
- 新增 [ai_menu_wizard_screen.dart](../../lib/screens/ai_menu_wizard_screen.dart)：
  - 3 模式切换：**一句话建菜**（内置 3 个快捷示例一键填入）、**拍照/导图**（拍照或相册多选最多 9 张 + 可选提示）、**菜谱提取**（粘贴文字 + 可选最多 3 张截图）。
  - **未确认草稿续审卡片**：自动恢复厨房内尚未确认的历史草稿批次。
  - **草稿审核与确认页**：透明展示当前引擎/降级提示与安全说明；支持全选/单选、行内编辑菜名/分类（标注「自动新建」）/招牌标记/简介/标签/做法，以及**默认关闭的「同步关联到家里已有食材库」开关**。
- 入口集成：[manage_screen.dart](../../lib/screens/manage_screen.dart)（「菜品与食材」置顶入口）与 [dishes_manage_screen.dart](../../lib/screens/dishes_manage_screen.dart)（右上角「AI建菜」与空菜单主按钮）。

---

## 二、测试与验证结果

| 验证项 | 命令 | 结果 |
| --- | --- | --- |
| 本地 D1 迁移 (`0004_phase3_ai_menu_drafts.sql`) | `npm run db:migrate:local` | **通过（9 条 SQL 全部执行成功）** |
| 后端 TypeScript 类型检查 | `cd backend && npm run typecheck` | **0 errors** |
| 后端集成测试（Phase 1 + 2 + 3） | `cd backend && npm test` | **11/11 passed**（覆盖 RBAC、草稿隔离、默认不关联库存、显式关联、防重复确认、跨用户 R2 拦截、批量拍照、菜谱提取、每日配额 `429`） |
| Flutter 静态分析 | `flutter analyze --no-fatal-infos` | **0 errors, 0 warnings** |
| Flutter 单元与组件测试 | `flutter test` | **17/17 passed**（含 Demo 草稿隔离测试与 `AiMenuWizardScreen` 端到端生成→确认测试） |

### 如实说明未验证项
- 未执行远程生产 Cloudflare D1 迁移（`--remote`）或部署生产 Worker。
- 未配置真实 `AI_API_KEY` 实测第三方云端大模型（OpenAI / DeepSeek / 通义千问等）的线上调用延迟与真实视觉识菜准确度（当前自动化测试均在本地 Wrangler + 确定性降级引擎上验证；上线配置 `wrangler secret put AI_API_KEY` 后可自动切换云端模型）。
- 未在 iOS 真机上实测系统相机拍照与相册多选权限弹窗流程。
