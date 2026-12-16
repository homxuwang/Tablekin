import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';

/// Strictly opt-in, privacy-first anonymous usage-habit telemetry service.
///
/// Design principles:
/// 1. Default OFF (`optIn == false`): nothing is recorded, queued, or uploaded
///    until the user explicitly joins the UX Improvement Program.
/// 2. Unlinked to user identity: uses a locally generated random `anon_*` token
///    (never email, user ID, Apple ID, or hardware IDFA). Turning the program
///    off immediately clears any queued events AND deletes the anonymous token.
/// 3. Batched & offline-resilient: buffers up to 60 events locally, flushes in
///    batches of 25 every 12s / 8 events / app background pause.
class AnalyticsService {
  static const _kAnonClientId = 'tablejo_analytics_anon_id_v1';
  static const _kPendingQueue = 'tablejo_analytics_queue_v1';
  static const int _maxQueueSize = 60;
  static const int _flushBatchThreshold = 8;
  static const int _maxBatchPerRequest = 25;
  static const Duration _flushDebounce = Duration(seconds: 12);

  static final AnalyticsService instance = AnalyticsService._();

  AnalyticsService._();

  bool _enabled = false;
  bool _initialized = false;
  bool _flushing = false;
  String _baseUrl = '';
  String? _clientId;
  http.Client? _httpClient;
  Timer? _flushTimer;
  DateTime? _sessionStartedAt;
  final List<Map<String, dynamic>> _queue = [];

  bool get enabled => _enabled;
  String? get anonymousClientId => _clientId;
  int get pendingCount => _queue.length;

  /// Configures endpoint & optional test HTTP client.
  void configure({
    required String baseUrl,
    http.Client? client,
  }) {
    _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    _httpClient = client;
  }

