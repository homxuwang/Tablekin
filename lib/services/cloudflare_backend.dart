import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import 'api_cache.dart';
import 'app_logger.dart';
import 'kitchen_backend.dart';

/// Cloudflare Workers + D1 + R2 backend implementation for Tablejo.
class CloudflareKitchenBackend implements KitchenBackend {
  static const _kTokenKey = 'tablejo_cf_jwt_token_v1';

  final String baseUrl;
  final bool _ownsClient;
  final ApiResponseCache _cache;
  http.Client _http;
  bool _bypassDiskSeed = false;

  String? _token;
  AppUser? _user;
  Timer? _pollTimer;
  bool _activeOrders = true;

  bool get cacheEnabled => _cache.enabled;
  set cacheEnabled(bool value) {
    _cache.enabled = value;
  }

  int get cachedEntriesCount => _cache.entryCount;
  int get cachedApproxBytes => _cache.approxBytes;

  Future<void> clearCache({bool removeDisk = true}) =>
      _cache.clearAll(removeDisk: removeDisk);

  void markCacheForBackgroundRefresh() {
    _cache.markAllForBackgroundRefresh();
    _bypassDiskSeed = true;
  }

  void finishBackgroundRefreshWindow() {
    _bypassDiskSeed = false;
  }

  Future<({int pending, int unread})> fetchBadgeSummary() async {
    final data = await _request('GET', '/api/badges', forceNetwork: true);
    final active = data['active'] == 1;
    if (_activeOrders != active) {
      _activeOrders = active;
      final callback = _onChanged;
      if (callback != null) subscribeLiveUpdates(callback);
    }
    return (pending: data['pending'] as int, unread: data['unread'] as int);
  }

  void Function()? _onChanged;

  CloudflareKitchenBackend(
    String rawBaseUrl, {
    http.Client? client,
    bool cacheEnabled = true,
  })  : baseUrl = rawBaseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _ownsClient = client == null,
        _cache = ApiResponseCache(enabled: cacheEnabled),
        _http = client ?? http.Client();

  /// Drops stale keep-alive sockets after iOS background suspension or network switches.
  void resetConnections() {
    if (!_ownsClient) return;
    try {
      _http.close();
    } catch (_) {}
    _http = http.Client();
  }

  @override
  String get backendName => 'Cloudflare 云端同步';

  @override
  bool get isCloud => true;

  @override
  AppUser? get currentUser => _user;

