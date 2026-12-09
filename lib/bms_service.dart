import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'jk_protocol.dart';

enum LinkState { disconnected, scanning, connecting, connected, demo }

/// Talks to the JK BMS over Bluetooth LE and publishes live [BmsData].
class BmsService extends ChangeNotifier {
  LinkState state = LinkState.disconnected;
  String status = 'Not connected';
  List<ScanResult> found = [];
  BmsData? last;
  late JkParser parser;
  String? savedId;
  void Function(String id)? onSaveDevice;
  void Function(double kmh, double dtSec)? onDemoSpeed;
  double demoRatedAh = 305;

  final _out = StreamController<BmsData>.broadcast();
  Stream<BmsData> get stream => _out.stream;

  BluetoothDevice? _dev;
  BluetoothCharacteristic? _ch;
  StreamSubscription? _notifySub, _connSub, _scanSub;
  Timer? _watchdog, _demoTimer;
  DateTime _lastFrameAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _userDisconnect = false;
  _Demo? _demo;

  BmsService(JkLayout layout) {
    parser = JkParser(layout);
  }

  bool get live => state == LinkState.connected || state == LinkState.demo;

  void _set(LinkState s, String msg) {
    state = s;
    status = msg;
    notifyListeners();
  }

  Future<bool> _permissions() async {
    final r = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
      Permission.notification,
    ].request();
    bool ok(Permission p) => r[p] == null || r[p]!.isGranted || r[p]!.isLimited;
    return ok(Permission.bluetoothScan) && ok(Permission.bluetoothConnect) && ok(Permission.locationWhenInUse);
  }

  Future<void> scan() async {
    if (state == LinkState.scanning || state == LinkState.connecting || live) return;
    if (!await _permissions()) {
      _set(LinkState.disconnected, 'Bluetooth / location permission denied');
      return;
    }
    try {
      if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
        await FlutterBluePlus.turnOn();
      }
    } catch (_) {}
    found = [];
    _set(LinkState.scanning, 'Scanning for JK BMS…');
    await _scanSub?.cancel();
    _scanSub = FlutterBluePlus.scanResults.listen((rs) {
      found = rs.where((r) => r.device.platformName.isNotEmpty).toList()..sort((a, b) => b.rssi.compareTo(a.rssi));
      notifyListeners();
      if (savedId != null && state == LinkState.scanning) {
        for (final r in rs) {
          if (r.device.remoteId.str == savedId) {
            connect(r.device);
            break;
          }
        }
      }
    });
    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
    } catch (e) {
      _set(LinkState.disconnected, 'Scan failed: $e');
      return;
    }
    await Future.delayed(const Duration(seconds: 10));
    if (state == LinkState.scanning) {
      _set(LinkState.disconnected, found.isEmpty ? 'No devices found. Is the BMS awake?' : 'Tap your BMS below');
    }
  }

  Future<void> connect(BluetoothDevice d) async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}
    _userDisconnect = false;
    _dev = d;
    _set(LinkState.connecting, 'Connecting to ${d.platformName}…');
    try {
      await d.connect(timeout: const Duration(seconds: 15), autoConnect: false);
      await _connSub?.cancel();
      _connSub = d.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected && state == LinkState.connected) {
          _set(LinkState.disconnected, 'Disconnected');
          if (!_userDisconnect) {
            Future.delayed(const Duration(seconds: 3), () {
              if (state == LinkState.disconnected && _dev != null) connect(_dev!);
            });
          }
        }
      });
      try {
        await d.requestMtu(247);
      } catch (_) {}
      final services = await d.discoverServices();
      BluetoothCharacteristic? ch;
      for (final s in services) {
        for (final c in s.characteristics) {
          final u = c.uuid.str.toLowerCase();
          if (u == 'ffe1' || u.startsWith('0000ffe1')) ch = c;
        }
      }
      if (ch == null) throw 'FFE1 not found - is this a JK BMS?';
      _ch = ch;
      await ch.setNotifyValue(true);
      await _notifySub?.cancel();
      _notifySub = ch.onValueReceived.listen(_onChunk);
      _set(LinkState.connected, 'Connected · ${d.platformName}');
      savedId = d.remoteId.str;
      onSaveDevice?.call(savedId!);
      await _send(cmdDeviceInfo);
      await Future.delayed(const Duration(milliseconds: 400));
      await _send(cmdCellInfo);
      _watchdog?.cancel();
      _watchdog = Timer.periodic(const Duration(seconds: 5), (_) {
        if (state == LinkState.connected && DateTime.now().difference(_lastFrameAt).inSeconds > 6) {
          _send(cmdCellInfo);
        }
      });
    } catch (e) {
      _set(LinkState.disconnected, 'Connect failed: $e');
    }
  }

  Future<void> _send(int cmd) async {
    final c = _ch;
    if (c == null) return;
    try {
      final noResp = c.properties.writeWithoutResponse && !c.properties.write;
      await c.write(jkCommand(cmd), withoutResponse: noResp);
    } catch (_) {}
  }

  void _onChunk(List<int> chunk) {
    final d = parser.feed(chunk);
    if (d == null) return;
    _lastFrameAt = DateTime.now();
    last = d;
    _out.add(d);
    notifyListeners();
  }

  Future<void> disconnect() async {
    _userDisconnect = true;
    _watchdog?.cancel();
    await _notifySub?.cancel();
    await _connSub?.cancel();
    try {
      await _dev?.disconnect();
    } catch (_) {}
    _set(LinkState.disconnected, 'Disconnected');
  }

  Future<void> forget() async {
    await disconnect();
    savedId = null;
    onSaveDevice?.call('');
  }

  // ---------------- demo mode ----------------

  void startDemo() {
    if (live) return;
    _demo = _Demo();
    _set(LinkState.demo, 'Demo mode (simulated car, 60× speed)');
    _demoTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final d = _demo!.step(6, demoRatedAh, onDemoSpeed);
      last = d;
      _out.add(d);
      notifyListeners();
    });
  }

  void stopDemo() {
    _demoTimer?.cancel();
    _demo = null;
    onDemoSpeed?.call(0, 0);
    _set(LinkState.disconnected, 'Not connected');
  }
}

