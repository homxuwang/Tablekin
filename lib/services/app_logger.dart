import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

enum AppLogLevel { info, warn, error }

class AppLogEntry {
  final DateTime timestamp;
  final AppLogLevel level;
  final String category;
  final String message;
  final String? detail;

  const AppLogEntry({
    required this.timestamp,
    required this.level,
    required this.category,
    required this.message,
    this.detail,
  });

  String get levelLabel => switch (level) {
        AppLogLevel.info => 'INFO',
        AppLogLevel.warn => 'WARN',
        AppLogLevel.error => 'ERROR',
      };

  Map<String, dynamic> toJson() => {
        'ts': timestamp.millisecondsSinceEpoch,
        'lvl': level.name,
        'cat': category,
        'msg': message,
        if (detail != null && detail!.isNotEmpty) 'dtl': detail,
      };

  factory AppLogEntry.fromJson(Map<String, dynamic> json) {
    final rawLevel = (json['lvl'] ?? 'info').toString();
    final level = AppLogLevel.values.firstWhere(
      (l) => l.name == rawLevel,
      orElse: () => AppLogLevel.info,
    );
    return AppLogEntry(
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        (json['ts'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      ),
      level: level,
      category: (json['cat'] ?? 'app').toString(),
      message: (json['msg'] ?? '').toString(),
      detail: json['dtl']?.toString(),
    );
  }

  String formatLine() {
    final t = timestamp.toLocal();
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    final ss = t.second.toString().padLeft(2, '0');
    final mo = t.month.toString().padLeft(2, '0');
    final dd = t.day.toString().padLeft(2, '0');
    final base = '[$mo-$dd $hh:$mm:$ss] [$levelLabel] [$category] $message';
    if (detail == null || detail!.isEmpty) return base;
    return '$base | $detail';
  }
}

/// Privacy-first diagnostic logger with automatic PII / credential redaction.
///
/// Full logs (info/warn/error) stay in a bounded local ring buffer (max 200).
/// When [autoReportErrors] is enabled and a cloud endpoint is configured, only
/// redacted, anonymous `error` / `warn` summaries (with NO user ID, email, or
/// auth header) are sent to `/diagnostics/errors` for 30-day troubleshooting.
class AppLogger extends ChangeNotifier {
  static const _kLogsKey = 'tablejo_diag_logs_v1';
  static const _kEnabledKey = 'tablejo_diag_logging_enabled';
  static const _kAutoReportKey = 'tablejo_diag_auto_report_errors';
  static const String appVersionLabel = '1.0.0+3';
  static const int _maxEntries = 200;
  static const int _maxFieldChars = 320;

  static final AppLogger instance = AppLogger._();

  AppLogger._();

  bool _enabled = true;
  bool _autoReportErrors = true;
  bool _initialized = false;
  bool _persistQueued = false;
  bool _uploadQueued = false;
  DateTime? _lastUploadAt;
  String _remoteBaseUrl = '';
  String Function()? _modeResolver;
  http.Client? _uploadClient;
  final List<AppLogEntry> _entries = [];
  final List<AppLogEntry> _pendingUploads = [];

  bool get enabled => _enabled;
  bool get autoReportErrors => _autoReportErrors;
  List<AppLogEntry> get entries => List.unmodifiable(_entries);
  int get count => _entries.length;
  int get errorCount => _entries.where((e) => e.level == AppLogLevel.error).length;

  void configureRemoteUpload({
    required String baseUrl,
    String Function()? modeResolver,
    http.Client? client,
  }) {
    _remoteBaseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    _modeResolver = modeResolver;
    _uploadClient = client;
  }

  static final RegExp _bearerRe = RegExp(r'Bearer\s+[A-Za-z0-9\-_\.=]+', caseSensitive: false);
  static final RegExp _jwtRe = RegExp(r'eyJ[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+');
  static final RegExp _emailRe = RegExp(r'\b([A-Za-z0-9._%+-]{1,64})@([A-Za-z0-9.-]+\.[A-Za-z]{2,})\b');
  static final RegExp _secretKvRe = RegExp(
    r'("(?:password|token|idToken|identityToken|secret|authorization)"\s*:\s*")([^"]*)(")',
    caseSensitive: false,
  );
  static final RegExp _queryTokenRe = RegExp(r'([?&](?:token|sig|signature|key)=)([^&\s]+)', caseSensitive: false);