  Uri _uri(String path, [Map<String, String>? query]) {
    final full = '$baseUrl$path';
    final uri = Uri.parse(full);
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: query);
  }

  Map<String, String> _headers({bool jsonBody = true}) {
    final h = <String, String>{};
    if (jsonBody) h['Content-Type'] = 'application/json';
    if (_token != null && _token!.isNotEmpty) {
      h['Authorization'] = 'Bearer $_token';
    }
    return h;
  }

  Future<http.Response> _sendOnce(
    String method,
    Uri uri,
    Map<String, String> headers,
    String? encoded,
    Duration timeout,
  ) {
    switch (method) {
      case 'GET':
        return _http.get(uri, headers: headers).timeout(timeout);
      case 'POST':
        return _http.post(uri, headers: headers, body: encoded).timeout(timeout);
      case 'PATCH':
        return _http.patch(uri, headers: headers, body: encoded).timeout(timeout);
      case 'PUT':
        return _http.put(uri, headers: headers, body: encoded).timeout(timeout);
      case 'DELETE':
        return _http.delete(uri, headers: headers, body: encoded).timeout(timeout);
      default:
        throw Exception('unsupported_method');
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool forceNetwork = false,
  }) async {
    final canCache = method == 'GET' && ApiResponseCache.isCacheablePath(path);
    final cacheKey = canCache ? ApiResponseCache.buildKey(path, query) : '';
    if (canCache && !forceNetwork) {
      final cached = _cache.get(cacheKey, bypassDiskSeed: _bypassDiskSeed);
      if (cached != null) return cached;
    }

    final uri = _uri(path, query);
    late http.Response res;
    final headers = _headers(jsonBody: body != null);
    final encoded = body != null ? jsonEncode(body) : null;
    final timeout = method == 'GET' ? const Duration(seconds: 10) : const Duration(seconds: 15);

    try {
      res = await _sendOnce(method, uri, headers, encoded, timeout);
    } catch (e) {
      final retryable = method == 'GET' &&
          (e is TimeoutException ||
              e is http.ClientException ||
              e.toString().contains('SocketException') ||
              e.toString().contains('Connection closed'));
      if (!retryable) {
        AppLogger.instance.error('network', '$method $path 请求失败', error: e);
        rethrow;
      }
      // Stale TCP keep-alive socket after iOS background/5G switch: recreate client & retry once.
      AppLogger.instance.warn('network', '$method $path 超时或断连，重置连接后自动重试', detail: e.toString().split('\n').first);
      resetConnections();
      try {
        res = await _sendOnce(method, uri, headers, encoded, timeout);
      } catch (retryErr) {
        AppLogger.instance.error('network', '$method $path 重试后仍失败', error: retryErr);
        rethrow;
      }
    }

    Map<String, dynamic> decoded = {};
    if (res.body.isNotEmpty) {
      final raw = jsonDecode(res.body);
      if (raw is Map<String, dynamic>) decoded = raw;
    }

    if (res.statusCode == 401) {
      final err = decoded['error']?.toString() ?? 'not_signed_in';
      if ((err == 'session_expired' || err == 'not_signed_in') &&
          _token != null && headers['Authorization'] == 'Bearer $_token') {
        await _clearToken();
        _user = null;
      }
      throw Exception(err);
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final errMsg = decoded['error']?.toString() ?? 'http_${res.statusCode}';
      AppLogger.instance.warn('network', '$method $path 返回 ${res.statusCode}', detail: errMsg);
      throw Exception(errMsg);
    }
    if (canCache) {
      _cache.put(cacheKey, decoded);
    } else if (method != 'GET') {
      _cache.invalidateForMutation(path);
    }
    return decoded;
  }

  Future<void> _saveToken(String token) async {
    _token = token;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kTokenKey, token);
    } catch (_) {}
  }

  Future<void> _clearToken() async {
    _pendingOrders.clear();
    _token = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kTokenKey);
    } catch (_) {}
  }

  AppUser _parseUser(Map<String, dynamic> raw) {
    return AppUser(
      id: (raw['id'] ?? '').toString(),
      email: (raw['email'] ?? '').toString(),
      displayName: (raw['displayName'] ?? raw['display_name'] ?? '朋友').toString(),
    );
  }

  Kitchen _parseKitchen(Map<String, dynamic> raw) {
    return Kitchen.fromJson(
      raw,
      memberId: (raw['member_id'] as num?)?.toInt(),
      role: raw['role']?.toString(),
      myNickname: raw['my_nickname']?.toString(),
      currentUserId: _user?.id,
    );
  }

  String _isoDate(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  // ---------- Auth ----------

  @override
  Future<AppUser?> restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _token = prefs.getString(_kTokenKey);
    } catch (_) {}
    if (_token == null || _token!.isEmpty) {
      _user = null;
      return null;
    }
    try {
      final data = await _request('GET', '/api/auth/me', forceNetwork: true);
      final rawUser = data['user'];
      if (rawUser is Map) {
        _user = _parseUser(Map<String, dynamic>.from(rawUser));
        await _cache.setNamespaceAndLoad(_user!.id);
        return _user;
      }
    } catch (_) {
      // A confirmed 401 clears credentials in _request. Transient failures are retryable.
      if (_token != null) rethrow;
      return null;
    }
    throw const FormatException('invalid_session_response');
  }

  @override
  Future<AppUser> signInWithPassword(String email, String password) async {
    final data = await _request('POST', '/auth/signin', body: {
      'email': email.trim(),
      'password': password,
    });
    await _saveToken((data['token'] ?? '').toString());
    _user = _parseUser(Map<String, dynamic>.from(data['user'] as Map));
    await _cache.setNamespaceAndLoad(_user!.id);
    return _user!;
  }

  @override
  Future<void> sendSignupVerificationCode(String email) async {
    await _request('POST', '/auth/signup/code', body: {
      'email': email.trim(),
    });
  }

  @override
  Future<AppUser> signUpWithPassword(
    String email,
    String password, {
    String? displayName,
    String? verificationCode,
  }) async {
    final data = await _request('POST', '/auth/signup', body: {
      'email': email.trim(),
      'password': password,
      if (displayName != null && displayName.trim().isNotEmpty)
        'displayName': displayName.trim(),
      if (verificationCode != null && verificationCode.trim().isNotEmpty)
        'verificationCode': verificationCode.trim(),
    });
    await _saveToken((data['token'] ?? '').toString());
    _user = _parseUser(Map<String, dynamic>.from(data['user'] as Map));
    await _cache.setNamespaceAndLoad(_user!.id);
    return _user!;
  }

  @override
  Future<AppUser> signInWithApple({
    required String identityToken,
    String? displayName,
    String? email,
  }) async {
    final data = await _request('POST', '/auth/apple', body: {
      'identityToken': identityToken,
      if (displayName != null && displayName.trim().isNotEmpty)
        'displayName': displayName.trim(),
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
    });
    await _saveToken((data['token'] ?? '').toString());
    _user = _parseUser(Map<String, dynamic>.from(data['user'] as Map));
    await _cache.setNamespaceAndLoad(_user!.id);
    return _user!;
  }

  @override
  Future<AppUser> signInWithGoogle({
    required String idToken,
    String? displayName,
    String? email,
  }) async {
    final data = await _request('POST', '/auth/google', body: {
      'idToken': idToken,
      if (displayName != null && displayName.trim().isNotEmpty)
        'displayName': displayName.trim(),
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
    });
    await _saveToken((data['token'] ?? '').toString());
    _user = _parseUser(Map<String, dynamic>.from(data['user'] as Map));
    await _cache.setNamespaceAndLoad(_user!.id);
    return _user!;
  }

  @override
  Future<void> signOut() async {
    unsubscribeLiveUpdates();
    await _cache.clearAll();
    await _clearToken();
    _user = null;
  }

  @override
  Future<void> deleteAccount() async {
    await _request('DELETE', '/api/auth/account');
    await signOut();
  }

  @override
  void subscribeLiveUpdates(void Function() onChanged) {
    unsubscribeLiveUpdates();
    _onChanged = onChanged;
    _pollTimer = Timer.periodic(Duration(seconds: _activeOrders ? 20 : 60), (_) {
      if (_user != null) {
        _onChanged?.call();
      }
    });
  }

  @override
  void unsubscribeLiveUpdates() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _onChanged = null;
  }

  // ---------- Kitchens ----------

  @override
  Future<List<Kitchen>> fetchMyKitchens() async {
    final data = await _request('GET', '/api/kitchens/mine');
    final rows = (data['kitchens'] as List?) ?? const [];
    return rows.map((e) => _parseKitchen(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<Kitchen?> fetchKitchen(int kitchenId) async {
    try {
      final data = await _request('GET', '/api/kitchens/$kitchenId');
      final raw = data['kitchen'];
      if (raw is! Map) return null;
      return _parseKitchen(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<Kitchen>> searchKitchens({String keyword = ''}) async {
    final data = await _request(
      'GET',
      '/api/kitchens/search',
      query: keyword.trim().isNotEmpty ? {'keyword': keyword.trim()} : null,
    );
    final rows = (data['kitchens'] as List?) ?? const [];
    return rows.map((e) => _parseKitchen(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<Map<int, int>> countPublicDishes(List<int> kitchenIds) async {
    if (kitchenIds.isEmpty) return {};
    final data = await _request('POST', '/api/kitchens/public-dish-counts', body: {
      'kitchenIds': kitchenIds,
    });
    final raw = (data['counts'] as Map?) ?? const {};
    return {
      for (final id in kitchenIds) id: (raw['$id'] as num?)?.toInt() ?? 0,
    };
  }

  @override
  Future<Kitchen> createKitchen({
    required String name,
    String description = '',
    String? coverPath,
    String? avatarPath,
    String themeId = 'retro_bistro',
    String story = '',
    String chefBio = '',
    String openStatus = 'open',
    String bookingHours = '',
    String menuStyle = 'list',
    String? inventoryMode,
    bool isPublic = false,
    bool linkIngredients = true,
    String nickname = '',
  }) async {
    final data = await _request('POST', '/api/kitchens', body: {
      'name': name.trim(),
      'description': description.trim(),
      'coverPath': coverPath,
      'avatarPath': avatarPath,
      'themeId': themeId,
      'story': story.trim(),
      'chefBio': chefBio.trim(),
      'openStatus': openStatus,
      'bookingHours': bookingHours.trim(),
      'menuStyle': menuStyle,
      'inventoryMode': ?inventoryMode,
      'isPublic': isPublic,
      'linkIngredients': linkIngredients,
      'nickname': nickname.trim(),
    });
    return _parseKitchen(Map<String, dynamic>.from(data['kitchen'] as Map));
  }

  @override
  Future<Kitchen> updateKitchen(
    int kitchenId, {
    required String name,
    required String description,
    required bool isPublic,
    bool? linkIngredients,
    String? inventoryMode,
    String? coverPath,
    bool clearCover = false,
    String? avatarPath,
    bool clearAvatar = false,
    String? themeId,
    String? story,
    String? chefBio,
    String? openStatus,
    String? bookingHours,
    String? menuStyle,
  }) async {
    final data = await _request('PATCH', '/api/kitchens/$kitchenId', body: {
      'name': name.trim(),
      'description': description.trim(),
      'isPublic': isPublic,
      'linkIngredients': ?linkIngredients,
      'inventoryMode': ?inventoryMode,
      if (clearCover) 'clearCover': true else 'coverPath': ?coverPath,
      if (clearAvatar) 'clearAvatar': true else 'avatarPath': ?avatarPath,
      'themeId': ?themeId,
      if (story != null) 'story': story.trim(),
      if (chefBio != null) 'chefBio': chefBio.trim(),
      'openStatus': ?openStatus,
      if (bookingHours != null) 'bookingHours': bookingHours.trim(),
      'menuStyle': ?menuStyle,
    });
    return _parseKitchen(Map<String, dynamic>.from(data['kitchen'] as Map));
  }

  @override
  Future<Kitchen> updateKitchenStatus(
    int kitchenId, {
    required String openStatus,
    String? bookingHours,
  }) async {
    final data = await _request('PATCH', '/api/kitchens/$kitchenId/status', body: {
      'openStatus': openStatus,
      if (bookingHours != null) 'bookingHours': bookingHours.trim(),
    });
    return _parseKitchen(Map<String, dynamic>.from(data['kitchen'] as Map));
  }

  @override
  Future<Kitchen> updateKitchenInventoryMode(int kitchenId, String inventoryMode) async {
    final data = await _request('PATCH', '/api/kitchens/$kitchenId/inventory-mode', body: {
      'inventoryMode': inventoryMode,
    });
    return _parseKitchen(Map<String, dynamic>.from(data['kitchen'] as Map));
  }

  @override
  Future<void> deleteKitchen(int kitchenId) async {
    await _request('DELETE', '/api/kitchens/$kitchenId');
  }

  // ---------- Invites & Members ----------

  @override
  Future<KitchenInvite> getKitchenInvite(int kitchenId) async {
    final data = await _request('GET', '/api/kitchens/$kitchenId/invite');
    return KitchenInvite.fromJson(Map<String, dynamic>.from(data['invite'] as Map));
  }

  @override
  Future<KitchenInvite> resetKitchenInvite(int kitchenId) async {
    final data = await _request('POST', '/api/kitchens/$kitchenId/invite/reset');
    return KitchenInvite.fromJson(Map<String, dynamic>.from(data['invite'] as Map));
  }

  @override
  Future<List<KitchenInviteLink>> fetchKitchenInvites(int kitchenId) async {
    final data = await _request('GET', '/api/kitchens/$kitchenId/invites');
    final rows = (data['invites'] as List?) ?? const [];
    return rows
        .map((e) => KitchenInviteLink.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<KitchenInviteLink> createKitchenInvite(
    int kitchenId, {
    String role = 'guest',
    String label = '',
    int? expiresInDays,
    int? maxUses,
  }) async {
    final data = await _request('POST', '/api/kitchens/$kitchenId/invites', body: {
      'role': role,
      if (label.trim().isNotEmpty) 'label': label.trim(),
      'expiresInDays': ?expiresInDays,
      'maxUses': ?maxUses,
    });
    return KitchenInviteLink.fromJson(Map<String, dynamic>.from(data['invite'] as Map));
  }

  @override
  Future<void> revokeKitchenInvite(int inviteId) async {
    await _request('DELETE', '/api/invites/$inviteId');
  }

  @override
  Future<Kitchen> joinKitchenByCode(String code, {String nickname = ''}) async {
    final data = await _request('POST', '/api/kitchens/join', body: {
      'code': code.trim(),
      'nickname': nickname.trim(),
    });
    return _parseKitchen(Map<String, dynamic>.from(data['kitchen'] as Map));
  }

  @override
  Future<List<KitchenMember>> fetchMembers(int kitchenId) async {
    final data = await _request('GET', '/api/kitchens/$kitchenId/members');
    final rows = (data['members'] as List?) ?? const [];
    return rows.map((e) => KitchenMember.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<KitchenMember> updateMemberNickname(int memberId, String nickname) async {
    final data = await _request('PATCH', '/api/members/$memberId', body: {
      'nickname': nickname.trim(),
    });
    return KitchenMember.fromJson(Map<String, dynamic>.from(data['member'] as Map));
  }

  @override
  Future<KitchenMember> updateMemberRole(int memberId, String role) async {
    final data = await _request('PATCH', '/api/members/$memberId', body: {
      'role': role,
    });
    return KitchenMember.fromJson(Map<String, dynamic>.from(data['member'] as Map));
  }

  @override
  Future<void> removeMember(int memberId) async {
    await _request('DELETE', '/api/members/$memberId');
  }

  @override
  Future<Map<int, DishAvailability>> fetchKitchenAvailability(int kitchenId) async {
    final data = await _request('GET', '/api/kitchens/$kitchenId/availability');
    final raw = (data['availability'] as Map?) ?? const {};
    final map = <int, DishAvailability>{};
    raw.forEach((key, value) {
      final dishId = int.tryParse(key.toString());
      if (dishId == null || value is! Map) return;
      final m = Map<String, dynamic>.from(value);
      map[dishId] = DishAvailability(
        hasRecipe: m['has_recipe'] == true,
        canMake: (m['can_make'] as num?)?.toInt(),
        expiredFlag: m['has_expired'] == true,
        expiringSoonFlag: m['has_expiring_soon'] == true,
      );
    });
    return map;
  }

  // ---------- Categories ----------

  @override
  Future<List<Category>> fetchCategories(int kitchenId, {bool publicOnly = false}) async {
    final data = await _request(
      'GET',
      '/api/kitchens/$kitchenId/categories',
      query: publicOnly ? {'publicOnly': 'true'} : null,
    );
    final rows = (data['categories'] as List?) ?? const [];
    return rows.map((e) => Category.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<Category> createCategory(int kitchenId, String name, {bool isPublic = true}) async {
    final data = await _request('POST', '/api/kitchens/$kitchenId/categories', body: {
      'name': name.trim(),
      'isPublic': isPublic,
    });
    return Category.fromJson(Map<String, dynamic>.from(data['category'] as Map));
  }

  @override
  Future<Category> updateCategory(int categoryId, {String? name, bool? isPublic}) async {
    final data = await _request('PATCH', '/api/categories/$categoryId', body: {
      if (name != null) 'name': name.trim(),
      'isPublic': ?isPublic,
    });
    return Category.fromJson(Map<String, dynamic>.from(data['category'] as Map));
  }

  @override
  Future<void> deleteCategory(int categoryId) async {
    await _request('DELETE', '/api/categories/$categoryId');
  }

  // ---------- Dishes & Tags ----------

  @override
  Future<List<Dish>> fetchDishes(
    int kitchenId, {
    bool publicOnly = false,
    List<String> tags = const [],
    String tagMode = 'all',
  }) async {
    final query = <String, String>{};
    if (publicOnly) query['publicOnly'] = 'true';
    if (tags.isNotEmpty) {
      query['tags'] = tags.join(',');
      query['tagMode'] = tagMode;
    }
    final data = await _request('GET', '/api/kitchens/$kitchenId/dishes', query: query);
    final rows = (data['dishes'] as List?) ?? const [];
    return rows.map((e) => Dish.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<Dish?> fetchDish(int dishId) async {
    try {
      final data = await _request('GET', '/api/dishes/$dishId');
      final raw = data['dish'];
      if (raw is! Map) return null;
      return Dish.fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<Dish>> searchDishes({
    String keyword = '',
    int? kitchenId,
    List<String> tags = const [],
    String tagMode = 'all',
  }) async {
    final query = <String, String>{};
    if (keyword.trim().isNotEmpty) query['keyword'] = keyword.trim();
    if (kitchenId != null) query['kitchenId'] = '$kitchenId';
    if (tags.isNotEmpty) {
      query['tags'] = tags.join(',');
      query['tagMode'] = tagMode;
    }
    final data = await _request('GET', '/api/dishes/search', query: query);
    final rows = (data['dishes'] as List?) ?? const [];
    return rows.map((e) => Dish.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<List<TagCount>> listKitchenTags({int kitchenId = 0}) async {
    final data = await _request('GET', '/api/tags', query: {'kitchenId': '$kitchenId'});
    final rows = (data['tags'] as List?) ?? const [];
    return rows.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return TagCount(
        name: (m['name'] ?? '').toString(),
        count: (m['count'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  @override
  Future<Dish> createDish({
    required int kitchenId,
    int? categoryId,
    required String name,
    String description = '',
    String recipe = '',
    List<String> imagePaths = const [],
    List<String> tags = const [],
    bool isPublic = true,
    bool isRecipePublic = true,
    bool isAvailable = true,
    bool isSignature = false,
  }) async {
    final data = await _request('POST', '/api/kitchens/$kitchenId/dishes', body: {
      'categoryId': categoryId,
      'name': name.trim(),
      'description': description.trim(),
      'recipe': recipe.trim(),
      'imagePaths': imagePaths,
      'tags': tags,
      'isPublic': isPublic,
      'isRecipePublic': isRecipePublic,
      'isAvailable': isAvailable,
      'isSignature': isSignature,
    });
    return Dish.fromJson(Map<String, dynamic>.from(data['dish'] as Map));
  }

  @override
  Future<Dish> updateDish(
    int dishId, {
    int? categoryId,
    bool clearCategory = false,
    String? name,
    String? description,
    String? recipe,
    List<String>? imagePaths,
    List<String>? tags,
    bool? isPublic,
    bool? isRecipePublic,
    bool? isAvailable,
    bool? isSignature,
  }) async {
    final data = await _request('PATCH', '/api/dishes/$dishId', body: {
      if (clearCategory) 'clearCategory': true else 'categoryId': ?categoryId,
      if (name != null) 'name': name.trim(),
      if (description != null) 'description': description.trim(),
      if (recipe != null) 'recipe': recipe.trim(),
      'imagePaths': ?imagePaths,
      'tags': ?tags,
      'isPublic': ?isPublic,
      'isRecipePublic': ?isRecipePublic,
      'isAvailable': ?isAvailable,
      'isSignature': ?isSignature,
    });
    return Dish.fromJson(Map<String, dynamic>.from(data['dish'] as Map));
  }

  @override
  Future<void> deleteDish(int dishId) async {
    await _request('DELETE', '/api/dishes/$dishId');
  }

  @override
  Future<void> reorderKitchenItems(
    int kitchenId,
    String kind,
    List<int> ids,
    List<int> expectedIds,
  ) async {
    await _request('POST', '/api/kitchens/$kitchenId/reorder', body: {
      'kind': kind,
      'ids': ids,
      'expectedIds': expectedIds,
    });
  }

  // ---------- Images (R2) ----------

  Future<String> _uploadBinary(Uint8List bytes, String filename, String kind) async {
    final uri = _uri('/api/images/upload', {'kind': kind, 'filename': filename});
    final res = await _http.post(
      uri,
      headers: {
        ..._headers(jsonBody: false),
        'Content-Type': 'application/octet-stream',
      },
      body: bytes,
    ).timeout(const Duration(seconds: 60));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('image_upload_failed');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return (data['path'] ?? '').toString();
  }

  @override
  Future<String> uploadDishImage(Uint8List bytes, String filename) {
    return _uploadBinary(bytes, filename, 'dish');
  }

  @override
  Future<String> uploadKitchenCover(Uint8List bytes, String filename) {
    return _uploadBinary(bytes, filename, 'kitchen');
  }

  @override
  Future<Map<String, String>> signImageUrls(List<String> paths) async {
    final map = <String, String>{};
    for (final p in paths) {
      if (p.isEmpty) continue;
      if (p.startsWith('http://') || p.startsWith('https://') || p.startsWith('data:image/')) {
        map[p] = p;
      } else {
        map[p] = '$baseUrl/images/$p';
      }
    }
    return map;
  }

  // ---------- Ingredients & Recipes ----------

  @override
  Future<List<Ingredient>> fetchIngredients(int kitchenId) async {
    final data = await _request('GET', '/api/kitchens/$kitchenId/ingredients');
    final rows = (data['ingredients'] as List?) ?? const [];
    return rows.map((e) => Ingredient.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<Ingredient> createIngredient({
    required int kitchenId,
    required String name,
    required String unit,
    required double initialStock,
    double alertThreshold = 0,
    DateTime? expiresAt,
  }) async {
    final data = await _request('POST', '/api/kitchens/$kitchenId/ingredients', body: {
      'name': name.trim(),
      'unit': unit.trim().isEmpty ? '份' : unit.trim(),
      'initialStock': initialStock,
      'alertThreshold': alertThreshold,
      if (expiresAt != null) 'expiresAt': _isoDate(expiresAt),
    });
    return Ingredient.fromJson(Map<String, dynamic>.from(data['ingredient'] as Map));
  }

  @override
  Future<Ingredient> updateIngredient(
    int ingredientId, {
    required String name,
    required String unit,
    required double alertThreshold,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
  }) async {
    final data = await _request('PATCH', '/api/ingredients/$ingredientId', body: {
      'name': name.trim(),
      'unit': unit.trim(),
      'alertThreshold': alertThreshold,
      if (clearExpiresAt) 'clearExpiresAt': true else if (expiresAt != null) 'expiresAt': _isoDate(expiresAt),
    });
    return Ingredient.fromJson(Map<String, dynamic>.from(data['ingredient'] as Map));
  }

  @override
  Future<void> deleteIngredient(int ingredientId) async {
    await _request('DELETE', '/api/ingredients/$ingredientId');
  }

  @override
  Future<double> adjustStock({
    required int ingredientId,
    required String mode,
    required double value,
    double? expectedStock,
    String reason = '',
    String? requestId,
  }) async {
    final data = await _request('POST', '/api/ingredients/$ingredientId/stock', body: {
      'mode': mode,
      'value': value,
      'expectedStock': ?expectedStock,
      'reason': reason.trim(),
      'requestId': ?requestId,
    });
    return (data['balance'] as num?)?.toDouble() ?? 0;
  }

  @override
  Future<List<StockLog>> fetchStockLogs(int ingredientId) async {
    final data = await _request('GET', '/api/ingredients/$ingredientId/logs');
    final rows = (data['logs'] as List?) ?? const [];
    return rows.map((e) => StockLog.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<List<DishIngredient>> fetchRecipes({int? kitchenId, int? dishId}) async {
    final query = <String, String>{};
    if (dishId != null) query['dishId'] = '$dishId';
    if (kitchenId != null) query['kitchenId'] = '$kitchenId';
    final data = await _request('GET', '/api/recipes', query: query);
    final rows = (data['recipes'] as List?) ?? const [];
    return rows.map((e) => DishIngredient.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<void> replaceDishIngredients(
    int dishId,
    int kitchenId,
    List<DishIngredient> rows,
  ) async {
    await _request('PUT', '/api/dishes/$dishId/ingredients', body: {
      'rows': rows
          .where((r) => r.amount > 0)
          .map((r) => {'ingredientId': r.ingredientId, 'amount': r.amount})
          .toList(),
    });
  }

  // ---------- Orders ----------

  KitchenOrder _parseOrder(Map<String, dynamic> raw) {
    final rawItems = (raw['items'] as List?) ?? const [];
    final items = rawItems
        .map((e) => OrderItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    return KitchenOrder.fromJson(
      raw,
      items: items,
      kitchenName: (raw['kitchen_name'] ?? '').toString(),
    );
  }

  // Reuse the same key after an ambiguous network failure, until a response arrives.
  final Map<String, String> _pendingOrders = {};

  @override
  Future<KitchenOrder> createOrder({
    required int kitchenId,
    required List<CartEntry> items,
    required String dinerName,
    String note = '',
    required String orderDate,
    required String mealTimeType,
    String? mealTimeStart,
    String? mealTimeEnd,
  }) async {
    final payload = <String, dynamic>{
      'kitchenId': kitchenId,
      'items': items
          .map((e) => {'dishId': e.dish.id, 'dishName': e.dish.name, 'quantity': e.count})
          .toList(),
      'dinerName': dinerName.trim(),
      'note': note.trim(),
      'orderDate': orderDate,
      'mealTimeType': mealTimeType,
      'mealTimeStart': mealTimeStart,
      'mealTimeEnd': mealTimeEnd,
    };
    final fingerprint = jsonEncode([_user?.id, payload]);
    final key = _pendingOrders.putIfAbsent(fingerprint, () {
      final random = Random.secure();
      return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    });
    final data = await _request('POST', '/api/orders', body: {...payload, 'clientRequestId': key});
    final order = _parseOrder(Map<String, dynamic>.from(data['order'] as Map));
    if (_pendingOrders[fingerprint] == key) _pendingOrders.remove(fingerprint);
    return order;
  }

  @override
  Future<List<KitchenOrder>> fetchMyOrders() async {
    final data = await _request('GET', '/api/orders/mine');
    final rows = (data['orders'] as List?) ?? const [];
    return rows.map((e) => _parseOrder(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<List<KitchenOrder>> fetchReceivedOrders(List<int> kitchenIds) async {
    if (kitchenIds.isEmpty) return [];
    final data = await _request(
      'GET',
      '/api/orders/received',
      query: {'kitchenIds': kitchenIds.join(',')},
    );
    final rows = (data['orders'] as List?) ?? const [];
    return rows.map((e) => _parseOrder(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<KitchenOrder?> fetchOrder(int orderId) async {
    try {
      final data = await _request('GET', '/api/orders/$orderId');
      final raw = data['order'];
      if (raw is! Map) return null;
      return _parseOrder(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> ackOrder(int orderId) async {
    await _request('POST', '/api/orders/$orderId/ack');
  }

  @override
  Future<AcceptOrderResult> acceptOrder(int orderId) async {
    final data = await _request('POST', '/api/orders/$orderId/accept');
    final ok = data['ok'] == true;
    final rawProblems = (data['problems'] as List?) ?? const [];
    final problems = rawProblems.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return DishShortageDetail(
        ingredientId: (m['ingredient_id'] as num?)?.toInt() ?? 0,
        ingredientName: (m['ingredient_name'] ?? '').toString(),
        unit: (m['unit'] ?? '').toString(),
        needed: (m['needed'] as num?)?.toDouble() ?? 0,
        stock: (m['stock'] as num?)?.toDouble() ?? 0,
        short: (m['short'] as num?)?.toDouble() ?? 0,
        dishes: (m['dishes'] ?? '').toString(),
      );
    }).toList();
    return AcceptOrderResult(
      ok: ok,
      problems: problems,
      isReservation: data['is_reservation'] == true,
      reservedCount: (data['reserved_count'] as num?)?.toInt() ?? 0,
      shoppingAdded: (data['shopping_added'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<void> finishOrder(int orderId) async {
    await _request('POST', '/api/orders/$orderId/finish');
  }

  @override
  Future<void> rejectOrder(int orderId, {String reason = ''}) async {
    await _request('POST', '/api/orders/$orderId/reject', body: {'reason': reason.trim()});
  }

  @override
  Future<void> cancelOrder(int orderId) async {
    await _request('POST', '/api/orders/$orderId/cancel');
  }

  // ---------- Shortages, Badges, Notifications ----------

  @override
  Future<void> reportShortage({
    required int kitchenId,
    required String dinerName,
    required List<DishShortageDetail> problems,
  }) async {
    await _request('POST', '/api/shortages', body: {
      'kitchenId': kitchenId,
      'dinerName': dinerName.trim(),
      'problems': problems
          .map((p) => {
                'dishes': p.dishes,
                'ingredientName': p.ingredientName,
                'needed': p.needed,
                'stock': p.stock,
              })
          .toList(),
    });
  }

  @override
  Future<List<ShortageAlert>> fetchShortageAlerts({int? kitchenId}) async {
    final data = await _request(
      'GET',
      '/api/shortages',
      query: kitchenId != null ? {'kitchenId': '$kitchenId'} : null,
    );
    final rows = (data['alerts'] as List?) ?? const [];
    return rows.map((e) => ShortageAlert.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<void> markShortageAlertsRead(List<int> ids) async {
    if (ids.isEmpty) return;
    await _request('POST', '/api/shortages/read', body: {'ids': ids});
  }

  @override
  Future<Map<int, KitchenBadge>> fetchKitchenBadges(List<int> kitchenIds) async {
    if (kitchenIds.isEmpty) return {};
    final data = await _request(
      'GET',
      '/api/kitchens/badges',
      query: {'kitchenIds': kitchenIds.join(',')},
    );
    final raw = (data['badges'] as Map?) ?? const {};
    return {
      for (final id in kitchenIds)
        id: KitchenBadge(
          pending: ((raw['$id'] as Map?)?['pending'] as num?)?.toInt() ?? 0,
          alerts: ((raw['$id'] as Map?)?['alerts'] as num?)?.toInt() ?? 0,
        ),
    };
  }

  @override
  Future<List<AppNotification>> fetchUnreadNotifications() async {
    final data = await _request('GET', '/api/notifications/unread');
    final rows = (data['notifications'] as List?) ?? const [];
    return rows.map((e) => AppNotification.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<void> markNotificationsRead({List<int>? ids}) async {
    await _request('POST', '/api/notifications/read', body: {
      'ids': ?ids,
    });
  }

  // ---------- Ratings & Stats ----------

  @override
  Future<DishRating> submitDishRating({
    required int kitchenId,
    required int dishId,
    int? orderId,
    required int score,
    String comment = '',
    String raterName = '',
  }) async {
    final data = await _request('POST', '/api/ratings', body: {
      'kitchenId': kitchenId,
      'dishId': dishId,
      'orderId': orderId,
      'score': score.clamp(1, 5),
      'comment': comment.trim(),
      'raterName': raterName.trim(),
    });
    return DishRating.fromJson(Map<String, dynamic>.from(data['rating'] as Map));
  }

  @override
  Future<List<DishRating>> fetchDishRatings({
    int? kitchenId,
    int? dishId,
    int? orderId,
  }) async {
    final query = <String, String>{};
    if (kitchenId != null) query['kitchenId'] = '$kitchenId';
    if (dishId != null) query['dishId'] = '$dishId';
    if (orderId != null) query['orderId'] = '$orderId';
    final data = await _request('GET', '/api/ratings', query: query);
    final rows = (data['ratings'] as List?) ?? const [];
    return rows.map((e) => DishRating.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<List<DishStats>> fetchDishStats({int? kitchenId}) async {
    final data = await _request(
      'GET',
      '/api/stats/dishes',
      query: kitchenId != null ? {'kitchenId': '$kitchenId'} : null,
    );
    final rows = (data['stats'] as List?) ?? const [];
    return rows.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return DishStats(
        dishId: (m['dish_id'] as num).toInt(),
        kitchenId: (m['kitchen_id'] as num).toInt(),
        dishName: (m['dish_name'] ?? '').toString(),
        kitchenName: (m['kitchen_name'] ?? '').toString(),
        avgScore: (m['avg_score'] as num?)?.toDouble() ?? 0,
        ratingCount: (m['rating_count'] as num?)?.toInt() ?? 0,
        orderCount: (m['order_count'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  @override
  Future<List<KitchenRatingSummary>> fetchAllKitchenStats() async {
    final data = await _request('GET', '/api/stats/kitchens');
    final rows = (data['stats'] as List?) ?? const [];
    return rows.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return KitchenRatingSummary(
        kitchenId: (m['kitchen_id'] as num).toInt(),
        kitchenName: (m['kitchen_name'] ?? '').toString(),
        avgScore: (m['avg_score'] as num?)?.toDouble() ?? 0,
        ratingCount: (m['rating_count'] as num?)?.toInt() ?? 0,
        totalOrders: (m['total_orders'] as num?)?.toInt() ?? 0,
        dishCount: (m['dish_count'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  @override
  Future<AiServiceStatus> fetchAiStatus() async {
    final data = await _request('GET', '/api/ai/status');
    return AiServiceStatus.fromJson(data);
  }

  AiGenerationResponse _parseAiGeneration(Map<String, dynamic> data) {
    final rawDrafts = (data['drafts'] as List?) ?? const [];
    final drafts = rawDrafts
        .whereType<Map>()
        .map((e) => AiDishDraft.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final batch = AiMenuBatch.fromJson(
      Map<String, dynamic>.from(data['batch'] as Map),
      draftsOverride: drafts,
    );
    final quota = data['quota'] is Map
        ? Map<String, dynamic>.from(data['quota'] as Map)
        : const <String, dynamic>{};
    return AiGenerationResponse(
      batch: batch,
      warning: (data['warning'] ?? batch.warning).toString(),
      dailyQuota: (quota['daily_quota'] as num?)?.toInt() ?? 50,
      usedToday: (quota['used_today'] as num?)?.toInt() ?? 0,
      remainingToday: (quota['remaining_today'] as num?)?.toInt() ?? 50,
    );
  }

  @override
  Future<AiGenerationResponse> generateAiTextMenu(
    int kitchenId, {
    required String prompt,
    int maxDishes = 15,
  }) async {
    final data = await _request(
      'POST',
      '/api/kitchens/$kitchenId/ai/parse-text',
      body: {'prompt': prompt.trim(), 'maxDishes': maxDishes},
    );
    return _parseAiGeneration(data);
  }

  @override
  Future<AiGenerationResponse> recognizeAiPhotos(
    int kitchenId, {
    List<String> imagePaths = const [],
    String hint = '',
    String mode = 'photo',
    String recipeText = '',
  }) async {
    final data = await _request(
      'POST',
      '/api/kitchens/$kitchenId/ai/recognize-photos',
      body: {
        'imagePaths': imagePaths,
        'hint': hint.trim(),
        'mode': mode,
        'recipeText': recipeText.trim(),
      },
    );
    return _parseAiGeneration(data);
  }

  @override
  Future<List<AiMenuBatch>> fetchAiDraftBatches(int kitchenId) async {
    final data = await _request('GET', '/api/kitchens/$kitchenId/ai/drafts');
    final rows = (data['batches'] as List?) ?? const [];
    return rows
        .whereType<Map>()
        .map((e) => AiMenuBatch.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<void> discardAiBatch(int kitchenId, int batchId) async {
    await _request('DELETE', '/api/kitchens/$kitchenId/ai/batches/$batchId');
  }

  @override
  Future<AiConfirmResult> confirmAiBatch(
    int kitchenId,
    int batchId,
    List<AiDraftConfirmItem> drafts,
  ) async {
    final data = await _request(
      'POST',
      '/api/kitchens/$kitchenId/ai/batches/$batchId/confirm',
      body: {'drafts': drafts.map((d) => d.toJson()).toList()},
    );
    final rawDishes = (data['created_dishes'] as List?) ?? const [];
    final rawCats = (data['created_categories'] as List?) ?? const [];
    return AiConfirmResult(
      createdDishes: rawDishes
          .whereType<Map>()
          .map((e) => Dish.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      createdCategories: rawCats
          .whereType<Map>()
          .map((e) => Category.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      linkedRecipeCount: (data['linked_recipe_count'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<Dish> updateDishPrepStatus(int dishId, String prepStatus) async {
    final data = await _request('PATCH', '/api/dishes/$dishId/prep-status', body: {
      'prepStatus': prepStatus,
    });
    return Dish.fromJson(Map<String, dynamic>.from(data['dish'] as Map));
  }

  @override
  Future<Ingredient> updateIngredientStatus(int ingredientId, String stockStatus) async {
    final data = await _request('PATCH', '/api/ingredients/$ingredientId/status', body: {
      'stockStatus': stockStatus,
    });
    return Ingredient.fromJson(Map<String, dynamic>.from(data['ingredient'] as Map));
  }

  @override
  Future<void> releaseOrder(int orderId, {String reason = ''}) async {
    await _request('POST', '/api/orders/$orderId/release', body: {'reason': reason.trim()});
  }

  @override
  Future<PrepRecommendations> fetchPrepRecommendations(int kitchenId) async {
    final data = await _request('GET', '/api/kitchens/$kitchenId/prep/recommendations');
    return PrepRecommendations.fromJson(data);
  }

  ShoppingListBundle _parseShoppingBundle(Map<String, dynamic> data) {
    final rawMerged = (data['merged_order_needs'] as List?) ?? const [];
    final rawItems = (data['items'] as List?) ?? const [];
    return ShoppingListBundle(
      inventoryMode: (data['inventory_mode'] ?? 'exact').toString(),
      activeOrderCount: (data['active_order_count'] as num?)?.toInt() ?? 0,
      mergedOrderNeeds: rawMerged
          .whereType<Map>()
          .map((e) => MergedProcurementItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      items: rawItems
          .whereType<Map>()
          .map((e) => ShoppingListItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  @override
  Future<ShoppingListBundle> fetchShoppingList(int kitchenId) async {
    final data = await _request('GET', '/api/kitchens/$kitchenId/shopping-list');
    return _parseShoppingBundle(data);
  }

  @override
  Future<ShoppingListBundle> generateShoppingList(int kitchenId, {List<int>? orderIds}) async {
    final data = await _request(
      'POST',
      '/api/kitchens/$kitchenId/shopping-list/generate',
      body: {'orderIds': ?orderIds},
    );
    return _parseShoppingBundle(data);
  }

  @override
  Future<ShoppingListItem> addShoppingListItem(
    int kitchenId, {
    required String name,
    double? amount,
    String unit = '',
    String note = '',
    int? ingredientId,
  }) async {
    final data = await _request('POST', '/api/kitchens/$kitchenId/shopping-list/items', body: {
      'name': name.trim(),
      'amount': ?amount,
      'unit': unit.trim(),
      'note': note.trim(),
      'ingredientId': ?ingredientId,
    });
    return ShoppingListItem.fromJson(Map<String, dynamic>.from(data['item'] as Map));
  }

  @override
  Future<ShoppingListItem> updateShoppingListItem(
    int itemId, {
    bool? checked,
    double? amount,
    String? unit,
    String? note,
    bool restock = false,
  }) async {
    final data = await _request('PATCH', '/api/shopping-list/items/$itemId', body: {
      'checked': ?checked,
      'amount': ?amount,
      if (unit != null) 'unit': unit.trim(),
      if (note != null) 'note': note.trim(),
      if (restock) 'restock': true,
    });
    return ShoppingListItem.fromJson(Map<String, dynamic>.from(data['item'] as Map));
  }

  @override
  Future<void> deleteShoppingListItem(int itemId) async {
    await _request('DELETE', '/api/shopping-list/items/$itemId');
  }

  @override
  Future<void> clearCheckedShoppingItems(int kitchenId) async {
    await _request('POST', '/api/kitchens/$kitchenId/shopping-list/clear-checked');
  }

  // ---------- Phase 5: Friends, Wishes, Treat Invitations & Dish Reactions ----------

  @override
  Future<FriendsBundle> fetchFriends() async {
    final data = await _request('GET', '/api/friends');
    List<FriendRecord> parseList(dynamic raw) {
      if (raw is! List) return const [];
      return raw.whereType<Map>().map((e) => FriendRecord.fromJson(Map<String, dynamic>.from(e))).toList();
    }

    final blocked = ((data['blocked_users'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => BlockedUser.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return FriendsBundle(
      myFriendCode: (data['my_friend_code'] ?? '').toString(),
      friends: parseList(data['friends']),
      incomingRequests: parseList(data['incoming_requests']),
      outgoingRequests: parseList(data['outgoing_requests']),
      blockedUsers: blocked,
    );
  }

  @override
  Future<void> sendFriendRequest(String friendCode, {String note = ''}) async {
    await _request('POST', '/api/friends/request', body: {
      'friendCode': friendCode.trim().toUpperCase(),
      'note': note.trim(),
    });
  }

  @override
  Future<void> respondFriendRequest(int friendshipId, {required bool accept}) async {
    await _request('POST', '/api/friends/$friendshipId/respond', body: {
      'action': accept ? 'accept' : 'decline',
    });
  }

  @override
  Future<void> removeFriend(int friendshipId) async {
    await _request('DELETE', '/api/friends/$friendshipId');
  }

  @override
  Future<void> blockUser(String targetUserId) async {
    await _request('POST', '/api/users/block', body: {'userId': targetUserId});
  }

  @override
  Future<void> unblockUser(String targetUserId) async {
    await _request('DELETE', '/api/users/block/$targetUserId');
  }

  @override
  Future<void> reportUser({
    String? targetUserId,
    int? kitchenId,
    required String reason,
    String detail = '',
  }) async {
    await _request('POST', '/api/users/report', body: {
      'targetUserId': ?targetUserId,
      'kitchenId': ?kitchenId,
      'reason': reason.trim(),
      'detail': detail.trim(),
    });
  }

  @override
  Future<VisitKitchensBundle> fetchVisitKitchens() async {
    final data = await _request('GET', '/api/social/visit-kitchens');
    List<Kitchen> parseKitchens(dynamic raw) {
      if (raw is! List) return const [];
      return raw.whereType<Map>().map((e) => _parseKitchen(Map<String, dynamic>.from(e))).toList();
    }

    return VisitKitchensBundle(
      friendKitchens: parseKitchens(data['friend_kitchens']),
      joinedKitchens: parseKitchens(data['joined_kitchens']),
      myKitchens: parseKitchens(data['my_kitchens']),
    );
  }

  @override
  Future<List<SocialFeedEvent>> fetchSocialFeed() async {
    final data = await _request('GET', '/api/social/feed');
    final rows = (data['events'] as List?) ?? const [];
    return rows.whereType<Map>().map((e) => SocialFeedEvent.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<List<DishWish>> fetchKitchenWishes(int kitchenId) async {
    final data = await _request('GET', '/api/kitchens/$kitchenId/wishes');
    final rows = (data['wishes'] as List?) ?? const [];
    return rows.whereType<Map>().map((e) => DishWish.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<DishWish> createDishWish(
    int kitchenId, {
    int? dishId,
    required String dishName,
    String note = '',
    String? preferredDate,
    String requesterName = '',
  }) async {
    final data = await _request('POST', '/api/kitchens/$kitchenId/wishes', body: {
      'dishId': ?dishId,
      'dishName': dishName.trim(),
      'note': note.trim(),
      'preferredDate': ?preferredDate,
      if (requesterName.trim().isNotEmpty) 'requesterName': requesterName.trim(),
    });
    return DishWish.fromJson(Map<String, dynamic>.from(data['wish'] as Map));
  }

  @override
  Future<DishWish> respondDishWish(
    int wishId, {
    required String action,
    String reply = '',
    bool convertToDish = false,
    bool convertToReservation = false,
    String? orderDate,
    String? mealTimeStart,
  }) async {
    final data = await _request('POST', '/api/wishes/$wishId/respond', body: {
      'action': action,
      'reply': reply.trim(),
      'convertToDish': convertToDish,
      'convertToReservation': convertToReservation,
      'orderDate': ?orderDate,
      'mealTimeStart': ?mealTimeStart,
    });
    return DishWish.fromJson(Map<String, dynamic>.from(data['wish'] as Map));
  }

  @override
  Future<TreatInvitationsBundle> fetchTreatInvitations() async {
    final data = await _request('GET', '/api/treat-invitations');
    List<TreatInvitation> parseList(dynamic raw) {
      if (raw is! List) return const [];
      return raw.whereType<Map>().map((e) => TreatInvitation.fromJson(Map<String, dynamic>.from(e))).toList();
    }

    return TreatInvitationsBundle(
      received: parseList(data['received']),
      sent: parseList(data['sent']),
    );
  }

  @override
  Future<TreatInvitation> createTreatInvitation(
    int kitchenId, {
    String? inviteeId,
    String inviteeName = '',
    required String title,
    String message = '',
    required String mealDate,
    String mealTime = '18:30',
    List<int> recommendedDishIds = const [],
  }) async {
    final data = await _request('POST', '/api/kitchens/$kitchenId/treat-invitations', body: {
      if (inviteeId != null && inviteeId.isNotEmpty) 'inviteeId': inviteeId,
      'inviteeName': inviteeName.trim(),
      'title': title.trim(),
      'message': message.trim(),
      'mealDate': mealDate,
      'mealTime': mealTime,
      'recommendedDishIds': recommendedDishIds,
    });
    return TreatInvitation.fromJson(Map<String, dynamic>.from(data['invitation'] as Map));
  }

  @override
  Future<TreatInvitation> rsvpTreatInvitation(
    int invitationId, {
    required String status,
    String note = '',
  }) async {
    final data = await _request('POST', '/api/treat-invitations/$invitationId/rsvp', body: {
      'status': status,
      'note': note.trim(),
    });
    return TreatInvitation.fromJson(Map<String, dynamic>.from(data['invitation'] as Map));
  }

  @override
  Future<void> cancelTreatInvitation(int invitationId) async {
    await _request('POST', '/api/treat-invitations/$invitationId/cancel');
  }

  @override
  Future<DishReactionSummary> fetchDishReactions(int dishId) async {
    final data = await _request('GET', '/api/dishes/$dishId/reactions');
    return DishReactionSummary.fromJson(data);
  }

  @override
  Future<DishReactionSummary> toggleDishReaction(int dishId, String kind) async {
    final data = await _request('POST', '/api/dishes/$dishId/reactions/toggle', body: {'kind': kind});
    return DishReactionSummary.fromJson(data);
  }

  @override
  Future<List<Dish>> fetchFavoriteDishes() async {
    final data = await _request('GET', '/api/social/favorites');
    final rows = (data['dishes'] as List?) ?? const [];
    return rows.whereType<Map>().map((e) => Dish.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  // ---------- Phase 6: Multi-Person Meal Events ----------

  @override
  Future<List<MealEvent>> fetchMealEvents() async {
    final data = await _request('GET', '/api/meal-events');
    final rows = (data['events'] as List?) ?? const [];
    return rows.whereType<Map>().map((e) => MealEvent.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<MealEventDetail> createMealEvent(
    int kitchenId, {
    required String title,
    String description = '',
    required String eventDate,
    String eventTime = '18:30',
    String locationNote = '',
    List<String> inviteFriendIds = const [],
    List<int> initialDishIds = const [],
  }) async {
    final data = await _request('POST', '/api/kitchens/$kitchenId/meal-events', body: {
      'title': title.trim(),
      'description': description.trim(),
      'eventDate': eventDate,
      'eventTime': eventTime,
      'locationNote': locationNote.trim(),
      'inviteFriendIds': inviteFriendIds,
      'initialDishIds': initialDishIds,
    });
    return MealEventDetail.fromJson(data);
  }

  @override
  Future<MealEventDetail> joinMealEventByCode(String code, {String displayName = ''}) async {
    final data = await _request('POST', '/api/meal-events/join', body: {
      'code': code.trim().toUpperCase(),
      if (displayName.trim().isNotEmpty) 'displayName': displayName.trim(),
    });
    return MealEventDetail.fromJson(data);
  }

  @override
  Future<MealEventDetail> fetchMealEventDetail(int eventId) async {
    final data = await _request('GET', '/api/meal-events/$eventId');
    return MealEventDetail.fromJson(data);
  }

  @override
  Future<void> updateMealEventRsvp(int eventId, {required String rsvpStatus, String dietaryNote = ''}) async {
    await _request('POST', '/api/meal-events/$eventId/rsvp', body: {
      'rsvpStatus': rsvpStatus,
      'dietaryNote': dietaryNote.trim(),
    });
  }

  @override
  Future<MealCandidateDish> addMealCandidate(
    int eventId, {
    int? dishId,
    required String dishName,
    String note = '',
  }) async {
    final data = await _request('POST', '/api/meal-events/$eventId/candidates', body: {
      'dishId': ?dishId,
      'dishName': dishName.trim(),
      'note': note.trim(),
    });
    return MealCandidateDish.fromJson(Map<String, dynamic>.from(data['candidate'] as Map));
  }

  @override
  Future<void> removeMealCandidate(int eventId, int candidateId) async {
    await _request('DELETE', '/api/meal-events/$eventId/candidates/$candidateId');
  }

  @override
  Future<void> toggleMealCandidateVote(int eventId, int candidateId) async {
    await _request('POST', '/api/meal-events/$eventId/candidates/$candidateId/vote');
  }

  @override
  Future<MealEventDetail> confirmMealEventMenu(int eventId, List<MealMenuItem> items) async {
    final data = await _request('POST', '/api/meal-events/$eventId/confirm-menu', body: {
      'items': items.map((i) => i.toConfirmJson()).toList(),
    });
    return MealEventDetail.fromJson(data);
  }

  @override
  Future<void> completeMealEvent(int eventId) async {
    await _request('POST', '/api/meal-events/$eventId/complete');
  }

  @override
  Future<void> cancelMealEvent(int eventId) async {
    await _request('POST', '/api/meal-events/$eventId/cancel');
  }

  @override
  Future<MealTask> addMealTask(
    int eventId, {
    required String kind,
    required String title,
    String detail = '',
    bool claimImmediately = false,
  }) async {
    final data = await _request('POST', '/api/meal-events/$eventId/tasks', body: {
      'kind': kind,
      'title': title.trim(),
      'detail': detail.trim(),
      'claimImmediately': claimImmediately,
    });
    return MealTask.fromJson(Map<String, dynamic>.from(data['task'] as Map));
  }

  @override
  Future<void> claimMealTask(int eventId, int taskId, {bool unclaim = false}) async {
    await _request('POST', '/api/meal-events/$eventId/tasks/$taskId/claim', body: {'unclaim': unclaim});
  }

  @override
  Future<void> toggleMealTaskDone(int eventId, int taskId) async {
    await _request('POST', '/api/meal-events/$eventId/tasks/$taskId/toggle-done');
  }

  @override
  Future<void> deleteMealTask(int eventId, int taskId) async {
    await _request('DELETE', '/api/meal-events/$eventId/tasks/$taskId');
  }

  // ---------- Phase 7: Food Memoir & Dining Life Log ----------

  @override
  Future<String> uploadMemoryImage(Uint8List bytes, String filename) =>
      _uploadBinary(bytes, filename, 'memory');

  @override
  Future<List<MealMemory>> fetchMemories({
    int? kitchenId,
    int? dishId,
    String? participantId,
    String? month,
    String? year,
    String scope = 'all',
  }) async {
    final query = <String, String>{};
    if (kitchenId != null) query['kitchenId'] = '$kitchenId';
    if (dishId != null) query['dishId'] = '$dishId';
    if (participantId != null && participantId.isNotEmpty) query['participantId'] = participantId;
    if (month != null && month.isNotEmpty) query['month'] = month;
    if (year != null && year.isNotEmpty) query['year'] = year;
    if (scope.isNotEmpty && scope != 'all') query['scope'] = scope;
    final data = await _request('GET', '/api/memories', query: query.isEmpty ? null : query);
    return ((data['memories'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => MealMemory.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<MealMemory> fetchMemoryDetail(int memoryId) async {
    final data = await _request('GET', '/api/memories/$memoryId');
    return MealMemory.fromJson(Map<String, dynamic>.from(data['memory'] as Map));
  }

  @override
  Future<MealMemory> createMemory({
    required String title,
    String story = '',
    String mood = '',
    required String memoryDate,
    int? kitchenId,
    String visibility = 'private',
    List<MemoryDishItem> dishes = const [],
    List<MemoryParticipant> participants = const [],
    List<String> photoPaths = const [],
  }) async {
    final data = await _request('POST', '/api/memories', body: {
      'title': title.trim(),
      'story': story.trim(),
      'mood': mood.trim(),
      'memoryDate': memoryDate,
      'kitchenId': ?kitchenId,
      'visibility': visibility,
      'dishes': dishes.map((d) => d.toCreateJson()).toList(),
      'participants': participants.map((p) => p.toCreateJson()).toList(),
      'photoPaths': photoPaths,
    });
    return MealMemory.fromJson(Map<String, dynamic>.from(data['memory'] as Map));
  }

  @override
  Future<MemoryCaptureResult> captureMemoryFromOrder(
    int orderId, {
    String? title,
    String story = '',
    String mood = '',
    String visibility = 'private',
  }) async {
    final data = await _request('POST', '/api/memories/from-order/$orderId', body: {
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      if (story.trim().isNotEmpty) 'story': story.trim(),
      if (mood.trim().isNotEmpty) 'mood': mood.trim(),
      'visibility': visibility,
    });
    return MemoryCaptureResult(
      memory: MealMemory.fromJson(Map<String, dynamic>.from(data['memory'] as Map)),
      alreadyExists: data['already_exists'] == true,
    );
  }

  @override
  Future<MemoryCaptureResult> captureMemoryFromMealEvent(
    int eventId, {
    String? title,
    String story = '',
    String mood = '',
    String visibility = 'private',
  }) async {
    final data = await _request('POST', '/api/memories/from-meal-event/$eventId', body: {
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      if (story.trim().isNotEmpty) 'story': story.trim(),
      if (mood.trim().isNotEmpty) 'mood': mood.trim(),
      'visibility': visibility,
    });
    return MemoryCaptureResult(
      memory: MealMemory.fromJson(Map<String, dynamic>.from(data['memory'] as Map)),
      alreadyExists: data['already_exists'] == true,
    );
  }

  @override
  Future<MealMemory> updateMemory(
    int memoryId, {
    String? title,
    String? story,
    String? mood,
    String? memoryDate,
    String? visibility,
  }) async {
    final data = await _request('PATCH', '/api/memories/$memoryId', body: {
      if (title != null) 'title': title.trim(),
      if (story != null) 'story': story.trim(),
      if (mood != null) 'mood': mood.trim(),
      'memoryDate': ?memoryDate,
      'visibility': ?visibility,
    });
    return MealMemory.fromJson(Map<String, dynamic>.from(data['memory'] as Map));
  }

  @override
  Future<void> deleteMemory(int memoryId) async {
    await _request('DELETE', '/api/memories/$memoryId');
  }

  @override
  Future<MemoryPhoto> addMemoryPhoto(
    int memoryId, {
    required String imagePath,
    String caption = '',
    int? dishId,
  }) async {
    final data = await _request('POST', '/api/memories/$memoryId/photos', body: {
      'imagePath': imagePath,
      'caption': caption.trim(),
      'dishId': ?dishId,
    });
    return MemoryPhoto.fromJson(Map<String, dynamic>.from(data['photo'] as Map));
  }

  @override
  Future<void> deleteMemoryPhoto(int memoryId, int photoId) async {
    await _request('DELETE', '/api/memories/$memoryId/photos/$photoId');
  }

  @override
  Future<MemoryNote> addMemoryNote(int memoryId, String content) async {
    final data = await _request('POST', '/api/memories/$memoryId/notes', body: {
      'content': content.trim(),
    });
    return MemoryNote.fromJson(Map<String, dynamic>.from(data['note'] as Map));
  }

  @override
  Future<void> deleteMemoryNote(int memoryId, int noteId) async {
    await _request('DELETE', '/api/memories/$memoryId/notes/$noteId');
  }

  @override
  Future<MemorySummary> fetchMemorySummary({required String year, String? month}) async {
    final query = <String, String>{'year': year};
    if (month != null && month.isNotEmpty) query['month'] = month;
    final data = await _request('GET', '/api/memories/summary', query: query);
    return MemorySummary.fromJson(Map<String, dynamic>.from(data['summary'] as Map));
  }

  @override
  Future<DishStoryBundle> fetchDishStory(int dishId) async {
    final data = await _request('GET', '/api/dishes/$dishId/story');
    return DishStoryBundle.fromJson(Map<String, dynamic>.from(data['dish_story'] as Map));
  }

  @override
  Future<String> updateDishStory(int dishId, String story) async {
    final data = await _request('PATCH', '/api/dishes/$dishId/story', body: {'story': story.trim()});
    return (data['story'] ?? story.trim()).toString();
  }

  // ---------- Phase 8: Entitlements & Privacy-Safe Funnel Analytics ----------

  @override
  Future<EntitlementBundle> fetchEntitlement() async {
    final data = await _request('GET', '/api/entitlements/me');
    return EntitlementBundle.fromJson(data);
  }

  @override
  Future<UserEntitlement> verifyPurchaseReceipt({
    required String platform,
    required String productId,
    required String transactionId,
    String receiptData = '',
  }) async {
    final data = await _request('POST', '/api/entitlements/verify-receipt', body: {
      'platform': platform,
      'productId': productId,
      'transactionId': transactionId,
      if (receiptData.isNotEmpty) 'receiptData': receiptData,
    });
    return UserEntitlement.fromJson(Map<String, dynamic>.from(data['entitlement'] as Map));
  }

  @override
  Future<UserEntitlement> restorePurchases() async {
    final data = await _request('POST', '/api/entitlements/restore');
    return UserEntitlement.fromJson(Map<String, dynamic>.from(data['entitlement'] as Map));
  }

  @override
  Future<void> trackAnalyticsEvent(
    String eventName, {
    Map<String, dynamic> properties = const {},
    String platform = 'ios',
  }) async {
    try {
      await _request('POST', '/api/analytics/events', body: {
        'eventName': eventName,
        'properties': properties,
        'platform': platform,
        'appVersion': AppConfig.appVersion,
      });
    } catch (_) {
      // Telemetry is strictly best-effort and never breaks UX.
    }
  }

  @override
  Future<Map<String, int>> fetchMyAnalyticsFunnel() async {
    final data = await _request('GET', '/api/analytics/funnel');
    final raw = data['events'] is Map ? Map<String, dynamic>.from(data['events'] as Map) : const <String, dynamic>{};
    return {for (final e in raw.entries) e.key: (e.value as num?)?.toInt() ?? 0};
  }

  @override
  Future<List<KitchenHouseholdProfile>> fetchHouseholdProfiles(int kitchenId) async {
    final data = await _request('GET', '/api/kitchens/$kitchenId/household-profiles');
    final list = (data['profiles'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => KitchenHouseholdProfile.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<KitchenHouseholdProfile> saveHouseholdProfile(
    int kitchenId, {
    int? memberId,
    String? name,
    String relationLabel = '',
    List<String> foodRules = const [],
    String note = '',
  }) async {
    final data = await _request('POST', '/api/kitchens/$kitchenId/household-profiles', body: {
      'memberId': ?memberId,
      'name': ?name,
      'relationLabel': relationLabel,
      'foodRules': foodRules,
      'note': note,
    });
    return KitchenHouseholdProfile.fromJson(Map<String, dynamic>.from(data['profile'] as Map));
  }

  @override
  Future<KitchenHouseholdProfile> updateHouseholdProfile(
    int profileId, {
    String? name,
    String? relationLabel,
    List<String>? foodRules,
    String? note,
  }) async {
    final data = await _request('PATCH', '/api/household-profiles/$profileId', body: {
      'name': ?name,
      'relationLabel': ?relationLabel,
      'foodRules': ?foodRules,
      'note': ?note,
    });
    return KitchenHouseholdProfile.fromJson(Map<String, dynamic>.from(data['profile'] as Map));
  }

  @override
  Future<void> deleteHouseholdProfile(int profileId) async {
    await _request('DELETE', '/api/household-profiles/$profileId');
  }

  @override
  Future<void> registerPushToken(
    String token, {
    String platform = 'ios',
    String environment = 'production',
  }) async {
    await _request('POST', '/api/push-tokens', body: {
      'token': token.trim(),
      'platform': platform,
      'environment': environment,
    });
  }

  @override
  Future<void> unregisterPushToken({String? token}) async {
    await _request('DELETE', '/api/push-tokens', body: {
      if (token != null && token.trim().isNotEmpty) 'token': token.trim(),
    });
  }

  @override
  Future<KitchenOrder?> simulateFriendOrder() async => null;
}
