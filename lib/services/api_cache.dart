import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class _CachedResponse {
  final Map<String, dynamic> data;
  final DateTime savedAt;
  final bool fromDisk;

  const _CachedResponse({
    required this.data,
    required this.savedAt,
    this.fromDisk = false,
  });
}

/// Lightweight in-memory + SharedPreferences GET response cache for Tablejo.
///
/// - Switching tabs / revisiting screens serves fresh in-memory cache immediately.
/// - Any write mutation (POST / PATCH / PUT / DELETE) invalidates affected entries.
/// - On cold start, disk-persisted entries render immediately while a background
///   refresh pulls latest data from Cloudflare Workers.
class ApiResponseCache {
  static const _kStoragePrefix = 'tablejo_api_cache_v1_';
  static const int _maxEntries = 60;
  static const int _maxPayloadChars = 48 * 1024;
  static const Duration _defaultTtl = Duration(minutes: 10);

  bool enabled;
  String _namespace = 'anon';
  final Map<String, _CachedResponse> _entries = {};
  Timer? _saveTimer;

  ApiResponseCache({this.enabled = true});

  int get entryCount => _entries.length;

  int get approxBytes {
    var total = 0;
    for (final entry in _entries.values) {
      total += jsonEncode(entry.data).length;
    }
    return total;
  }

  String get _storageKey => '$_kStoragePrefix$_namespace';

  static String buildKey(String path, [Map<String, String>? query]) {
    if (query == null || query.isEmpty) return path;
    final keys = query.keys.toList()..sort();
    final qs = keys.map((k) => '$k=${query[k] ?? ''}').join('&');
    return '$path?$qs';
  }

  /// Only cache read-heavy user/kitchen/social endpoints; never cache auth,
  /// short-lived signed image URLs, health checks, or AI status probes.
  static bool isCacheablePath(String path) {
    if (path.startsWith('/auth/') ||
        path == '/health' ||
        path == '/config' ||
        path.startsWith('/api/images/') ||
        path.startsWith('/api/ai/') ||
        path.startsWith('/api/analytics/')) {
      return false;
    }
    return path.startsWith('/api/');
  }

  Future<void> setNamespaceAndLoad(String namespace) async {
    final clean = namespace.trim().isEmpty ? 'anon' : namespace.trim();
    if (_namespace == clean && _entries.isNotEmpty) return;
    _namespace = clean;
    _entries.clear();
    if (!enabled) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final now = DateTime.now();
      for (final entry in decoded.entries) {
        final key = entry.key.toString();
        final val = entry.value;
        if (val is! Map) continue;
        final savedMs = (val['saved_at'] as num?)?.toInt();
        final data = val['data'];
        if (savedMs == null || data is! Map) continue;
        final savedAt = DateTime.fromMillisecondsSinceEpoch(savedMs);
        // Keep disk cache up to 24 hours for instant cold-start preview before background refresh.
        if (now.difference(savedAt).inHours >= 24) continue;
        _entries[key] = _CachedResponse(
          data: Map<String, dynamic>.from(data),
          savedAt: savedAt,
          fromDisk: true,
        );
      }
    } catch (_) {
      // Corrupt cache is safely ignored.
    }
  }

  Map<String, dynamic>? get(String key, {bool bypassDiskSeed = false}) {
    if (!enabled) return null;
    final hit = _entries[key];
    if (hit == null) return null;
    if (hit.fromDisk) {
      if (bypassDiskSeed) return null;
      return _cloneMap(hit.data);
    }
    if (DateTime.now().difference(hit.savedAt) > _defaultTtl) {
      _entries.remove(key);
      return null;
    }
    return _cloneMap(hit.data);
  }

  void put(String key, Map<String, dynamic> data) {
    if (!enabled) return;
    final encoded = jsonEncode(data);
    if (encoded.length > _maxPayloadChars) return;
    _entries.remove(key);
    _entries[key] = _CachedResponse(
      data: Map<String, dynamic>.from(jsonDecode(encoded) as Map),
      savedAt: DateTime.now(),
      fromDisk: false,
    );
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    _schedulePersist();
  }

  /// Invalidates affected cached GET entries whenever a write request succeeds.
  void invalidateForMutation(String path) {
    if (_entries.isEmpty) return;
    // Always invalidate badges & notifications on any mutation.
    _removeWhere((k) =>
        k.startsWith('/api/badges') ||
        k.startsWith('/api/notifications'));

    if (path.startsWith('/api/orders')) {
      _removeWhere((k) =>
          k.startsWith('/api/orders') ||
          k.startsWith('/api/kitchens') ||
          k.startsWith('/api/social/visit-kitchens') ||
          k.startsWith('/api/social/feed') ||
          k.startsWith('/api/stats'));
    } else if (path.startsWith('/api/kitchens') ||
        path.startsWith('/api/dishes') ||
        path.startsWith('/api/categories') ||
        path.startsWith('/api/ingredients') ||
        path.startsWith('/api/shopping-list') ||
        path.startsWith('/api/invites')) {
      _removeWhere((k) =>
          k.startsWith('/api/kitchens') ||
          k.startsWith('/api/social/visit-kitchens') ||
          k.startsWith('/api/social/feed') ||
          k.startsWith('/api/orders') ||
          k.startsWith('/api/stats') ||
          k.startsWith('/api/search'));
    } else if (path.startsWith('/api/social')) {
      _removeWhere((k) =>
          k.startsWith('/api/social') ||
          k.startsWith('/api/kitchens'));
    } else if (path.startsWith('/api/meal-events')) {
      _removeWhere((k) =>
          k.startsWith('/api/meal-events') ||
          k.startsWith('/api/orders') ||
          k.startsWith('/api/social/feed'));
    } else if (path.startsWith('/api/memories')) {
      _removeWhere((k) =>
          k.startsWith('/api/memories') ||
          k.startsWith('/api/social/feed'));
    } else {
      // Unknown write endpoint: invalidate all safely.
      _entries.clear();
    }
    _schedulePersist();
  }

  /// Drops all in-memory & persisted entries (e.g. pull-to-refresh or user clear).
  Future<void> clearAll({bool removeDisk = true}) async {
    _saveTimer?.cancel();
    _entries.clear();
    if (!removeDisk) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_storageKey);
    } catch (_) {}
  }

  /// Marks all current entries as disk-seeded so a background refresh will bypass them
  /// while keeping cached data visible until fresh responses replace them.
  void markAllForBackgroundRefresh() {
    if (_entries.isEmpty) return;
    for (final key in _entries.keys.toList()) {
      final old = _entries[key]!;
      _entries[key] = _CachedResponse(
        data: old.data,
        savedAt: old.savedAt,
        fromDisk: true,
      );
    }
  }

  void _removeWhere(bool Function(String key) test) {
    final keys = _entries.keys.where(test).toList();
    for (final k in keys) {
      _entries.remove(k);
    }
  }

  void _schedulePersist() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 350), () {
      _persistNow();
    });
  }

  Future<void> _persistNow() async {
    if (!enabled) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_entries.isEmpty) {
        await prefs.remove(_storageKey);
        return;
      }
      final payload = <String, dynamic>{};
      for (final e in _entries.entries) {
        payload[e.key] = {
          'saved_at': e.value.savedAt.millisecondsSinceEpoch,
          'data': e.value.data,
        };
      }
      await prefs.setString(_storageKey, jsonEncode(payload));
    } catch (_) {}
  }

  Map<String, dynamic> _cloneMap(Map<String, dynamic> map) {
    return Map<String, dynamic>.from(jsonDecode(jsonEncode(map)) as Map);
  }
}