  /// Redacts emails, JWTs, bearer headers, passwords, and signed URL tokens.
  static String sanitize(String input) {
    var out = input.trim();
    if (out.isEmpty) return '';
    out = out.replaceAll(_bearerRe, 'Bearer [REDACTED]');
    out = out.replaceAll(_jwtRe, '[JWT_REDACTED]');
    out = out.replaceAllMapped(_secretKvRe, (m) => '${m[1]}[REDACTED]${m[3]}');
    out = out.replaceAllMapped(_queryTokenRe, (m) => '${m[1]}[REDACTED]');
    out = out.replaceAllMapped(_emailRe, (m) {
      final local = m[1] ?? '';
      final prefix = local.isNotEmpty ? local.substring(0, 1) : '*';
      return '$prefix***@***';
    });
    if (out.length > _maxFieldChars) {
      out = '${out.substring(0, _maxFieldChars)}…';
    }
    return out;
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_kEnabledKey) ?? true;
      _autoReportErrors = prefs.getBool(_kAutoReportKey) ?? true;
      final raw = prefs.getString(_kLogsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _entries
            ..clear()
            ..addAll(
              decoded
                  .whereType<Map>()
                  .map((e) => AppLogEntry.fromJson(Map<String, dynamic>.from(e))),
            );
          while (_entries.length > _maxEntries) {
            _entries.removeAt(0);
          }
        }
      }
    } catch (_) {
      // Ignore corrupt persisted logs safely.
    }
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kEnabledKey, value);
    } catch (_) {}
    if (value) {
      info('app', '已开启本地诊断日志记录');
    }
    notifyListeners();
  }

  Future<void> setAutoReportErrors(bool value) async {
    if (_autoReportErrors == value) return;
    _autoReportErrors = value;
    if (!value) {
      _pendingUploads.clear();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kAutoReportKey, value);
    } catch (_) {}
    notifyListeners();
  }

  void info(String category, String message, {String? detail}) {
    _record(AppLogLevel.info, category, message, detail: detail);
  }

  void warn(String category, String message, {String? detail}) {
    _record(AppLogLevel.warn, category, message, detail: detail);
  }

  void error(String category, String message, {Object? error, String? detail}) {
    final combinedDetail = [
      if (detail != null && detail.trim().isNotEmpty) detail.trim(),
      if (error != null) error.toString().split('\n').first.trim(),
    ].join(' · ');
    _record(
      AppLogLevel.error,
      category,
      message,
      detail: combinedDetail.isEmpty ? null : combinedDetail,
    );
  }

  void _record(AppLogLevel level, String category, String message, {String? detail}) {
    if (!_enabled) return;
    final cleanMsg = sanitize(message);
    if (cleanMsg.isEmpty) return;
    final cleanDetail = detail != null ? sanitize(detail) : null;
    final entry = AppLogEntry(
      timestamp: DateTime.now(),
      level: level,
      category: category,
      message: cleanMsg,
      detail: (cleanDetail != null && cleanDetail.isNotEmpty) ? cleanDetail : null,
    );
    _entries.add(entry);
    while (_entries.length > _maxEntries) {
      _entries.removeAt(0);
    }
    _schedulePersist();
    if (_autoReportErrors &&
        _remoteBaseUrl.isNotEmpty &&
        (level == AppLogLevel.error || level == AppLogLevel.warn)) {
      _enqueueAnonymousUpload(entry);
    }
    notifyListeners();
  }

  void _enqueueAnonymousUpload(AppLogEntry entry) {
    _pendingUploads.add(entry);
    while (_pendingUploads.length > 10) {
      _pendingUploads.removeAt(0);
    }
    if (_uploadQueued) return;
    final last = _lastUploadAt;
    if (last != null && DateTime.now().difference(last) < const Duration(seconds: 5)) {
      return;
    }
    _uploadQueued = true;
    scheduleMicrotask(() {
      _uploadQueued = false;
      unawaited(_flushAnonymousUploads());
    });
  }

  Future<void> _flushAnonymousUploads() async {
    if (!_enabled || !_autoReportErrors || _remoteBaseUrl.isEmpty || _pendingUploads.isEmpty) {
      _pendingUploads.clear();
      return;
    }
    final batch = List<AppLogEntry>.from(_pendingUploads.take(10));
    _pendingUploads.clear();
    _lastUploadAt = DateTime.now();

    final uri = Uri.parse('$_remoteBaseUrl/diagnostics/errors');
    final mode = _modeResolver?.call() ?? 'unknown';
    final payload = jsonEncode({
      'platform': defaultTargetPlatform.name,
      'appVersion': appVersionLabel,
      'mode': mode,
      'entries': batch
          .map(
            (e) => {
              'level': e.level.name,
              'category': e.category,
              'message': e.message,
              if (e.detail != null) 'detail': e.detail,
            },
          )
          .toList(),
    });

    final client = _uploadClient ?? http.Client();
    final ownsClient = _uploadClient == null;
    try {
      await client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: payload,
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      // Never log upload failures back into AppLogger to avoid feedback loops.
    } finally {
      if (ownsClient) {
        try {
          client.close();
        } catch (_) {}
      }
    }
  }

  Future<void> clear() async {
    _persistQueued = false;
    _entries.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kLogsKey);
    } catch (_) {}
    notifyListeners();
  }

  /// Exports sanitized diagnostic report for user-initiated copy or share.
  String exportReport({
    required String modeLabel,
    required bool cacheEnabled,
    required int cachedEntries,
  }) {
    final buf = StringBuffer()
      ..writeln('=== 一桌人 Tablejo 诊断日志（已自动脱敏）===')
      ..writeln('导出时间: ${DateTime.now().toLocal().toIso8601String()}')
      ..writeln('运行平台: ${defaultTargetPlatform.name}')
      ..writeln('运行模式: $modeLabel')
      ..writeln('智能缓存: ${cacheEnabled ? '开启（已缓存 $cachedEntries 项）' : '关闭'}')
      ..writeln('日志条数: ${_entries.length}')
      ..writeln('------------------------------------------');
    if (_entries.isEmpty) {
      buf.writeln('（暂无日志记录）');
    } else {
      for (final entry in _entries.reversed) {
        buf.writeln(entry.formatLine());
      }
    }
    return buf.toString();
  }

  void _schedulePersist() {
    if (_persistQueued) return;
    _persistQueued = true;
    scheduleMicrotask(() {
      _persistQueued = false;
      unawaited(_persistNow());
    });
  }

  Future<void> _persistNow() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kLogsKey,
        jsonEncode(_entries.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  @visibleForTesting
  void resetForTest() {
    _persistQueued = false;
    _uploadQueued = false;
    _lastUploadAt = null;
    _remoteBaseUrl = '';
    _modeResolver = null;
    _uploadClient = null;
    _entries.clear();
    _pendingUploads.clear();
    _enabled = true;
    _autoReportErrors = true;
    _initialized = false;
  }
}