  /// Loads persisted opt-in state, anonymous token, and any unsent queue.
  Future<void> init({required bool optIn}) async {
    _enabled = optIn;
    _initialized = true;
    final prefs = await SharedPreferences.getInstance();
    if (!_enabled) {
      await _clearLocalState(prefs);
      return;
    }
    _clientId = prefs.getString(_kAnonClientId);
    if (_clientId == null || _clientId!.length < 8) {
      _clientId = _generateAnonymousId();
      await prefs.setString(_kAnonClientId, _clientId!);
    }
    final rawQueue = prefs.getString(_kPendingQueue);
    _queue.clear();
    if (rawQueue != null && rawQueue.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawQueue);
        if (decoded is List) {
          for (final item in decoded.whereType<Map>()) {
            _queue.add(Map<String, dynamic>.from(item));
          }
          if (_queue.length > _maxQueueSize) {
            _queue.removeRange(0, _queue.length - _maxQueueSize);
          }
        }
      } catch (_) {
        _queue.clear();
      }
    }
    _sessionStartedAt = DateTime.now();
  }

  /// Updates opt-in preference. Disabling immediately discards pending events
  /// and wipes the anonymous client ID so future opt-ins cannot be correlated.
  Future<void> setOptIn(bool value) async {
    _enabled = value;
    final prefs = await SharedPreferences.getInstance();
    if (!value) {
      await _clearLocalState(prefs);
      return;
    }
    _clientId ??= prefs.getString(_kAnonClientId);
    if (_clientId == null || _clientId!.length < 8) {
      _clientId = _generateAnonymousId();
      await prefs.setString(_kAnonClientId, _clientId!);
    }
    _sessionStartedAt ??= DateTime.now();
  }

  /// Resets local queue & anonymous token (e.g., on account deletion).
  Future<void> reset() async {
    _enabled = false;
    final prefs = await SharedPreferences.getInstance();
    await _clearLocalState(prefs);
  }

  /// Records a privacy-safe usage event if and only if the user opted in.
  void track(
    String eventName, {
    Map<String, dynamic> properties = const {},
  }) {
    if (!_enabled) return;
    final cleanName = eventName.trim();
    if (cleanName.isEmpty) return;

    final safeProps = _sanitizeProperties(properties);
    _queue.add({
      'eventName': cleanName,
      'properties': safeProps,
      'occurredAt': DateTime.now().toUtc().toIso8601String(),
    });
    if (_queue.length > _maxQueueSize) {
      _queue.removeRange(0, _queue.length - _maxQueueSize);
    }
    unawaited(_persistQueue());

    if (_queue.length >= _flushBatchThreshold) {
      unawaited(flush());
    } else {
      _scheduleFlush();
    }
  }

  /// Call when the app enters foreground.
  void onAppResumed() {
    if (!_enabled) return;
    _sessionStartedAt = DateTime.now();
  }

  /// Call when the app goes to background/inactive: records session duration
  /// and flushes queued events immediately.
  Future<void> onAppPaused({
    String? role,
    String? skin,
  }) async {
    if (!_enabled) return;
    final started = _sessionStartedAt;
    _sessionStartedAt = null;
    if (started != null) {
      final secs = DateTime.now().difference(started).inSeconds;
      if (secs >= 2) {
        track(
          'session_end',
          properties: {
            'duration_sec': secs.clamp(2, 7200),
            'role': ?role,
            'skin': ?skin,
          },
        );
      }
    }
    await flush();
  }

  /// Sends queued anonymous events in batches to `POST /analytics/events`.
  Future<void> flush() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (!_enabled || _flushing || _queue.isEmpty || _baseUrl.isEmpty) return;
    if (!_initialized) return;

    if (_clientId == null || _clientId!.length < 8) {
      final prefs = await SharedPreferences.getInstance();
      _clientId = prefs.getString(_kAnonClientId) ?? _generateAnonymousId();
      await prefs.setString(_kAnonClientId, _clientId!);
    }

    _flushing = true;
    final client = _httpClient ?? http.Client();
    final ownsClient = _httpClient == null;
    try {
      while (_enabled && _queue.isNotEmpty) {
        final takeCount = _queue.length < _maxBatchPerRequest ? _queue.length : _maxBatchPerRequest;
        final batch = List<Map<String, dynamic>>.from(_queue.take(takeCount));
        final uri = Uri.parse('$_baseUrl/analytics/events');
        final res = await client
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'clientId': _clientId,
                'platform': _platformName(),
                'appVersion': AppConfig.appVersion,
                'events': batch,
              }),
            )
            .timeout(const Duration(seconds: 6));

        if (res.statusCode >= 200 && res.statusCode < 300) {
          final removeCount = batch.length <= _queue.length ? batch.length : _queue.length;
          _queue.removeRange(0, removeCount);
          await _persistQueue();
        } else if (res.statusCode == 400) {
          // Drop malformed batch so it doesn't poison the queue forever.
          final removeCount = batch.length <= _queue.length ? batch.length : _queue.length;
          _queue.removeRange(0, removeCount);
          await _persistQueue();
        } else {
          // Rate limit / transient network error: keep queued for next flush.
          break;
        }
      }
    } catch (_) {
      // Strictly best-effort: never disrupt UX.
    } finally {
      _flushing = false;
      if (ownsClient) client.close();
    }
  }

  void _scheduleFlush() {
    if (_baseUrl.isEmpty) return;
    if (_flushTimer != null && _flushTimer!.isActive) return;
    _flushTimer = Timer(_flushDebounce, () {
      _flushTimer = null;
      unawaited(flush());
    });
  }

  Future<void> _persistQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_queue.isEmpty) {
        await prefs.remove(_kPendingQueue);
      } else {
        await prefs.setString(_kPendingQueue, jsonEncode(_queue));
      }
    } catch (_) {}
  }

  Future<void> _clearLocalState(SharedPreferences prefs) async {
    _flushTimer?.cancel();
    _flushTimer = null;
    _sessionStartedAt = null;
    _queue.clear();
    _clientId = null;
    await prefs.remove(_kPendingQueue);
    await prefs.remove(_kAnonClientId);
  }

  static String _generateAnonymousId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(12, (_) => rng.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'anon_$hex';
  }

  static String _platformName() {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      _ => 'ios',
    };
  }

  static Map<String, dynamic> _sanitizeProperties(Map<String, dynamic> raw) {
    final out = <String, dynamic>{};
    for (final entry in raw.entries) {
      final v = entry.value;
      if (v is bool) {
        out[entry.key] = v;
      } else if (v is num && v.isFinite) {
        out[entry.key] = v;
      } else if (v is String) {
        final trimmed = v.trim();
        if (trimmed.isNotEmpty &&
            trimmed.length <= 40 &&
            !trimmed.contains('://') &&
            !trimmed.contains('/') &&
            !trimmed.contains('@')) {
          out[entry.key] = trimmed;
        }
      }
    }
    return out;
  }

  @visibleForTesting
  void resetForTesting() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _enabled = false;
    _initialized = false;
    _flushing = false;
    _baseUrl = '';
    _clientId = null;
    _httpClient = null;
    _sessionStartedAt = null;
    _queue.clear();
  }
}
