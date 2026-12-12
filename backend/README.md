# Tablekin Backend (Cloudflare Workers + D1 + R2)

## 本地启动与联调

```bash
cd backend
npm ci
cp .dev.vars.example .dev.vars
npm run db:migrate:local
npm run dev
```

默认监听 `http://127.0.0.1:8787`。

## 本地发布 Cloudflare 后端

使用 Node.js 24 和 npm。在项目根目录执行 `./deploy.command --check` 可按锁文件安装依赖，运行 TypeScript 检查、隔离的本地 D1 业务测试、发布脚本测试和 Wrangler 打包预演。GitHub Actions 在 `ios` 分支使用同一条命令，只读仓库内容，无需生产密钥。

### 首次准备

1. 在 `backend` 目录执行 `npm ci`、`npx wrangler login` 和 `npx wrangler whoami`，确认选中的 Cloudflare 账号。请使用有权管理目标 Worker 和 D1 的账号。
2. 核对 [wrangler.jsonc](wrangler.jsonc) 的 Worker `tablekin-api`、D1 `tablekin-db` 和 R2 `tablekin-images`。已有资源直接复用。全新环境先创建 D1、R2 和 Worker，填写对应的数据库 ID 和绑定，配置 Worker 的域名。
3. 已有 Worker 保留原 `JWT_SECRET`。仅在首次初始化时执行 `npx wrangler secret put JWT_SECRET`，按提示输入随机密钥。不要把密钥写入仓库。替换签名密钥会使现有会话失效。

### 日常发布

在仓库根目录执行 `./deploy.command --deploy`。也可以在已执行过 `npm ci` 的 `backend` 目录执行 `npm run deploy`。发布使用本地文件，请核对工作区内容。

1. 全部本地检查通过后，检查 Worker 是否已有 JWT 密钥，记录 D1 Time Travel 恢复书签。保留终端输出以供故障恢复。
2. 应用尚未执行的迁移，并验证订单去重列与事务校验表。如果失败，停止发布。已成功的迁移可能保留，排查后可重新运行。
3. 发布 Worker，保留未在配置文件中声明的远程变量。配置文件中明确声明的变量以本地为准。
4. 核对 `/health` 的发布标识、`/config` 的响应格式和未登录访问 `/api/badges` 返回的 401。默认检查 `https://tablekin-api.tablekin-backend.workers.dev`，配置自定义域名时将环境变量 `TABLEKIN_API_URL` 设为对应 HTTPS 根地址。该变量仅指定验证地址。

如果线上检查失败，Worker 可能已经切换到新版本。请先检查版本和请求日志。脚本不会自动还原 D1，避免覆盖发布后新增的订单。

## 开关说明

- `ENABLE_PUBLIC_KITCHENS`：初版为 `"false"`（仅朋友间通过邀请码共享厨房）；后期需要开放公开厨房广场时改为 `"true"` 并重新部署即可，无需迁移数据库。
- `APPLE_BUNDLE_ID`：用于校验 Sign in with Apple 的 `aud`（默认 `com.tablekin.tablekin`）。
- `GOOGLE_CLIENT_IDS`：Google Sign-In 的 iOS / Web Client ID（多个用逗号分隔）。

## 从旧版升级

1. 在测试库中先执行全部迁移。已运行至 0009 的环境需要顺序补齐 [0010](migrations/0010_order_requests.sql) 和 [0011](migrations/0011_transaction_guards.sql)。前者提供订单请求去重索引，后者用于在订单状态或库存快照冲突时中止整个 D1 批次。
2. 核对目标 D1 绑定和备份后，先应用数据库迁移，再发布 Worker，最后更新客户端。新客户端的角标依赖 `GET /api/badges`。发布前要确认旧数据中没有卡在 accepting 或 confirming 状态的记录，迁移不会自动修复历史异常订单。
3. 在测试环境验证相同请求编号重试、并发预约、取消与出餐冲突、库存流水异常回滚，以及网页食客和主厨权限。

## iOS 邀请链接

默认域名为 `tablekin-api.tablekin-backend.workers.dev`。在 Worker 中配置 `APPLE_TEAM_ID` 和 `APPLE_BUNDLE_ID`，确认 `/.well-known/apple-app-site-association` 返回 200 且 appIDs 与实际签名一致。未配置时该接口会返回 404。

在 Apple 开发者账号中为对应 App ID 启用 Associated Domains 并更新签名描述文件。使用自定义域名时同步修改 `PUBLIC_WEB_ORIGIN`、Runner.entitlements 和 AppConfig 中的邀请域名。分别验证冷启动、已登录、未登录、未安装和已撤销邀请。网页保留直接点餐入口。

## 代码入口

- [index.ts](src/index.ts) 注册鉴权中间件、H5、厨房和饭局等路由。
- [orders.ts](src/orders.ts) 提供订单路由和 App 与 H5 共用的下单服务。
- [orderTransactions.ts](src/orderTransactions.ts) 在同一事务中校验订单、饭局、预留记录和库存。
- [runtime.ts](src/runtime.ts) 定义环境类型、营业状态和日期工具。
