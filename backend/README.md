# Tablekin Backend (Cloudflare Workers + D1 + R2)

## 本地启动与联调

```bash
cd backend
npm install
cp .dev.vars.example .dev.vars
npm run db:migrate:local
npm run dev
```

默认监听 `http://127.0.0.1:8787`。

## 首次部署到 Cloudflare

```bash
cd backend
npx wrangler login

# 1. 创建 D1 数据库，并将返回的 database_id 填入 wrangler.jsonc
npx wrangler d1 create tablekin-db

# 2. 创建 R2 存储桶
npx wrangler r2 bucket create tablekin-images

# 3. 执行远程建表迁移
npm run db:migrate:remote

# 4. 设置 JWT 签名密钥（建议使用 32 位以上随机字符串）
npx wrangler secret put JWT_SECRET

# 5. 部署 Worker
npm run deploy
```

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
