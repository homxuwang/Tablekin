import 'package:flutter/foundation.dart' show kReleaseMode;

/// Central compile-time feature flags & production backend config.
///
/// Pass values via `--dart-define`:
/// - `ENABLE_PUBLIC_KITCHENS=false` (v1 default: friends-only invite sharing)
/// - `ENABLE_AI_MENU=false` (v1 default: hidden until AI API key & quota are enabled)
/// - `ENABLE_PLUS_SUBSCRIPTION=false` (v1 default: hidden until StoreKit 2 IAP is live)
/// - `API_BASE_URL=https://tablejo.com`
/// - `GOOGLE_IOS_CLIENT_ID=...`
/// - `GOOGLE_SERVER_CLIENT_ID=...`
class AppConfig {
  /// 已部署的 Cloudflare Workers 生产后端地址（Release 包未显式传入 API_BASE_URL 时自动使用）。
  static const String productionApiBaseUrl = 'https://tablejo.com';

  /// 当前客户端版本号（用于匿名崩溃诊断与体验改进统计）。
  static const String appVersion = '1.0.0';

  /// 初版关闭公开厨房广场，仅做朋友间凭邀请码共享；后期置为 true 即可无缝放开。
  static const bool enablePublicKitchens = bool.fromEnvironment(
    'ENABLE_PUBLIC_KITCHENS',
    defaultValue: false,
  );

  /// 首版默认关闭 AI 建菜入口，待配置真实 AI_API_KEY 后再通过 `--dart-define=ENABLE_AI_MENU=true` 开启。
  static const bool enableAiMenu = bool.fromEnvironment(
    'ENABLE_AI_MENU',
    defaultValue: false,
  );

  /// 首版默认隐藏 Plus 付费订阅入口（保留 3 套永久免费小馆主题），待接入 StoreKit 2 内购后再开启。
  static const bool enablePlusSubscription = bool.fromEnvironment(
    'ENABLE_PLUS_SUBSCRIPTION',
    defaultValue: false,
  );

  static const String _envApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  /// Cloudflare Workers API 根地址（不带末尾斜杠）。
  /// Debug/Test 默认留空进入本地体验模式；Release 打包自动指向生产 Worker，防止误提交演示模式过审。
  static String get apiBaseUrl =>
      _envApiBaseUrl.isNotEmpty ? _envApiBaseUrl : (kReleaseMode ? productionApiBaseUrl : '');

  static const String googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue:
        '916827008446-22dhtj3njvddgmnvr0qevf8p92pvgngt.apps.googleusercontent.com',
  );

  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue:
        '916827008446-1qs1ae9hbc2mm6q57iffapqk7hm0cfjc.apps.googleusercontent.com',
  );

  static const String privacyPolicyUrl = String.fromEnvironment(
    'PRIVACY_POLICY_URL',
    defaultValue: '$productionApiBaseUrl/privacy',
  );

  static const String supportUrl = String.fromEnvironment(
    'SUPPORT_URL',
    defaultValue: '$productionApiBaseUrl/support',
  );

  /// Default UI skin when no user preference has been saved yet (`bright_minimal` | `hand_drawn_sticker`).
  static const String defaultSkin = String.fromEnvironment(
    'DEFAULT_SKIN',
    defaultValue: 'bright_minimal',
  );
}
