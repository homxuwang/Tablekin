import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/common_dishes_catalog.dart';

class DishCatalogPage {
  final List<CommonDishTemplate> dishes;
  final int total;
  final bool hasMore;
  final List<CommonDishCategory>? categories;
  final bool fromCloud;

  const DishCatalogPage({
    required this.dishes,
    required this.total,
    required this.hasMore,
    this.categories,
    required this.fromCloud,
  });
}

/// Manages a compact partial local cache of the common dish catalog while
/// delegating full-text indexed search & pagination to Cloudflare D1
/// (`GET /catalog/dishes`).
class DishCatalogService {
  static const String _kCacheKey = 'tablejo_dish_catalog_cache_v1';
  static const int _maxLocalCachedDishes = 60;

  DishCatalogService._();
  static final DishCatalogService instance = DishCatalogService._();

  http.Client? _overrideClient;
  List<CommonDishCategory> _cachedCategories = List<CommonDishCategory>.from(commonDishCategories);
  final Map<String, CommonDishTemplate> _cachedDishesById = {
    for (final d in allCommonDishes) d.id: d,
  };
  bool _loadedFromDisk = false;

  /// Allows unit/widget tests to inject a deterministic MockClient.
  void setClientForTest(http.Client? client) {
    _overrideClient = client;
  }

  void resetForTest() {
    _overrideClient = null;
    _loadedFromDisk = false;
    _cachedCategories = List<CommonDishCategory>.from(commonDishCategories);
    _cachedDishesById
      ..clear()
      ..addEntries(allCommonDishes.map((d) => MapEntry(d.id, d)));
  }

  List<CommonDishCategory> get cachedCategories => List.unmodifiable(_cachedCategories);

  Future<void> ensureDiskCacheLoaded() async {
    if (_loadedFromDisk) return;
    _loadedFromDisk = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kCacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;

      final rawCats = decoded['categories'];
      if (rawCats is List && rawCats.isNotEmpty) {
        final parsedCats = rawCats
            .whereType<Map>()
            .map((e) => CommonDishCategory.fromSummaryJson(Map<String, dynamic>.from(e)))
            .where((c) => c.id.isNotEmpty)
            .toList();
        if (parsedCats.isNotEmpty) {
          _cachedCategories = parsedCats;
        }
      }

      final rawDishes = decoded['dishes'];
      if (rawDishes is List) {
        for (final item in rawDishes.whereType<Map>()) {
          final dish = CommonDishTemplate.fromJson(Map<String, dynamic>.from(item));
          if (dish.id.isNotEmpty) {
            _cachedDishesById[dish.id] = dish;
          }
        }
      }
    } catch (_) {
      // Ignore corrupt cache safely; built-in starter dishes remain available.
    }
  }

  Future<void> _persistPartialCache() async {
    try {
      // Keep only a compact partial subset on disk (most popular / recently fetched).
      final compactDishes = _cachedDishesById.values.toList()
        ..sort((a, b) => b.popularity.compareTo(a.popularity));
      final trimmed = compactDishes.take(_maxLocalCachedDishes).map((d) => d.toJson()).toList();
      final payload = {
        'categories': _cachedCategories.map((c) => c.toSummaryJson()).toList(),
        'dishes': trimmed,
      };
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kCacheKey, jsonEncode(payload));
    } catch (_) {
      // Best-effort disk cache.
    }
  }

  /// Queries the D1 full-text indexed catalog when online, and smoothly falls
  /// back to the partial local cache when offline or in local demo mode.
  Future<DishCatalogPage> query({
    required String apiBaseUrl,
    String categoryId = 'all',
    String query = '',
    int limit = 30,
    int offset = 0,
    bool includeCategories = false,
  }) async {
    await ensureDiskCacheLoaded();

    final trimmedBase = apiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmedBase.isNotEmpty) {
      try {
        final params = <String, String>{
          'limit': '$limit',
          'offset': '$offset',
          if (query.trim().isNotEmpty) 'q': query.trim(),
          if (categoryId.isNotEmpty && categoryId != 'all') 'category': categoryId,
          if (includeCategories) 'include_categories': '1',
        };
        final uri = Uri.parse('$trimmedBase/catalog/dishes').replace(queryParameters: params);
        final client = _overrideClient ?? http.Client();
        try {
          final res = await client.get(uri).timeout(const Duration(seconds: 8));
          if (res.statusCode == 200) {
            final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
            final dishes = ((data['dishes'] as List?) ?? const [])
                .whereType<Map>()
                .map((m) => CommonDishTemplate.fromJson(Map<String, dynamic>.from(m)))
                .toList();
            final total = (data['total'] as num?)?.toInt() ?? dishes.length;
            final hasMore = data['has_more'] == true;

            List<CommonDishCategory>? categories;
            if (data['categories'] is List) {
              categories = (data['categories'] as List)
                  .whereType<Map>()
                  .map((m) => CommonDishCategory.fromSummaryJson(Map<String, dynamic>.from(m)))
                  .where((c) => c.id.isNotEmpty)
                  .toList();
              if (categories.isNotEmpty) {
                _cachedCategories = categories;
              }
            }

            // Merge newly fetched slice into compact partial cache (capped on persist)
            if (offset == 0 && dishes.isNotEmpty) {
              for (final d in dishes.take(24)) {
                _cachedDishesById[d.id] = d;
              }
              await _persistPartialCache();
            }

            return DishCatalogPage(
              dishes: dishes,
              total: total,
              hasMore: hasMore,
              categories: categories,
              fromCloud: true,
            );
          }
        } finally {
          if (_overrideClient == null) client.close();
        }
      } catch (_) {
        // Fall back gracefully to local partial cache when offline.
      }
    }

    return _queryLocalCache(
      categoryId: categoryId,
      query: query,
      limit: limit,
      offset: offset,
      includeCategories: includeCategories,
    );
  }

  DishCatalogPage _queryLocalCache({
    required String categoryId,
    required String query,
    required int limit,
    required int offset,
    required bool includeCategories,
  }) {
    final q = query.trim().toLowerCase();
    Iterable<CommonDishTemplate> items = _cachedDishesById.values;
    if (categoryId.isNotEmpty && categoryId != 'all') {
      items = items.where((d) => d.categoryId == categoryId);
    }
    if (q.isNotEmpty) {
      final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
      items = items.where((d) {
        final haystack = [
          d.nameZh,
          d.nameEn,
          d.descriptionZh,
          d.descriptionEn,
          d.menuCategoryZh,
          d.menuCategoryEn,
          ...d.tagsZh,
          ...d.tagsEn,
        ].join(' ').toLowerCase();
        return tokens.every((t) => haystack.contains(t));
      });
    }
    final list = items.toList()..sort((a, b) => b.popularity.compareTo(a.popularity));
    final total = list.length;
    final paged = offset >= total
        ? const <CommonDishTemplate>[]
        : list.skip(offset).take(limit).toList();
    return DishCatalogPage(
      dishes: paged,
      total: total,
      hasMore: offset + paged.length < total,
      categories: includeCategories ? List<CommonDishCategory>.from(_cachedCategories) : null,
      fromCloud: false,
    );
  }
}
