import 'package:permission_handler/permission_handler.dart';

import 'native.dart';

class PermState {
  final bool bluetooth, location, locationAlways, notifications, battery;
  PermState(this.bluetooth, this.location, this.locationAlways, this.notifications, this.battery);
  bool get core => bluetooth && location;
}

/// Runtime permissions the app needs to log in the background.
class Perms {
  static bool _ok(PermissionStatus? s) => s == null || s.isGranted || s.isLimited;

  static Future<PermState> status() async {
    final bs = await Permission.bluetoothScan.status;
    final bc = await Permission.bluetoothConnect.status;
    final loc = await Permission.locationWhenInUse.status;
    final always = await Permission.locationAlways.status;
    final notif = await Permission.notification.status;
    final batt = await Native.ignoringBatteryOptimizations();
    return PermState(_ok(bs) && _ok(bc), _ok(loc), always.isGranted, _ok(notif), batt);
  }

  /// Bluetooth, location (while in use) and notifications.
  static Future<bool> requestCore() async {
    final r = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
      Permission.notification,
    ].request();
    return _ok(r[Permission.bluetoothScan]) && _ok(r[Permission.bluetoothConnect]) && _ok(r[Permission.locationWhenInUse]);
  }

  /// "Allow all the time" so trips are recorded even after the phone restarts.
  static Future<bool> requestAlways() async {
    if (!(await Permission.locationWhenInUse.status).isGranted) {
      await Permission.locationWhenInUse.request();
    }
    final s = await Permission.locationAlways.request();
    return s.isGranted;
  }

  static Future<void> requestBattery() => Native.requestIgnoreBatteryOptimizations();

  static Future<void> appSettings() => openAppSettings();
}
