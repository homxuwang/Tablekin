# Tablekin 2.0 · Phase 2 交付报告：私人餐厅与整体 UI/UX 升级

- **完成日期**：2026-12-06
- **分支**：`ios`（基于 Phase 1 提交 `50d45cd`）

---

## 1. 本阶段完成的核心改动

### 1.1 现代复古小馆 Design System 与深色模式适配（`lib/theme/app_theme.dart`, `lib/main.dart`, `lib/widgets/common_widgets.dart`）
- 替换原纯黑白主题，建立统一的 **现代复古餐厅菜单** 视觉体系：
  - 奶油纸张背景（`#F6F1E7`）、象牙纸卡片（`#FFFDF8`）、深烘焙暖棕主色（`#3B2A1E`）、温润陶土点缀（`#B85C32`）、复古橄榄绿（`#4E6444`）、柔和琥珀金（`#A66F24`）；
  - 同步提供 `AppTheme.dark` 暖棕深色模式（`#181411` / `#231D18`），并支持在「我的」页实时切换 **浅色纸感 / 深色暖棕 / 跟随系统**；
  - 新增 3 套数据驱动的小馆风格氛围预设（`KitchenThemePreset`）：**复古小馆**（`retro_bistro`）、**暖木食堂**（`warm_wood`）、**橄榄花园**（`olive_garden`）；
  - 新增通用状态徽章组件：`OpenStatusBadge`（今日营业 / 接受预约 / 暂时打烊）与 `SignatureBadge`（主厨招牌）。

