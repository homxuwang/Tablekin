# 一桌人 · Tablekin

Tablekin 让亲友通过私密厨房点菜。主厨在 iOS App 中建厨房、录入菜品并分享邀请，食客可在 App 或手机浏览器中点菜。共同主厨邀请需要通过 App 确认。

## 后端检查与一键发布

在 Mac 上双击 [deploy.command](deploy.command)，输入 `deploy` 发布，直接回车只做检查。首次使用请安装 Node.js 24，确认已登录 Cloudflare，参照[后端设置](backend/README.md)核对 Worker 和 D1 绑定。

也可以在项目根目录运行以下命令，二选一。

```sh
./deploy.command --check    # 本地检查，不写入生产环境
./deploy.command --deploy   # 检查、远程迁移、发布 Worker 并验证线上版本
```

`ios` 分支的后端、发布脚本或工作流变更会触发 [GitHub Actions 检查](.github/workflows/tablekin-backend.yml)。生产发布只在本地发起。脚本不上传 iOS 安装包，也不发布微信小程序。

## 运行 iOS App

使用包含 Dart 3.14 或兼容版本的 Flutter SDK、Xcode 和已启动的 iOS 模拟器。在项目根目录执行以下命令，将 DEVICE_ID 设为 flutter devices 列出的模拟器 ID。

```sh
flutter pub get
flutter devices
export DEVICE_ID="替换为模拟器 ID"
flutter run -d "$DEVICE_ID"
```

Debug 构建首次启动默认使用本地演示数据。Release 构建默认使用 [AppConfig](lib/config/app_config.dart) 中的生产 Worker。已保存的连接设置也会影响实际启动模式。

## 本地多人联调

主后端使用 Cloudflare Workers、D1 和 R2。按 [后端说明](backend/README.md) 初始化本地数据库并启动 Worker，在另一个终端运行以下命令。

```sh
flutter run -d "$DEVICE_ID" --dart-define=API_BASE_URL=http://127.0.0.1:8787
```

真机需使用设备可以访问的服务地址。历史 Supabase 适配器和 SQL 仍保留在仓库中，当前启动流程只选择演示或 Cloudflare 后端。

## 点单和库存

- 新厨房默认使用轻量模式，录入名称后即可建厨房。可在管理页切换库存模式。
- 智能模式按食材状态生成采购需求。精确模式计算可用余量时扣除预留量。
- 仅接受预约的厨房要求食客指定就餐时间。精确模式下，未来订单在接单时预留库存，差额加入采购清单。出餐核销预留量，取消释放预留量。
- App 前台使用轮询。存在活跃订单时每 20 秒刷新，空闲时每 60 秒刷新，返回前台时主动刷新。

## 验证

```sh
dart analyze lib test integration_test
flutter test
(cd backend && npm run typecheck && npm test)
flutter test integration_test/app_test.dart -d "$DEVICE_ID"
flutter test integration_test/tablekin_v2_e2e_test.dart -d "$DEVICE_ID"
```

最后一项依赖本地 8787 端口的 Worker。该测试会在本地创建账号、厨房、图片和订单，请使用隔离的测试数据。数据库升级、邀请域名和上线顺序见 [后端说明](backend/README.md)。
