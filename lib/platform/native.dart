import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridge to the Android side (foreground service, alerts, battery settings).
/// Every call is safe to make when the native side is missing (tests, demo).
class Native {
  static const _ch = MethodChannel('ecosafar/native');

  static Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } catch (e) {
      debugPrint('native $method failed: $e');
      return null;
    }
  }

  static Future<void> startService(String title, String text) =>
      _call<bool>('startService', {'title': title, 'text': text});
  static Future<void> updateService(String title, String text) =>
      _call<bool>('updateService', {'title': title, 'text': text});
  static Future<void> stopService() => _call<bool>('stopService');
  static Future<void> setWakeLock(bool on) => _call<bool>('setWakeLock', {'on': on});
  static Future<void> setAutostart(bool on) => _call<bool>('setAutostart', {'on': on});
  static Future<void> alert(int id, String title, String body) =>
      _call<bool>('alert', {'id': id, 'title': title, 'body': body});
  static Future<bool> ignoringBatteryOptimizations() async =>
      (await _call<bool>('isIgnoringBatteryOptimizations')) ?? false;
  static Future<void> requestIgnoreBatteryOptimizations() => _call<bool>('requestIgnoreBatteryOptimizations');
  static Future<bool> openAutostartSettings() async => (await _call<bool>('openAutostartSettings')) ?? false;
  static Future<bool> serviceRunning() async => (await _call<bool>('serviceRunning')) ?? false;
}
