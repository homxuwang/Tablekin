import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../models/notification_prefs.dart';
import '../services/analytics_service.dart';
import '../services/app_logger.dart';
import '../services/cloudflare_backend.dart';
import '../services/kitchen_backend.dart';
import '../services/local_demo_backend.dart';
import '../services/push_notification_service.dart';
import '../theme/app_theme.dart';
import '../widgets/coach_mark_overlay.dart';

enum AppRoleMode {
  diner,
  chef,
  both;

  String get storageKey => name;

  static AppRoleMode fromStorageKey(String? raw) {
    return switch (raw) {
      'diner' => AppRoleMode.diner,
      'chef' => AppRoleMode.chef,
      _ => AppRoleMode.both,
    };
  }

  /// Canonical tab indices visible in the bottom bar for this role.
  /// 0 = 逛厨房(Home), 1 = 下厨(Chef), 2 = 订单/接单(Orders), 3 = 我的(Profile).
  List<int> get visibleTabs => switch (this) {
        AppRoleMode.diner => const [0, 2, 3],
        AppRoleMode.chef => const [1, 2, 3],
        AppRoleMode.both => const [0, 1, 2, 3],
      };

  int get defaultTabIndex => switch (this) {
        AppRoleMode.diner => 0,
        AppRoleMode.chef => 1,
        AppRoleMode.both => 0,
      };
}

enum AppLanguageMode {
  system('system'),
  zh('zh'),
  en('en');

  final String storageKey;
  const AppLanguageMode(this.storageKey);

  static AppLanguageMode fromStorageKey(String? raw) {
    return switch (raw) {
      'zh' => AppLanguageMode.zh,
      'en' => AppLanguageMode.en,
      _ => AppLanguageMode.system,
    };
  }
}

class AppState extends ChangeNotifier {
  static const _kApiBaseUrl = 'tablejo_cf_api_base_url';
  static const _kUseCloud = 'tablejo_use_cloud';
  static const _kDinerName = 'tablejo_diner_name';
  static const _kLastKitchenId = 'tablejo_last_kitchen_id';
  static const _kShowUpdateBadges = 'tablejo_show_update_badges';
  static const _kSeenDishIds = 'tablejo_seen_dish_ids';
  static const _kThemeMode = 'tablejo_theme_mode';
  static const _kAppSkin = 'tablejo_app_skin';
  static const _kAnalyticsOptIn = 'tablejo_analytics_opt_in';
  static const _kCacheEnabled = 'tablejo_cache_enabled';
  static const _kNotificationPrefs = 'tablejo_notification_prefs_v1';
  static const _kRoleMode = 'tablejo_role_mode';
  static const _kRoleChosen = 'tablejo_role_chosen';
  static const _kGuideCompleted = 'tablejo_guide_completed';
  static const _kLanguageMode = 'tablejo_language_mode';

  final LocalDemoKitchenBackend _demoBackend = LocalDemoKitchenBackend();
  KitchenBackend _backend;

  String apiBaseUrl = AppConfig.apiBaseUrl;

  bool initialized = false;
  bool sessionUnavailable = false;
  int tabIndex = 0;
  int dataVersion = 0;

  // Cart keyed by kitchenId -> dishId -> CartEntry
  final Map<int, Map<int, CartEntry>> _carts = {};

  String dinerName = '';
  int? lastKitchenId;
  bool cacheEnabled = true;
  NotificationPreferences notificationPrefs = const NotificationPreferences();
  ThemeMode themeMode = ThemeMode.light;
  AppSkinId skinId = AppSkinId.brightMinimal;
  AppLanguageMode languageMode = AppLanguageMode.system;
  AppRoleMode roleMode = AppRoleMode.both;
  bool roleChosen = false;
  bool guideCompleted = false;
  bool coachMarkActive = false;
  CoachMarkTrack coachMarkTrack = CoachMarkTrack.diner;
  // Profile can reopen the checklist for this session only.
  bool onboardingDismissed = true;
  bool analyticsOptIn = false;
  final Set<int> _seenDishIds = {};

  // Live summary counts for badges
  int pendingOrdersCount = 0;
  int unreadNotificationsCount = 0;

