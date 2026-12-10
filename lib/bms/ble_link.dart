import 'dart:async';

import 'package:flutter/services.dart';

/// A device found while searching.
class BleHit {
  final String mac, name;
  final int rssi;
  final bool jk;
  final DateTime seen;
  BleHit(this.mac, this.name, this.rssi, this.jk) : seen = DateTime.now();

  String get signal => rssi >= -67 ? 'strong signal' : (rssi >= -82 ? 'good signal' : 'weak signal');
}

/// Dart side of EcoSafar's native Bluetooth link (BleLink.kt).
///
/// The Android side owns the connection and keeps it up by itself (also when
/// the app screen is closed). This class only forwards commands and events.
class BleLink {
  static const _m = MethodChannel('ecosafar/ble');
  static const _e = EventChannel('ecosafar/ble/events');

  static Stream<Map<dynamic, dynamic>>? _events;

  /// Native events: {e: state|rx|lost|scan|scanEnd|log, ...}.
  static Stream<Map<dynamic, dynamic>> get events =>
      _events ??= _e.receiveBroadcastStream().map((x) => x as Map<dynamic, dynamic>).asBroadcastStream();

  static Future<Map<dynamic, dynamic>> snapshot() async {
    try {
      return (await _m.invokeMethod<Map<dynamic, dynamic>>('snapshot')) ?? const {};
    } catch (_) {
      return const {};
    }
  }

  static Future<void> setTarget(String? mac, String? name) =>
      _call('setTarget', {'mac': mac, 'name': name});

  static Future<void> connect() => _call('connect');
  static Future<void> reconnect() => _call('reconnect');
  static Future<void> disconnect() => _call('disconnect');

  static Future<bool> write(List<int> frame) async {
    try {
      return await _m.invokeMethod<bool>('write', {'data': Uint8List.fromList(frame)}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Returns an error message to show, or null when the search started.
  static Future<String?> startScan(Duration d) async {
    try {
      return await _m.invokeMethod<String>('startScan', {'ms': d.inMilliseconds});
    } catch (e) {
      return 'Search failed: $e';
    }
  }

  static Future<void> stopScan() => _call('stopScan');

  static Future<bool> adapterOn() async {
    try {
      return await _m.invokeMethod<bool>('adapterOn') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Shows Android's "turn on Bluetooth" prompt.
  static Future<void> requestEnable() => _call('requestEnable');

  static Future<void> _call(String m, [Map<String, dynamic>? a]) async {
    try {
      await _m.invokeMethod(m, a);
    } catch (_) {}
  }
}