### 1.2 私人厨房与招牌菜数据模型升级（D1 迁移 + 后端 API + H5 同步）
- 新增增量迁移 [0003_phase2_private_bistro.sql](file:///Users/homxuw/code/Tablekin/backend/migrations/0003_phase2_private_bistro.sql)（仅本地验证通过，未动远程生产库）：
  - `kitchens` 新增可空/安全默认值字段：`avatar_path`、`theme_id`（默认 `retro_bistro`）、`story`、`chef_bio`、`open_status`（默认 `open`）、`booking_hours`、`menu_style`（默认 `list`）；
  - `dishes` 新增 `is_signature`（默认 `0`）标记主厨招牌菜；
  - 所有字段均不强制用户填写，确保历史旧厨房与旧菜品零破坏显示。
- 后端 [index.ts](file:///Users/homxuw/code/Tablekin/backend/src/index.ts) & [h5.ts](file:///Users/homxuw/code/Tablekin/backend/src/h5.ts)：
  - 新增 `PATCH /api/kitchens/:id/status`（仅 `owner` 与 `chef` 可切换营业状态）；
  - 当小馆处于 `closed`（暂时打烊）时，服务端拒绝普通食客与 H5 访客下单（返回 `400 kitchen_closed`），同时允许继续浏览菜单；
  - H5 免下载点餐页同步展示营业状态、主厨介绍、小馆故事、可预约时段与主厨招牌标记。

### 1.3 顾客视角小馆主页、编辑表单与 4 Tab 真实导航升级
- **小馆主页**（[menu_screen.dart](file:///Users/homxuw/code/Tablekin/lib/screens/menu_screen.dart)）：
  - 个性化门头封面与主题渐变，集中展示营业状态、主厨介绍、店铺故事与可预约时段；
  - 新增顶部「主厨招牌推荐」横向精选区（一键查看详情或直接加购）；
  - 支持在「精致菜单列表」与「大图画册卡片」之间即时切换，保留快速加减份数与浮动购物车；
  - 顶栏新增一键打开「生成分享卡片」入口；打烊时展示温和提示条。
- **新建/编辑厨房与菜品**（[kitchen_form_screen.dart](file:///Users/homxuw/code/Tablekin/lib/screens/kitchen_form_screen.dart)、[dish_form_screen.dart](file:///Users/homxuw/code/Tablekin/lib/screens/dish_form_screen.dart)）：
  - 补全营业状态、主厨介绍、店铺故事、可预约时段、小馆风格氛围选择、默认菜单样式（全部选填）；菜品页新增「设为主厨招牌菜」开关。
- **App 导航与首页**（[root_shell.dart](file:///Users/homxuw/code/Tablekin/lib/screens/root_shell.dart)、[home_screen.dart](file:///Users/homxuw/code/Tablekin/lib/screens/home_screen.dart)、[chef_screen.dart](file:///Users/homxuw/code/Tablekin/lib/screens/chef_screen.dart)、[settings_screen.dart](file:///Users/homxuw/code/Tablekin/lib/screens/settings_screen.dart)）：
  - 底部导航升级为 4 个真实可用一级模块：**点菜** / **下厨** / **点单** / **我的**（不引入未开发的饭局空壳页面）；
  - 下厨页支持 1 键切换营业状态与直接打开菜单分享卡片；首页卡片展示营业状态、主厨介绍、小馆故事与招牌菜预览。

### 1.4 菜单分享图片卡片与可跳过新手引导
- **菜单分享卡片**（[share_card_sheet.dart](file:///Users/homxuw/code/Tablekin/lib/widgets/share_card_sheet.dart)）：
  - 支持 **厨房介绍卡** / **今日菜单卡** / **招牌单品卡** / **厨房邀请卡** 4 种真实数据渲染模板；
  - 分享前支持实时预览及隐私开关（控制是否展示主厨故事、是否展示邀请码与免下载链接），基于 `RepaintBoundary` 导出 3x 高清 PNG 并通过系统分享面板保存或转发。
- **首次使用引导**（[onboarding_card.dart](file:///Users/homxuw/code/Tablekin/lib/widgets/onboarding_card.dart)）：
  - 4 步开店清单（建小馆 → 加首道菜 → 邀好友 → 首次点餐），自动感应真实完成状态，支持一键跳过并在「我的」中重新开启。

---

## 2. 数据库迁移与回滚说明
- 本地已通过 `wrangler d1 migrations apply DB --local` 验证 `0003_phase2_private_bistro.sql`（9 条语句全部 ✅）。
- **未执行**远程生产 D1 迁移。上线时先备份远程库后运行 `npx wrangler d1 migrations apply DB --remote`。
- **回滚策略**：新增字段均带默认值且与旧版 Worker 兼容，如需回滚仅需回退 Worker 代码至 `50d45cd`，无需破坏性删列。

---

## 3. 自动化测试与静态检查结果

| 检查项 | 命令 | 结果 |
| --- | --- | --- |
| 后端 TypeScript 检查 | `cd backend && npm run typecheck` | **0 错误通过** |
| 后端 Phase 1 + Phase 2 集成测试（真实本地 Worker + D1） | `cd backend && npm test` | **10/10 通过（0 失败）** |
| Flutter 静态分析 | `flutter analyze` | **0 个 Error** |
| Flutter 单元与组件测试 | `flutter test` | **15/15 通过**（含 4 Tab 导航、深色模式切换、`MenuScreen` 无溢出验证及 Phase 2 模型测试） |

### 明确标注未验证项
- 未在真机 iOS 设备上实测多机型动态字体（Dynamic Type）与系统相册保存 PNG 分享面板；
- 未在真机上截取修改前后真机对比截图（仅通过 Flutter Widget Test 完成无布局溢出验证）。

---

## 4. 人工验收步骤
1. 启动 App（本地体验模式或连接本地 `wrangler dev`），检查 4 个底部 Tab（点菜 / 下厨 / 点单 / 我的）及整体奶油暖棕复古视觉；
2. 进入「我的 → 主题模式」切换「深色暖棕 / 浅色纸感」，检查卡片与文字对比度；
3. 在「下厨」页点击左上角营业状态徽章，在「今日营业 / 接受预约 / 暂时打烊」间切换，并点击「分享卡」预览 4 种模板、切换隐私开关后生成图片；
4. 进入小馆主页，验证顶部「主厨招牌推荐」区、点击分类右侧图标在「精致列表 / 大图画册卡片」间切换、完成一次点餐流程无多余负担；
5. 在首页查看「开店指南」4 步进度并验证「跳过引导」及在「我的」中恢复显示。