  Timer? _debounce;

  AppState({String? initialApiBaseUrl})
      : apiBaseUrl = initialApiBaseUrl ?? AppConfig.apiBaseUrl,
        _backend = LocalDemoKitchenBackend() {
    _backend = _demoBackend;
  }

  KitchenBackend get backend => _backend;
  AppUser? get currentUser => _backend.currentUser;
  bool get isCloud => _backend.isCloud;
  bool get hasCloudEndpoint => apiBaseUrl.trim().isNotEmpty;
  bool get isGuestMode => hasCloudEndpoint && !isCloud;
  bool get isCloudSignedIn => isCloud && _backend.currentUser != null;
  bool get isSignedIn => _backend.currentUser != null;
  bool get showMenuUpdateBadges => notificationPrefs.effectiveMenuUpdates;

  int get cachedEntriesCount =>
      _backend is CloudflareKitchenBackend ? (_backend as CloudflareKitchenBackend).cachedEntriesCount : 0;

  int get cachedApproxBytes =>
      _backend is CloudflareKitchenBackend ? (_backend as CloudflareKitchenBackend).cachedApproxBytes : 0;

  int get totalOrdersBadge {
    if (!notificationPrefs.masterEnabled) return 0;
    final pending = notificationPrefs.effectiveOrderUpdates ? pendingOrdersCount : 0;
    return pending + unreadNotificationsCount;
  }

  Future<void> init() async {
    await AppLogger.instance.init();
    final prefs = await SharedPreferences.getInstance();
    dinerName = prefs.getString(_kDinerName) ?? '';
    lastKitchenId = prefs.getInt(_kLastKitchenId);
    cacheEnabled = prefs.getBool(_kCacheEnabled) ?? true;
    final legacyMenuBadges = prefs.getBool(_kShowUpdateBadges) ?? true;
    final rawNotif = prefs.getString(_kNotificationPrefs);
    if (rawNotif != null && rawNotif.isNotEmpty) {
      try {
        final parsed = jsonDecode(rawNotif);
        if (parsed is Map) {
          notificationPrefs = NotificationPreferences.fromJson(
            Map<String, dynamic>.from(parsed),
            legacyMenuUpdatesFallback: legacyMenuBadges,
          );
        }
      } catch (_) {
        notificationPrefs = NotificationPreferences(menuUpdates: legacyMenuBadges);
      }
    } else {
      notificationPrefs = NotificationPreferences(menuUpdates: legacyMenuBadges);
    }
    analyticsOptIn = prefs.getBool(_kAnalyticsOptIn) ?? false;
    final rawTheme = prefs.getString(_kThemeMode) ?? 'light';
    themeMode = rawTheme == 'dark'
        ? ThemeMode.dark
        : rawTheme == 'system'
            ? ThemeMode.system
            : ThemeMode.light;
    skinId = AppSkinId.fromStorageKey(prefs.getString(_kAppSkin) ?? AppConfig.defaultSkin);
    languageMode = AppLanguageMode.fromStorageKey(prefs.getString(_kLanguageMode));
    roleMode = AppRoleMode.fromStorageKey(prefs.getString(_kRoleMode));
    roleChosen = prefs.getBool(_kRoleChosen) ?? false;
    guideCompleted = prefs.getBool(_kGuideCompleted) ?? roleChosen;
    tabIndex = roleMode.defaultTabIndex;
    final seenRaw = prefs.getStringList(_kSeenDishIds) ?? const <String>[];
    _seenDishIds
      ..clear()
      ..addAll(seenRaw.map(int.tryParse).whereType<int>());

    final savedUrl = prefs.getString(_kApiBaseUrl) ?? '';
    if (apiBaseUrl.isEmpty && savedUrl.isNotEmpty) {
      apiBaseUrl = savedUrl;
    }

    final useCloud = prefs.getBool(_kUseCloud) ?? apiBaseUrl.isNotEmpty;

    if (useCloud && apiBaseUrl.isNotEmpty) {
      await _activateCloudflare(apiBaseUrl);
      if (!sessionUnavailable && _backend.currentUser == null) {
        _activateDemo();
      }
    } else {
      _activateDemo();
    }

    initialized = true;
    if (apiBaseUrl.isNotEmpty) {
      AppLogger.instance.configureRemoteUpload(
        baseUrl: apiBaseUrl,
        modeResolver: () => isCloudSignedIn ? 'cloud' : (isGuestMode ? 'guest' : 'demo'),
      );
      AnalyticsService.instance.configure(baseUrl: apiBaseUrl);
    }
    await AnalyticsService.instance.init(optIn: analyticsOptIn);
    if (analyticsOptIn) {
      unawaited(trackFunnelEvent(
        'app_open',
        properties: {
          'role': roleMode.storageKey,
          'skin': skinId.storageKey,
          'theme_mode': _themeModeKey,
          'is_guest': isGuestMode,
        },
      ));
    }
    AppLogger.instance.info(
      'app',
      '应用启动完成',
      detail: isCloudSignedIn
          ? '云端已登录 · 缓存${cacheEnabled ? '开' : '关'}'
          : (isGuestMode ? '游客体验模式' : '本地演示模式'),
    );
    notifyListeners();
    PushNotificationService.instance.bindBackend(
      _backend,
      syncEnabled: notificationPrefs.masterEnabled,
    );
    await refreshBadges();
    if (isCloudSignedIn && cacheEnabled) {
      unawaited(_refreshAfterColdStart());
    }
  }

