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
