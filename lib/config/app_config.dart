/// Central compile-time feature flags & production backend config.
///
/// Pass values via `--dart-define`:
/// - `ENABLE_PUBLIC_KITCHENS=false` (v1 default: friends-only invite sharing)
/// - `API_BASE_URL=https://tablekin-api.<your-subdomain>.workers.dev`
/// - `GOOGLE_IOS_CLIENT_ID=...`
/// - `GOOGLE_SERVER_CLIENT_ID=...`
class AppConfig {
  /// 初版关闭公开厨房广场，仅做朋友间凭邀请码共享；后期置为 true 即可无缝放开。
  static const bool enablePublicKitchens = bool.fromEnvironment(
    'ENABLE_PUBLIC_KITCHENS',
    defaultValue: false,
  );

  /// Cloudflare Workers API 根地址（不带末尾斜杠）。留空时默认进入本地体验模式。
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  static const String googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue: '',
  );

  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '',
  );

  static const String privacyPolicyUrl = String.fromEnvironment(
    'PRIVACY_POLICY_URL',
    defaultValue: 'https://tablekin.app/privacy',
  );

  static const String supportUrl = String.fromEnvironment(
    'SUPPORT_URL',
    defaultValue: 'https://tablekin.app/support',
  );

  /// Default UI skin when no user preference has been saved yet (`bright_minimal` | `hand_drawn_sticker`).
  static const String defaultSkin = String.fromEnvironment(
    'DEFAULT_SKIN',
    defaultValue: 'bright_minimal',
  );
}