  /// Next-launch auto-refresh: lets UI paint instantly from persisted disk cache,
  /// then quietly fetches fresh cloud data so the user always lands on up-to-date state.
  Future<void> _refreshAfterColdStart() async {
    final source = _backend;
    if (source is! CloudflareKitchenBackend || !isCloudSignedIn) return;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (source != _backend || !isCloudSignedIn) return;
    source.markCacheForBackgroundRefresh();
    try {
      await Future.wait<void>([
        source.fetchVisitKitchens().then((_) {}).catchError((_) {}),
        source.fetchMyKitchens().then((_) {}).catchError((_) {}),
      ]);
    } finally {
      source.finishBackgroundRefreshWindow();
    }
    if (source == _backend && isCloudSignedIn) {
      bumpDataVersion();
      await refreshBadges();
    }
  }

  void _activateDemo() {
    sessionUnavailable = false;
    _backend.unsubscribeLiveUpdates();
    _backend = _demoBackend;
    _backend.subscribeLiveUpdates(_scheduleLiveRefresh);
  }

  Future<void> _activateCloudflare(String url) async {
    _backend.unsubscribeLiveUpdates();
    _backend = CloudflareKitchenBackend(url, cacheEnabled: cacheEnabled);
    sessionUnavailable = false;
    try {
      await _backend.restoreSession();
    } catch (_) {
      sessionUnavailable = true;
      return;
    }
    if (_backend.currentUser != null) {
      _backend.subscribeLiveUpdates(_scheduleLiveRefresh);
    }
  }

  Future<void> retrySession() async {
    if (!sessionUnavailable) return;
    initialized = false;
    notifyListeners();
    await _activateCloudflare(apiBaseUrl);
    initialized = true;
    bumpDataVersion();
    await refreshBadges();
  }