/// Simulated Mehran EV: drive -> rest -> charge -> rest, 24 cells, one weaker cell.
class _Demo {
  final rnd = math.Random(7);
  double soc = 85, speed = 0, phaseT = 0;
  int phase = 0; // 0 drive, 1 rest, 2 charge, 3 rest
  DateTime clock = DateTime.now();
  final r = List<double>.generate(24, (i) => i == 6 ? 0.0009 : 0.00045 + (i % 5) * 0.00002);
  final off = List<double>.generate(24, (i) => ((i % 7) - 3) * 0.004);

  static const _socPts = [0.0, 0.05, 0.10, 0.20, 0.30, 0.40, 0.50, 0.60, 0.70, 0.80, 0.90, 0.97, 1.0];
  static const _vPts = [2.50, 2.85, 3.00, 3.20, 3.22, 3.25, 3.26, 3.27, 3.30, 3.32, 3.335, 3.36, 3.42];
  static double ocv(double s) {
    s = s.clamp(0.0, 1.0).toDouble();
    for (var i = 1; i < _socPts.length; i++) {
      if (s <= _socPts[i]) {
        final k = (s - _socPts[i - 1]) / (_socPts[i] - _socPts[i - 1]);
        return _vPts[i - 1] + k * (_vPts[i] - _vPts[i - 1]);
      }
    }
    return _vPts.last;
  }

  BmsData step(double dt, double ratedAh, void Function(double, double)? onSpeed) {
    clock = clock.add(Duration(milliseconds: (dt * 1000).round()));
    phaseT += dt;
    double i;
    switch (phase) {
      case 0:
        final target = 38 + 28 * math.sin(phaseT / 300) + rnd.nextDouble() * 8;
        speed += (target - speed) * 0.3;
        if (rnd.nextDouble() < 0.04) speed = math.max(0, speed - 30);
        i = -(4 + speed * 1.4 + speed * speed * 0.012);
        if (rnd.nextDouble() < 0.10) i -= 55; // hill pull / overtake
        if (rnd.nextDouble() < 0.05) i = 22; // regen
        if (soc < 7) {
          phase = 1;
          phaseT = 0;
          speed = 0;
        }
        break;
      case 1:
        speed = 0;
        i = -1.5;
        if (phaseT > 1200) {
          phase = 2;
          phaseT = 0;
        }
        break;
      case 2:
        speed = 0;
        i = soc < 95 ? 90 : math.max(3, 90 * (100 - soc) / 5);
        if (soc >= 99.6) {
          phase = 3;
          phaseT = 0;
        }
        break;
      default:
        speed = 0;
        i = -1.0;
        if (phaseT > 900) {
          phase = 0;
          phaseT = 0;
        }
    }
    onSpeed?.call(speed, dt);
    soc = (soc + i * dt / 3600 / ratedAh * 100).clamp(0.0, 100.0).toDouble();
    final cells = <double>[];
    for (var k = 0; k < 24; k++) {
      final s = (soc / 100 + off[k]).clamp(0.0, 1.0).toDouble();
      var v = ocv(s) + i * r[k] + (i > 0 ? 0.02 : 0);
      if (i > 0 && soc > 97) v += (soc - 97) * 0.012;
      cells.add(double.parse(v.clamp(2.5, 3.6).toStringAsFixed(3)));
    }
    final v = cells.fold<double>(0, (a, b) => a + b);
    final bal = cells.reduce(math.max) > 3.40 ? 0.4 : 0.0;
    return BmsData(
      t: clock,
      cells: cells,
      leadRes: List<double>.generate(24, (k) => 0.06 + (k % 4) * 0.005),
      voltage: v,
      current: i,
      mosTemp: 30 + i.abs() / 25,
      t1: 28 + i.abs() / 40,
      t2: 27.5 + i.abs() / 45,
      balanceCurrent: bal,
      soc: soc.round(),
      remainingAh: soc / 100 * ratedAh,
      nominalAh: ratedAh,
      cycles: 12,
      soh: 100,
      chargeOn: true,
      dischargeOn: true,
      demo: true,
    );
  }
}
