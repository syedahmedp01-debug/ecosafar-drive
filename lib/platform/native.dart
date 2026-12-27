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

  static Future<bool> startService(String title, String text) async =>
      (await _call<bool>('startService', {'title': title, 'text': text})) ?? false;
  /// [percent] 0-100 while the car charges: the notification shows a bar.
  static Future<void> updateService(String title, String text, {int percent = -1}) =>
      _call<bool>('updateService', {'title': title, 'text': text, 'percent': percent});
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
  static Future<String?> takeCrash() => _call<String>('takeCrash');
  /// True when this phone has a brand "Autostart" screen (Xiaomi, Oppo, Infinix…); Pixel has none.
  static Future<bool> hasAutostartScreen() async => (await _call<bool>('hasAutostartScreen')) ?? false;

  /// True once when the app was started by the phone restarting (not opened by the user).
  static Future<bool> takeBootStart() async => (await _call<bool>('takeBootStart')) ?? false;
  /// Phone settings that decide whether the app may run in the background (PhoneHealth.kt).
  static Future<Map<String, dynamic>> health() async =>
      ((await _call<Map<dynamic, dynamic>>('health')) ?? const {}).cast<String, dynamic>();

  /// Since the app was last alive: Android's record of why it was stopped (PhoneHealth.kt).
  static Future<Map<String, dynamic>> downtime() async =>
      ((await _call<Map<dynamic, dynamic>>('downtime')) ?? const {}).cast<String, dynamic>();

  /// Android's companion-device pairing with the car's BMS (CarCompanion.kt).
  static Future<bool> carSupported() async => (await _call<bool>('carSupported')) ?? false;
  static Future<bool> carPaired(String mac) async => (await _call<bool>('carPaired', {'mac': mac})) ?? false;

  /// Shows Android's "Allow EcoSafar Drive to access <BMS>?" dialog. Returns "ok", "already",
  /// "cancelled", "unsupported", "no_screen", "timeout" or an error text.
  static Future<String> pairCar(String mac, String name) async =>
      (await _call<String>('pairCar', {'mac': mac, 'name': name})) ?? 'error';
  static Future<void> openAppInfo() => _call<bool>('openAppInfo');

  /// "net" when the phone gets internet, "job" from Android's own 15-minute job (NetWatch.kt).
  static Stream<String> get wakes => const EventChannel('ecosafar/wake').receiveBroadcastStream().map((e) => '$e');

  /// The driving display: the screen stays on. [bright] 0..1, or null for the phone's own brightness.
  static Future<void> keepScreenOn(bool on, {double? bright}) => _call<bool>('screen', {'on': on, 'bright': bright ?? -1.0});

  /// The list of apps to send [text] with. False when Android could not show it.
  static Future<bool> share(String text, String title) async => (await _call<bool>('share', {'text': text, 'title': title})) ?? false;

  /// New values for the widget on the home screen (CarWidget.kt). Returns how many widgets there are.
  static Future<int> widget(Map<String, Object?> v) async => (await _call<int>('widget', v)) ?? 0;

  /// Android's question "Add to home screen?". False when the launcher can't do that.
  static Future<bool> addWidget() async => (await _call<bool>('addWidget')) ?? false;

  /// Where a tap on the notification, the widget or a shortcut wants to go (once).
  static Future<String?> takePage() => _call<String>('takePage');

  static Future<String> deviceInfo() async => (await _call<String>('deviceInfo')) ?? 'unknown';
}
