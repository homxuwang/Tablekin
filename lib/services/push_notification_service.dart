import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'kitchen_backend.dart';

enum PushPermissionStatus {
  authorized,
  provisional,
  denied,
  notDetermined,
  unsupported;

  bool get isGranted => this == authorized || this == provisional;
}

/// Bridges native iOS APNs registration (`com.tablejo.tablejo/push`) with
/// Tablejo's backend `/api/push-tokens` endpoint.
class PushNotificationService extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel('com.tablejo.tablejo/push');

  PushNotificationService._() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static final PushNotificationService instance = PushNotificationService._();

  PushPermissionStatus _status = PushPermissionStatus.notDetermined;
  String? _deviceToken;
  String _environment = kReleaseMode ? 'production' : 'sandbox';
  KitchenBackend? _boundBackend;
  bool _syncEnabled = true;

  PushPermissionStatus get status => _status;
  String? get deviceToken => _deviceToken;
  bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onToken' && call.arguments is Map) {
      final map = Map<String, dynamic>.from(call.arguments as Map);
      final token = (map['token'] ?? '').toString().trim();
      final env = (map['environment'] ?? _environment).toString().trim();
      if (token.isNotEmpty) {
        _deviceToken = token;
        _environment = env.isNotEmpty ? env : _environment;
        notifyListeners();
        await _uploadTokenIfReady();
      }
    }
    return null;
  }

  void bindBackend(KitchenBackend backend, {required bool syncEnabled}) {
    _boundBackend = backend;
    _syncEnabled = syncEnabled;
    if (syncEnabled && backend.isCloud && backend.currentUser != null) {
      syncIfAuthorized();
    }
  }

  Future<PushPermissionStatus> refreshStatus() async {
    if (!isSupported) {
      _status = PushPermissionStatus.unsupported;
      return _status;
    }
    try {
      final raw = await _channel.invokeMethod<String>('getPermissionStatus');
      _status = _parseStatus(raw);
      notifyListeners();
    } catch (_) {
      // Safe fallback in headless tests / non-iOS hosts
    }
    return _status;
  }

  Future<PushPermissionStatus> requestPermissionAndRegister() async {
    if (!isSupported) {
      _status = PushPermissionStatus.unsupported;
      return _status;
    }
    try {
      final raw = await _channel.invokeMethod<String>('requestPermissionAndRegister');
      _status = _parseStatus(raw);
      notifyListeners();
      if (_status.isGranted) {
        await _uploadTokenIfReady();
      }
    } catch (_) {}
    return _status;
  }

  Future<void> syncIfAuthorized() async {
    if (!isSupported) return;
    try {
      final raw = await _channel.invokeMethod<String>('syncRegistrationIfAuthorized');
      _status = _parseStatus(raw);
      notifyListeners();
      if (_status.isGranted) {
        await _uploadTokenIfReady();
      }
    } catch (_) {}
  }

  Future<void> openSystemSettings() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('openSystemSettings');
    } catch (_) {}
  }

  Future<void> _uploadTokenIfReady() async {
    final backend = _boundBackend;
    final token = _deviceToken;
    if (!_syncEnabled || backend == null || !backend.isCloud || backend.currentUser == null) {
      return;
    }
    if (token == null || token.isEmpty) return;
    try {
      await backend.registerPushToken(
        token,
        platform: 'ios',
        environment: _environment,
      );
    } catch (_) {
      // Best-effort sync; retry on next launch/foreground.
    }
  }

  Future<void> unregisterCurrentDevice(KitchenBackend backend) async {
    if (!backend.isCloud || backend.currentUser == null) return;
    try {
      await backend.unregisterPushToken(token: _deviceToken);
    } catch (_) {}
  }

  PushPermissionStatus _parseStatus(String? raw) {
    return switch (raw) {
      'authorized' => PushPermissionStatus.authorized,
      'provisional' => PushPermissionStatus.provisional,
      'denied' => PushPermissionStatus.denied,
      'notDetermined' => PushPermissionStatus.notDetermined,
      _ => PushPermissionStatus.unsupported,
    };
  }
}
