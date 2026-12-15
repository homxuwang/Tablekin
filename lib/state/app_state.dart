import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../services/cloudflare_backend.dart';
import '../services/kitchen_backend.dart';
import '../services/local_demo_backend.dart';
import '../theme/app_theme.dart';

class AppState extends ChangeNotifier {
  static const _kApiBaseUrl = 'tablejo_cf_api_base_url';
  static const _kUseCloud = 'tablejo_use_cloud';
  static const _kDinerName = 'tablejo_diner_name';
  static const _kLastKitchenId = 'tablejo_last_kitchen_id';
  static const _kShowUpdateBadges = 'tablejo_show_update_badges';
  static const _kSeenDishIds = 'tablejo_seen_dish_ids';
  static const _kThemeMode = 'tablejo_theme_mode';
  static const _kAppSkin = 'tablejo_app_skin';
  static const _kOnboardingDismissed = 'tablejo_onboarding_dismissed';
  static const _kAnalyticsOptIn = 'tablejo_analytics_opt_in';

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
  bool showMenuUpdateBadges = true;
  ThemeMode themeMode = ThemeMode.light;
  AppSkinId skinId = AppSkinId.brightMinimal;
  bool onboardingDismissed = false;
  bool analyticsOptIn = true;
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

  int get totalOrdersBadge => pendingOrdersCount + unreadNotificationsCount;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    dinerName = prefs.getString(_kDinerName) ?? '';
    lastKitchenId = prefs.getInt(_kLastKitchenId);
    showMenuUpdateBadges = prefs.getBool(_kShowUpdateBadges) ?? true;
    onboardingDismissed = prefs.getBool(_kOnboardingDismissed) ?? false;
    analyticsOptIn = prefs.getBool(_kAnalyticsOptIn) ?? true;
    final rawTheme = prefs.getString(_kThemeMode) ?? 'light';
    themeMode = rawTheme == 'dark'
        ? ThemeMode.dark
        : rawTheme == 'system'
            ? ThemeMode.system
            : ThemeMode.light;
    skinId = AppSkinId.fromStorageKey(prefs.getString(_kAppSkin) ?? AppConfig.defaultSkin);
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
    notifyListeners();
    await refreshBadges();
  }

  void _activateDemo() {
    sessionUnavailable = false;
    _backend.unsubscribeLiveUpdates();
    _backend = _demoBackend;
    _backend.subscribeLiveUpdates(_scheduleLiveRefresh);
  }

  Future<void> _activateCloudflare(String url) async {
    _backend.unsubscribeLiveUpdates();
    _backend = CloudflareKitchenBackend(url);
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
      final cloud = CloudflareKitchenBackend(apiBaseUrl);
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

  Future<void> signUp(String email, String password, {String? displayName}) async {
    await _authenticateWithCloud(
      (b) => b.signUpWithPassword(email, password, displayName: displayName),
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
    await _backend.signOut();
    sessionUnavailable = false;
    pendingOrdersCount = 0;
    unreadNotificationsCount = 0;
    _carts.clear();
    if (hasCloudEndpoint) {
      _activateDemo();
    }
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
    if (hasCloudEndpoint) {
      _activateDemo();
    }
    bumpDataVersion();
    await refreshBadges();
  }

  int inboxVersion = 0;

  void openReceivedOrders() {
    inboxVersion++;
    tabIndex = 2;
    bumpDataVersion();
  }

  void setTab(int index) {
    if (tabIndex == index) return;
    tabIndex = index;
    notifyListeners();
  }

  void bumpDataVersion() {
    dataVersion++;
    notifyListeners();
  }

  void _scheduleLiveRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      bumpDataVersion();
      refreshBadges();
    });
  }

  int _badgeVersion = 0;

  void setForeground(bool visible) {
    if (!isCloud) return;
    _debounce?.cancel();
    _backend.unsubscribeLiveUpdates();
    if (visible && isSignedIn) {
      _backend.subscribeLiveUpdates(_scheduleLiveRefresh);
      bumpDataVersion();
      refreshBadges();
    }
  }

  Future<void> refreshBadges() async {
    final version = ++_badgeVersion;
    final source = _backend;
    final user = source.currentUser?.id;
    int pending = 0;
    int unread = 0;
    try {
      if (user != null && source is CloudflareKitchenBackend) {
        final summary = await source.fetchBadgeSummary();
        pending = summary.pending;
        unread = summary.unread;
      } else if (user != null) {
        final kitchens = await source.fetchMyKitchens();
        final ids = kitchens.where((k) => k.canManage).map((k) => k.id).toList();
        final badges = await source.fetchKitchenBadges(ids);
        pending = badges.values.fold<int>(0, (s, b) => s + b.pending);
        unread = (await source.fetchUnreadNotifications()).length;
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
  }

  /// Best-effort privacy-safe funnel telemetry (strictly allowlisted, never uploads recipes or photos).
  Future<void> trackFunnelEvent(
    String eventName, {
    Map<String, dynamic> properties = const {},
  }) async {
    if (!analyticsOptIn || !isSignedIn) return;
    await _backend.trackAnalyticsEvent(eventName, properties: properties);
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
    if (showMenuUpdateBadges == enabled) return;
    showMenuUpdateBadges = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kShowUpdateBadges, enabled);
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
  }

  Future<void> setAppSkin(AppSkinId skin) async {
    if (skinId == skin) return;
    skinId = skin;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kAppSkin, skin.storageKey);
  }

  Future<void> setOnboardingDismissed(bool dismissed) async {
    if (onboardingDismissed == dismissed) return;
    onboardingDismissed = dismissed;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kOnboardingDismissed, dismissed);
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

  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'AppStateScope not found in widget tree');
    return scope!.notifier!;
  }
}