  Future<void> switchToDemo() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kUseCloud, false);
    _activateDemo();
    bumpDataVersion();
    await refreshBadges();
  }

  Future<void> configureAndSwitchToCloudflare(String url) async {
    final cleanUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleanUrl.isEmpty ||
        (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://'))) {
      throw Exception('请填写有效的服务地址（http:// 或 https://）');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApiBaseUrl, cleanUrl);
    await prefs.setBool(_kUseCloud, true);
    apiBaseUrl = cleanUrl;
    await _activateCloudflare(cleanUrl);
    bumpDataVersion();
    await refreshBadges();
  }

  Future<void> switchToGuestPreview() async {
    _activateDemo();
    bumpDataVersion();
    await refreshBadges();
  }

  Future<void> _authenticateWithCloud(
    Future<void> Function(KitchenBackend target) action,
  ) async {
    if (!isCloud && hasCloudEndpoint) {
      final cloud = CloudflareKitchenBackend(apiBaseUrl, cacheEnabled: cacheEnabled);
      await action(cloud);
      _backend.unsubscribeLiveUpdates();
      _backend = cloud;
      sessionUnavailable = false;
      _carts.clear();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kUseCloud, true);
    } else {
      await action(_backend);
    }
    _backend.subscribeLiveUpdates(_scheduleLiveRefresh);
    bumpDataVersion();
    await refreshBadges();
  }

  Future<void> signIn(String email, String password) async {
    await _authenticateWithCloud((b) => b.signInWithPassword(email, password));
  }

  Future<void> sendSignupCode(String email) async {
    if (!isCloud && hasCloudEndpoint) {
      final cloud = CloudflareKitchenBackend(apiBaseUrl, cacheEnabled: cacheEnabled);
      await cloud.sendSignupVerificationCode(email);
      return;
    }
    await _backend.sendSignupVerificationCode(email);
  }

  Future<void> signUp(
    String email,
    String password, {
    String? displayName,
    String? verificationCode,
  }) async {
    await _authenticateWithCloud(
      (b) => b.signUpWithPassword(
        email,
        password,
        displayName: displayName,
        verificationCode: verificationCode,
      ),
    );
  }

  Future<void> signInWithApple({
    required String identityToken,
    String? displayName,
    String? email,
  }) async {
    await _authenticateWithCloud(
      (b) => b.signInWithApple(
        identityToken: identityToken,
        displayName: displayName,
        email: email,
      ),
    );
  }

  Future<void> signInWithGoogle({
    required String idToken,
    String? displayName,
    String? email,
  }) async {
    await _authenticateWithCloud(
      (b) => b.signInWithGoogle(
        idToken: idToken,
        displayName: displayName,
        email: email,
      ),
    );
  }

  Future<void> signOut() async {
    await PushNotificationService.instance.unregisterCurrentDevice(_backend);
    await _backend.signOut();
    sessionUnavailable = false;
    pendingOrdersCount = 0;
    unreadNotificationsCount = 0;
    _carts.clear();
    if (hasCloudEndpoint) {
      _activateDemo();
    }
    await AppLogger.instance.clear();
    bumpDataVersion();
    await refreshBadges();
  }

  Future<void> deleteAccount() async {
    await _backend.deleteAccount();
    pendingOrdersCount = 0;
    unreadNotificationsCount = 0;
    _carts.clear();
    lastKitchenId = null;
    _seenDishIds.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kLastKitchenId);
    await prefs.remove(_kSeenDishIds);
    await prefs.remove(_kAnalyticsOptIn);
    analyticsOptIn = false;
    await AnalyticsService.instance.reset();
    if (hasCloudEndpoint) {
      _activateDemo();
    }
    await AppLogger.instance.clear();
    bumpDataVersion();
    await refreshBadges();
  }

  int inboxVersion = 0;

  void openReceivedOrders() {
    inboxVersion++;
    tabIndex = 2;
    bumpDataVersion();
  }

  static String _tabKey(int index) => switch (index) {
        0 => 'home',
        1 => 'chef',
        2 => 'orders',
        3 => 'profile',
        _ => 'other',
      };

  String get _themeModeKey => switch (themeMode) {
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
        ThemeMode.light => 'light',
      };

  void setTab(int index) {
    if (tabIndex == index) return;
    tabIndex = index;
    notifyListeners();
    unawaited(trackFunnelEvent(
      'tab_viewed',
      properties: {
        'tab': _tabKey(index),
        'role': roleMode.storageKey,
      },
    ));
  }

  void bumpDataVersion() {
    dataVersion++;
    notifyListeners();
  }

  void _scheduleLiveRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      final prevPending = pendingOrdersCount;
      final prevUnread = unreadNotificationsCount;
      await refreshBadges();
      final changed = pendingOrdersCount != prevPending || unreadNotificationsCount != prevUnread;
      // In demo mode, local mutations fire live refresh directly; in cloud mode, only
      // bust cache & reload screens when remote badges actually changed (or cache is off).
      if (!isCloud || !cacheEnabled || changed) {
        if (changed && _backend is CloudflareKitchenBackend) {
          (_backend as CloudflareKitchenBackend).markCacheForBackgroundRefresh();
        }
        bumpDataVersion();
        if (changed && _backend is CloudflareKitchenBackend) {
          Future<void>.delayed(const Duration(milliseconds: 800), () {
            if (_backend is CloudflareKitchenBackend) {
              (_backend as CloudflareKitchenBackend).finishBackgroundRefreshWindow();
            }
          });
        }
      }
    });
  }

  /// Force-fetches latest cloud data (used by pull-to-refresh and "Sync now").
  Future<void> forceRefresh() async {
    AppLogger.instance.info('cache', '触发手动/下拉强制刷新');
    if (_backend is CloudflareKitchenBackend) {
      final cf = _backend as CloudflareKitchenBackend;
      cf.resetConnections();
      await cf.clearCache(removeDisk: false);
    }
    bumpDataVersion();
    await refreshBadges();
  }

  Future<void> setCacheEnabled(bool enabled) async {
    if (cacheEnabled == enabled) return;
    cacheEnabled = enabled;
    if (_backend is CloudflareKitchenBackend) {
      final cf = _backend as CloudflareKitchenBackend;
      cf.cacheEnabled = enabled;
      if (!enabled) {
        await cf.clearCache();
      }
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kCacheEnabled, enabled);
  }

  Future<void> clearLocalCache() async {
    if (_backend is CloudflareKitchenBackend) {
      await (_backend as CloudflareKitchenBackend).clearCache();
    }
    notifyListeners();
  }

  int _badgeVersion = 0;

  void setForeground(bool visible) {
    if (visible) {
      AnalyticsService.instance.onAppResumed();
    } else {
      unawaited(AnalyticsService.instance.onAppPaused(
        role: roleMode.storageKey,
        skin: skinId.storageKey,
      ));
    }
    if (!isCloud) return;
    _debounce?.cancel();
    _backend.unsubscribeLiveUpdates();
    if (visible && isSignedIn) {
      AppLogger.instance.info('app', 'App 切回前台，重置连接并同步');
      if (_backend is CloudflareKitchenBackend) {
        (_backend as CloudflareKitchenBackend).resetConnections();
      }
      _backend.subscribeLiveUpdates(_scheduleLiveRefresh);
      if (cacheEnabled) {
        // Keep current cached view smooth while quietly refreshing badges & stale server state.
        unawaited(_refreshAfterColdStart());
      } else {
        bumpDataVersion();
        refreshBadges();
      }
    }
  }

  Future<void> refreshBadges() async {
    final version = ++_badgeVersion;
    final source = _backend;
    final user = source.currentUser?.id;
    int pending = 0;
    int unread = 0;
    if (!notificationPrefs.masterEnabled) {
      if (pendingOrdersCount != 0 || unreadNotificationsCount != 0) {
        pendingOrdersCount = 0;
        unreadNotificationsCount = 0;
        notifyListeners();
      }
      return;
    }
    final allCategoriesEnabled = notificationPrefs.enabledCategoryCount == 5;
    try {
      if (user != null && source is CloudflareKitchenBackend) {
        final summary = await source.fetchBadgeSummary();
        pending = summary.pending;
        if (allCategoriesEnabled) {
          unread = summary.unread;
        } else if (summary.unread > 0) {
          final notices = await source.fetchUnreadNotifications();
          unread = notices.where(notificationPrefs.allowsNotification).length;
        }
      } else if (user != null) {
        final kitchens = await source.fetchMyKitchens();
        final ids = kitchens.where((k) => k.canManage).map((k) => k.id).toList();
        final badges = await source.fetchKitchenBadges(ids);
        pending = badges.values.fold<int>(0, (s, b) => s + b.pending);
        final notices = await source.fetchUnreadNotifications();
        unread = notices.where(notificationPrefs.allowsNotification).length;
      }
    } catch (_) {
      if (version == _badgeVersion && source == _backend && !isSignedIn) notifyListeners();
      return;
    }
    if (version != _badgeVersion || source != _backend || source.currentUser?.id != user) return;
    if (pendingOrdersCount == pending && unreadNotificationsCount == unread) return;
    pendingOrdersCount = pending;
    unreadNotificationsCount = unread;
    notifyListeners();
  }

  Future<void> setDinerName(String value) async {
    dinerName = value.trim();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDinerName, dinerName);
  }

  Future<void> setAnalyticsOptIn(bool value) async {
    analyticsOptIn = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAnalyticsOptIn, value);
    await AnalyticsService.instance.setOptIn(value);
    if (value) {
      unawaited(trackFunnelEvent(
        'app_open',
        properties: {
          'source': 'opt_in',
          'role': roleMode.storageKey,
          'skin': skinId.storageKey,
          'theme_mode': _themeModeKey,
          'is_guest': isGuestMode,
        },
      ));
    }
  }

  /// Best-effort privacy-safe anonymous usage-habit telemetry.
  /// Strictly opt-in (`analyticsOptIn == true`), uses resettable random anon ID,
  /// never uploads user identity, recipes, dish names, notes, or photos.
  Future<void> trackFunnelEvent(
    String eventName, {
    Map<String, dynamic> properties = const {},
  }) async {
    if (!analyticsOptIn) return;
    AnalyticsService.instance.track(eventName, properties: properties);
    if (!isCloud) {
      await _backend.trackAnalyticsEvent(eventName, properties: properties);
    }
  }

  Future<void> setLastKitchenId(int kitchenId) async {
    lastKitchenId = kitchenId;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kLastKitchenId, kitchenId);
  }

  /// Whether a dish should show the red "new/updated" dot badge for this user.
  bool isDishUnseen(Dish dish, {bool isOwnKitchen = false}) {
    if (!showMenuUpdateBadges || isOwnKitchen) return false;
    final ts = dish.updatedAt ?? dish.createdAt;
    if (ts == null) return false;
    final withinWindow = DateTime.now().difference(ts).inDays < 7;
    if (!withinWindow) return false;
    return !_seenDishIds.contains(dish.id);
  }

  Future<void> setShowMenuUpdateBadges(bool enabled) async {
    await setNotificationPrefs(notificationPrefs.copyWith(menuUpdates: enabled));
  }

  Future<void> setNotificationPrefs(NotificationPreferences next) async {
    notificationPrefs = next;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kNotificationPrefs, jsonEncode(next.toJson()));
    await prefs.setBool(_kShowUpdateBadges, next.menuUpdates);
    PushNotificationService.instance.bindBackend(
      _backend,
      syncEnabled: next.masterEnabled,
    );
    if (!next.masterEnabled) {
      unawaited(PushNotificationService.instance.unregisterCurrentDevice(_backend));
    }
    await refreshBadges();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (themeMode == mode) return;
    themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    final raw = mode == ThemeMode.dark
        ? 'dark'
        : mode == ThemeMode.system
            ? 'system'
            : 'light';
    await prefs.setString(_kThemeMode, raw);
    unawaited(trackFunnelEvent('theme_mode_changed', properties: {'theme_mode': raw}));
  }

  Future<void> setRoleMode(
    AppRoleMode mode, {
    bool jumpToDefaultTab = false,
    bool markGuideCompleted = false,
  }) async {
    final wasChosen = roleChosen;
    roleMode = mode;
    roleChosen = true;
    if (markGuideCompleted) {
      guideCompleted = true;
      coachMarkActive = false;
    } else if (!wasChosen && !guideCompleted) {
      coachMarkTrack = mode == AppRoleMode.chef
          ? CoachMarkTrack.chef
          : CoachMarkTrack.diner;
      coachMarkActive = true;
    }
    if (jumpToDefaultTab || !mode.visibleTabs.contains(tabIndex)) {
      tabIndex = mode.defaultTabIndex;
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kRoleMode, mode.storageKey);
    await prefs.setBool(_kRoleChosen, true);
    if (markGuideCompleted) {
      await prefs.setBool(_kGuideCompleted, true);
    }
    unawaited(trackFunnelEvent(
      'role_selected',
      properties: {
        'role': mode.storageKey,
        'source': wasChosen ? 'settings' : 'onboarding',
      },
    ));
  }

  void startCoachMark(CoachMarkTrack track) {
    final effectiveTrack = track == CoachMarkTrack.chef && !roleMode.visibleTabs.contains(1)
        ? CoachMarkTrack.diner
        : (track == CoachMarkTrack.diner && !roleMode.visibleTabs.contains(0)
            ? CoachMarkTrack.chef
            : track);
    coachMarkTrack = effectiveTrack;
    tabIndex = effectiveTrack == CoachMarkTrack.chef ? 1 : 0;
    coachMarkActive = true;
    notifyListeners();
    unawaited(trackFunnelEvent(
      'coach_mark_started',
      properties: {'track': effectiveTrack.name},
    ));
  }

  Future<void> finishCoachMark({bool skipped = false, int? step}) async {
    final track = coachMarkTrack;
    coachMarkActive = false;
    await completeGuide();
    notifyListeners();
    unawaited(trackFunnelEvent(
      skipped ? 'coach_mark_skipped' : 'coach_mark_completed',
      properties: {
        'track': track.name,
        'step': ?step,
      },
    ));
  }

  Future<void> completeGuide() async {
    if (guideCompleted) return;
    guideCompleted = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kGuideCompleted, true);
  }

  Future<void> setAppSkin(AppSkinId skin) async {
    if (skinId == skin) return;
    skinId = skin;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kAppSkin, skin.storageKey);
    unawaited(trackFunnelEvent('skin_changed', properties: {'skin': skin.storageKey}));
  }

  Future<void> setLanguageMode(AppLanguageMode mode) async {
    if (languageMode == mode) return;
    languageMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLanguageMode, mode.storageKey);
  }

  void setOnboardingDismissed(bool dismissed) {
    if (onboardingDismissed == dismissed) return;
    onboardingDismissed = dismissed;
    // Reload checklist progress when returning to the home tab.
    if (!dismissed) dataVersion++;
    notifyListeners();
  }

  Future<void> markDishesSeen(Iterable<int> dishIds) async {
    var changed = false;
    for (final id in dishIds) {
      if (_seenDishIds.add(id)) changed = true;
    }
    if (!changed) return;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _kSeenDishIds,
      _seenDishIds.map((e) => e.toString()).toList(),
    );
  }

  Future<void> resetSeenDishes() async {
    _seenDishIds.clear();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kSeenDishIds);
  }

  // ---------- Cart helpers ----------

  List<CartEntry> cartEntries(int kitchenId) {
    return (_carts[kitchenId]?.values.toList() ?? const <CartEntry>[]);
  }

  int dishCartCount(int kitchenId, int dishId) {
    return _carts[kitchenId]?[dishId]?.count ?? 0;
  }

  int cartTotalCount(int kitchenId) {
    final map = _carts[kitchenId];
    if (map == null) return 0;
    return map.values.fold<int>(0, (s, e) => s + e.count);
  }

  void addToCart(int kitchenId, Dish dish) {
    final map = _carts.putIfAbsent(kitchenId, () => <int, CartEntry>{});
    final existing = map[dish.id];
    map[dish.id] = CartEntry(dish: dish, count: (existing?.count ?? 0) + 1);
    notifyListeners();
  }

  void decreaseFromCart(int kitchenId, int dishId) {
    final map = _carts[kitchenId];
    if (map == null || !map.containsKey(dishId)) return;
    final current = map[dishId]!;
    if (current.count <= 1) {
      map.remove(dishId);
    } else {
      map[dishId] = CartEntry(dish: current.dish, count: current.count - 1);
    }
    notifyListeners();
  }

  void clearCart(int kitchenId) {
    _carts.remove(kitchenId);
    notifyListeners();
  }

  @override
  void dispose() {
    _badgeVersion++;
    _debounce?.cancel();
    _backend.unsubscribeLiveUpdates();
    super.dispose();
  }
}

/// Lightweight InheritedNotifier so we don't need extra state management packages.
class AppStateScope extends InheritedNotifier<AppState> {
  const AppStateScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'AppStateScope not found in widget tree');
    return scope!.notifier!;
  }

  static AppState? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppStateScope>()?.notifier;
  }

  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'AppStateScope not found in widget tree');
    return scope!.notifier!;
  }
}
