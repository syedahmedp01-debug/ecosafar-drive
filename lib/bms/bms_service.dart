import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../data/config.dart';
import 'ble_link.dart';
import 'jk_protocol.dart';

enum LinkState { idle, scanning, connecting, connected, demo }

/// JK BMS session on top of EcoSafar's native Bluetooth link (BleLink.kt).
///
/// The Android side keeps the connection up by itself, also with the screen
/// closed, and handles both JK module types (one FFE1 channel, or the newer
/// pair of FFE1 channels: write-only + notify). This class speaks the JK
/// protocol: asks for device info and live data whenever the link opens,
/// rebuilds 300-byte frames, decodes them and writes settings.
class BmsService extends ChangeNotifier {
  final AppConfig cfg;
  BmsService(this.cfg);

  LinkState state = LinkState.idle;
  String status = 'Not connected';
  String nativeState = 'idle';
  bool scanning = false;
  bool dualChannel = false;
  final List<String> log = [];
  List<BleHit> found = [];
  BmsData? last;
  JkDeviceInfo? info;
  JkSettings? settings;
  Uint8List? lastFrame, lastSettingsFrame;
  DateTime? lastFrameAt, connectedAt;
  JkLayout? _detected;
  int framesOk = 0;
  bool _countWarned = false;

  final _data = StreamController<BmsData>.broadcast();
  final _events = StreamController<String>.broadcast();
  Stream<BmsData> get stream => _data.stream;
  Stream<String> get events => _events.stream;

  StreamSubscription? _sub;
  Timer? _watchdog, _demoTimer, _scanTimer;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
  Completer<int>? _ack;
  Completer<void>? _settingsWait;
  _Demo? _demo;
  int _session = 0;

  late final JkAssembler _asm = JkAssembler(onFrame: _onFrame, onAck: (s) {
    final a = _ack;
    if (a != null && !a.isCompleted) a.complete(s);
  });

  bool get live => state == LinkState.connected || state == LinkState.demo;
  bool get streaming => live && lastFrameAt != null && DateTime.now().difference(lastFrameAt!).inSeconds < 15;
  String get deviceName => cfg.bmsName.isNotEmpty ? cfg.bmsName : (info?.model ?? 'JK BMS');

  JkLayout get layout {
    if (cfg.layout != JkLayout.auto) return cfg.layout;
    return info?.layout ?? _detected ?? JkLayout.auto;
  }

  void _log(String s, {bool stamp = true}) {
    if (stamp) {
      final t = DateTime.now();
      s = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
          '${t.second.toString().padLeft(2, '0')}  $s';
    }
    log.add(s);
    if (log.length > 300) log.removeRange(0, log.length - 300);
    debugPrint('BMS: $s');
  }

  void _set(LinkState s, String msg) {
    state = s;
    status = msg;
    notifyListeners();
  }

  /// Call once at start-up (works without UI). The native side reconnects to
  /// the saved BMS by itself; this only listens and keeps the target in sync.
  /// Starts listening to the native link (safe to call many times).
  void _listen() {
    _sub ??= BleLink.events.listen(_onNative, onError: (e) => _log('link events error: $e'));
  }

  Future<void> init() async {
    _listen();
    final snap = await BleLink.snapshot();
    final nativeMac = (snap['mac'] as String?) ?? '';
    // After an app restart the native side still has its recent log: show it once.
    if (log.isEmpty) {
      final logLines = (snap['log'] as List?)?.cast<String>() ?? const [];
      for (final l in logLines.skip(math.max(0, logLines.length - 40))) {
        _log(l, stamp: false);
      }
    }
    if (cfg.bmsId.isNotEmpty && nativeMac.toUpperCase() != cfg.bmsId.toUpperCase()) {
      await BleLink.setTarget(cfg.bmsId, cfg.bmsName);
    } else if (snap.isNotEmpty) {
      _applyNativeState('${snap['state']}', '${snap['msg']}', snap['dual'] == true);
    }
  }

  void _onNative(Map<dynamic, dynamic> e) {
    switch (e['e']) {
      case 'rx':
        final data = e['d'];
        if (state != LinkState.demo && data is Uint8List) _asm.feed(data);
        break;
      case 'state':
        _applyNativeState('${e['state']}', '${e['msg']}', e['dual'] == true);
        break;
      case 'lost':
        _log('link lost');
        _watchdog?.cancel();
        _events.add('bms_disconnected');
        break;
      case 'scan':
        _onScanHit(BleHit('${e['mac']}', '${e['name'] ?? ''}', (e['rssi'] as num?)?.toInt() ?? -100, e['jk'] == true));
        break;
      case 'scanEnd':
        _scanDone(e['err'] as String?);
        break;
      case 'log':
        _log('${e['m']}', stamp: false);
        break;
    }
  }

  void _applyNativeState(String s, String msg, bool dual) {
    final was = nativeState;
    nativeState = s;
    dualChannel = dual;
    if (state == LinkState.demo) {
      if (s == 'ready') {
        _log('real BMS connected, demo stopped');
        stopDemo(reconnect: false);
      } else {
        return;
      }
    }
    switch (s) {
      case 'ready':
        // also when the app's own state had drifted (e.g. it was told "connecting" while the link
        // stayed up): ask for the device info and settings again
        final fresh = was != 'ready' || state != LinkState.connected;
        _set(LinkState.connected, msg);
        if (fresh) unawaited(_onReady());
        break;
      case 'connecting':
      case 'discovering':
      case 'waiting':
        _set(LinkState.connecting, msg);
        break;
      default:
        _set(LinkState.idle, msg);
    }
  }

  Future<void> _onReady() async {
    final session = ++_session;
    connectedAt = DateTime.now();
    _asm.reset();
    _events.add('bms_connected');
    await Future.delayed(const Duration(milliseconds: 250));
    if (session != _session || nativeState != 'ready') return;
    await _send(jkCommand(kCmdDeviceInfo));
    await Future.delayed(const Duration(milliseconds: 700));
    if (session != _session || nativeState != 'ready') return;
    await _send(jkCommand(kCmdCellInfo));
    _startWatchdog(session);
  }

  // ---------------- scanning ----------------

  Future<String?> scan() async {
    _listen();
    if (state == LinkState.demo) return 'Stop the demo first';
    if (!await BleLink.adapterOn()) {
      await BleLink.requestEnable();
      return 'Turn on Bluetooth, then search again';
    }
    found = [];
    _seenOrder.clear();
    final err = await BleLink.startScan(const Duration(seconds: 12));
    if (err != null) {
      _log('search: $err');
      notifyListeners();
      return err;
    }
    scanning = true;
    notifyListeners();
    _scanTimer?.cancel();
    _scanTimer = Timer(const Duration(seconds: 14), () => _scanDone(null));
    return null;
  }

  final Map<String, int> _seenOrder = {};

  void _onScanHit(BleHit h) {
    if (!scanning) return;
    final i = found.indexWhere((x) => x.mac == h.mac);
    if (i >= 0) {
      final old = found[i];
      final name = h.name.isEmpty ? old.name : h.name;
      final jk = old.jk || h.jk;
      final changed = name != old.name || jk != old.jk || old.signal != h.signal;
      found[i] = BleHit(h.mac, name, h.rssi, jk);
      if (!changed) return; // only the signal number moved: no need to redraw
    } else {
      _seenOrder.putIfAbsent(h.mac, () => _seenOrder.length);
      found.add(h);
    }
    // JK-looking devices first, then named ones, otherwise in the order found (no jumping around)
    found.sort((a, b) {
      final ja = a.jk ? 1 : 0, jb = b.jk ? 1 : 0;
      if (ja != jb) return jb - ja;
      final na = a.name.isNotEmpty ? 1 : 0, nb = b.name.isNotEmpty ? 1 : 0;
      if (na != nb) return nb - na;
      return (_seenOrder[a.mac] ?? 0).compareTo(_seenOrder[b.mac] ?? 0);
    });
    notifyListeners();
  }

  void _scanDone(String? err) {
    _scanTimer?.cancel();
    if (!scanning) return;
    scanning = false;
    if (err != null) _log('search ended: $err');
    notifyListeners();
  }

  Future<void> stopScan() async {
    await BleLink.stopScan();
    _scanDone(null);
  }

  static bool _looksJk(String n) {
    final u = n.toUpperCase();
    return u.startsWith('JK') || u.contains('BMS');
  }

  bool looksJk(String n) => _looksJk(n);

  /// Uses this BMS from now on. One step: the app's own Bluetooth link connects to it (no Android
  /// pairing, no second dialog). Picking the BMS that is already connected just reads its device
  /// info and settings again.
  Future<void> pick(BleHit d) async {
    _listen();
    await stopScan();
    found = []; // the list was for choosing; the status line takes over
    final same = d.mac.toUpperCase() == cfg.bmsId.toUpperCase();
    cfg.bmsId = d.mac;
    cfg.bmsName = d.name;
    await cfg.save();
    if (!same) {
      info = null;
      settings = null;
      lastSettingsFrame = null;
      _detected = null;
      last = null;
    }
    _log('selected ${d.name.isEmpty ? d.mac : d.name}');
    if (!same) _set(LinkState.connecting, 'Connecting to ${d.name.isEmpty ? 'BMS' : d.name}…');
    await BleLink.setTarget(d.mac, d.name);
    // the same BMS may already be connected: then no new "ready" comes from Android
    if (same) await _syncNative(refresh: true);
  }

  /// A second phone of the same car learns the car's BMS from the EcoSafar cloud, so it connects
  /// by itself whenever it is next to the car. Never replaces a BMS chosen on this phone.
  Future<void> adopt(String mac, String name) async {
    final m = mac.trim().toUpperCase();
    if (cfg.bmsId.isNotEmpty || !RegExp(r'^([0-9A-F]{2}:){5}[0-9A-F]{2}$').hasMatch(m)) return;
    _listen();
    cfg.bmsId = m;
    cfg.bmsName = name;
    await cfg.save();
    _log('BMS of this car (from its other phone): ${name.isEmpty ? m : name}');
    await BleLink.setTarget(m, name);
  }

  /// Takes the real link state from the Android side (it may differ from what this side last
  /// heard). With [refresh], a link that is already up reads device info and settings again.
  Future<void> _syncNative({bool refresh = false}) async {
    final snap = await BleLink.snapshot();
    if (snap.isEmpty || state == LinkState.demo) return;
    final s = '${snap['state']}';
    final wasConnected = state == LinkState.connected && nativeState == 'ready';
    _applyNativeState(s, '${snap['msg']}', snap['dual'] == true);
    if (s == 'ready' && wasConnected && refresh) unawaited(_onReady());
  }

  // ---------------- connection ----------------

  void _startWatchdog(int session) {
    _watchdog?.cancel();
    var ticks = 0;
    _watchdog = Timer.periodic(const Duration(seconds: 5), (_) {
      if (session != _session || state != LinkState.connected) return;
      ticks++;
      final age = lastFrameAt == null ? 999 : DateTime.now().difference(lastFrameAt!).inSeconds;
      if (age > 6) {
        if (info == null && ticks % 3 == 1) unawaited(_send(jkCommand(kCmdDeviceInfo)));
        unawaited(_send(jkCommand(kCmdCellInfo)));
      } else {
        // data flows but the model or the settings never arrived: ask again (every 15 s)
        if (info == null && ticks % 3 == 1) unawaited(_send(jkCommand(kCmdDeviceInfo)));
        if (settings == null && lastSettingsFrame == null && ticks % 3 == 2) unawaited(_send(jkCommand(kCmdCellInfo)));
      }
      if (age > 45 && ticks > 9) {
        _log('no data for ${age > 900 ? 'a while' : '${age}s'}, reconnecting');
        ticks = 0;
        unawaited(BleLink.reconnect());
      }
    });
  }

  Future<void> disconnect() async {
    _session++;
    _watchdog?.cancel();
    await BleLink.disconnect();
    _set(LinkState.idle, 'Disconnected');
  }

  Future<void> reconnect() async {
    if (cfg.bmsId.isEmpty) return;
    await BleLink.setTarget(cfg.bmsId, cfg.bmsName);
    await BleLink.reconnect();
    await _syncNative();
  }

  Future<void> forget() async {
    _session++;
    _watchdog?.cancel();
    await BleLink.setTarget(null, null);
    cfg.bmsId = '';
    cfg.bmsName = '';
    await cfg.save();
    info = null;
    settings = null;
    last = null;
    _set(LinkState.idle, 'No BMS selected');
  }

  Future<bool> _send(List<int> frame) async {
    final ok = await BleLink.write(frame);
    if (!ok) _log('command not sent (no link)');
    return ok;
  }

  // ---------------- frames ----------------

  void _onFrame(Uint8List f) {
    lastFrame = f;
    lastFrameAt = DateTime.now();
    framesOk++;
    switch (f[4]) {
      case 0x03:
        info = JkDeviceInfo.parse(f);
        _log('device ${info!.model} hw ${info!.hardware} sw ${info!.software} → ${info!.layout.name}');
        if (lastSettingsFrame != null) settings = JkSettings.parse(lastSettingsFrame!, layout);
        notifyListeners();
        break;
      case 0x01:
        lastSettingsFrame = f;
        if (layout != JkLayout.auto) {
          settings = JkSettings.parse(f, layout);
          final w = _settingsWait;
          if (w != null && !w.isCompleted) w.complete();
          notifyListeners();
        }
        break;
      case 0x02:
        final cells = settings?.cellCount;
        // The cell count from the BMS settings is only a hint: if it does not
        // match the cells that actually report, use the cells that report.
        BmsData? dec(JkLayout l) {
          final r = decodeCellInfo(f, l, cellCount: cells);
          if (r != null || cells == null) return r;
          final r2 = decodeCellInfo(f, l);
          if (r2 != null && !_countWarned) {
            _countWarned = true;
            _log('BMS settings say $cells cells but ${r2.cells.length} cells report. Check "Cell count" in the BMS.');
          }
          return r2;
        }
        BmsData? d;
        if (layout != JkLayout.auto) {
          d = dec(layout);
        } else {
          for (final l in [JkLayout.s32, JkLayout.s24]) {
            d = dec(l);
            if (d != null) {
              _detected = l;
              if (lastSettingsFrame != null) settings = JkSettings.parse(lastSettingsFrame!, l);
              break;
            }
          }
        }
        if (d == null) {
          _log('cell frame did not decode (layout ${layout.name})');
          return;
        }
        last = d;
        _data.add(d);
        if (framesOk % 20 == 1) {
          // one line every ~20 s: lets support (and the test bench) see data is flowing
          debugPrint('BMS: live frames=$framesOk V=${d.voltage.toStringAsFixed(2)} '
              'I=${d.current.toStringAsFixed(1)} soc=${d.soc} cells=${d.cells.length}');
        }
        final now = DateTime.now();
        if (now.difference(_lastNotify).inMilliseconds > 450) {
          _lastNotify = now;
          notifyListeners();
        }
        break;
      default:
        break;
    }
  }

  /// Asks the BMS to send its settings again.
  Future<void> refreshSettings() async {
    if (state != LinkState.connected) return;
    await _send(jkCommand(kCmdCellInfo));
  }

  // ---------------- writing settings ----------------

  Future<String?> _write(int reg, int value, int len, {required bool Function() verify}) async {
    if (state != LinkState.connected) return 'BMS is not connected';
    _ack = Completer<int>();
    _log('write reg 0x${reg.toRadixString(16)} = $value (len $len)');
    if (!await _send(jkCommand(reg, value: value & 0xFFFFFFFF, length: len))) return 'Could not send to the BMS';
    int? ack;
    try {
      ack = await _ack!.future.timeout(const Duration(seconds: 3));
    } catch (_) {}
    if (ack == 0) return 'The BMS rejected this value';
    _settingsWait = Completer<void>();
    await Future.delayed(const Duration(milliseconds: 400));
    await _send(jkCommand(kCmdCellInfo));
    try {
      await _settingsWait!.future.timeout(const Duration(seconds: 6));
    } catch (_) {
      return ack == 1 ? null : 'No confirmation from the BMS. Check the value in the JK app.';
    }
    return verify() ? null : 'The BMS kept its old value';
  }

  Future<String?> writeParam(JkParam p, double value) async {
    final l = layout;
    if (l == JkLayout.auto) return 'BMS model not identified yet. Wait a few seconds.';
    final reg = p.reg(l);
    if (reg == 0 || p.readOnly) return 'This setting cannot be changed on this BMS';
    final raw = (value * p.scale).round();
    final err = await _write(reg, raw, p.writeLen, verify: () {
      final now = settings?.values[p.key];
      return now != null && (now - value).abs() <= 1.0 / p.scale + 1e-9;
    });
    _events.add('setting:${p.key}=${value.toStringAsFixed(p.decimals)}${err == null ? '' : ' (failed)'}');
    _log('setting ${p.key} = ${value.toStringAsFixed(p.decimals)}: ${err ?? 'OK, read back from the BMS'}');
    return err;
  }

  Future<String?> writeSwitch(JkSwitch s, bool on) async {
    final l = layout;
    if (l == JkLayout.auto) return 'BMS model not identified yet. Wait a few seconds.';
    final reg = s.reg(l);
    if (reg == 0) return 'Not available on this BMS';
    final err = await _write(reg, on ? 1 : 0, 4, verify: () => settings?.switches[s.key] == on);
    _events.add('switch:${s.key}=${on ? 'on' : 'off'}${err == null ? '' : ' (failed)'}');
    _log('switch ${s.key} = ${on ? 'on' : 'off'}: ${err ?? 'OK, read back from the BMS'}');
    return err;
  }

  // ---------------- demo ----------------

  /// Demo speed: one real second = [kDemoSpeed] simulated seconds.
  static const double kDemoSpeed = 20;

  void startDemo(double ratedAh, int cells) {
    if (state == LinkState.connected) return;
    _demo = _Demo(cells, ratedAh);
    info = JkDeviceInfo(
        model: 'JK-DEMO24S',
        hardware: '15A',
        software: '15.38',
        name: 'Demo',
        serial: '0000',
        mfgDate: '',
        uptimeS: 0,
        powerOnCount: 1);
    _set(LinkState.demo, 'Demo: simulated car at ${kDemoSpeed.round()}× speed');
    _log('demo started');
    _demoTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final d = _demo!.step(kDemoSpeed / 10, onDemoSpeed);
      last = d;
      lastFrameAt = DateTime.now();
      _data.add(d);
      final now = DateTime.now();
      if (now.difference(_lastNotify).inMilliseconds > 900) {
        _lastNotify = now;
        notifyListeners();
      }
    });
  }

  void Function(double kmh, double dtSec)? onDemoSpeed;

  void stopDemo({bool reconnect = true}) {
    _demoTimer?.cancel();
    _demo = null;
    last = null;
    info = null;
    lastFrameAt = null;
    onDemoSpeed?.call(0, 0);
    state = LinkState.idle;
    _applyNativeState(nativeState, nativeState == 'ready' ? 'Connected' : 'Not connected', dualChannel);
    if (reconnect && cfg.bmsId.isNotEmpty) unawaited(BleLink.connect());
    notifyListeners();
    _events.add('demo_stopped');
  }
}

/// Simulated Mehran EV for demonstrations: drive → rest → charge → rest.
class _Demo {
  final int n;
  final double ratedAh;
  final rnd = math.Random(7);
  double soc = 62, speed = 0, phaseT = 0;
  int phase = 0;
  DateTime clock = DateTime.now();
  late final List<double> r = List.generate(n, (i) => i == 6 ? 0.00085 : 0.00042 + (i % 5) * 0.00002);
  late final List<double> off = List.generate(n, (i) => ((i % 7) - 3) * 0.004);
  _Demo(this.n, this.ratedAh);

  static const _s = [0.0, 0.05, 0.10, 0.20, 0.30, 0.40, 0.50, 0.60, 0.70, 0.80, 0.90, 0.97, 1.0];
  static const _v = [2.50, 2.85, 3.00, 3.20, 3.22, 3.25, 3.26, 3.27, 3.30, 3.32, 3.335, 3.36, 3.42];
  static double ocv(double s) {
    s = s.clamp(0.0, 1.0).toDouble();
    for (var i = 1; i < _s.length; i++) {
      if (s <= _s[i]) return _v[i - 1] + (s - _s[i - 1]) / (_s[i] - _s[i - 1]) * (_v[i] - _v[i - 1]);
    }
    return _v.last;
  }

  BmsData step(double dt, void Function(double, double)? onSpeed) {
    clock = clock.add(Duration(milliseconds: (dt * 1000).round()));
    phaseT += dt;
    double i;
    switch (phase) {
      case 0:
        final target = 40 + 30 * math.sin(phaseT / 320) + rnd.nextDouble() * 8;
        speed += (target - speed) * 0.3;
        if (rnd.nextDouble() < 0.04) speed = math.max(0, speed - 30);
        i = -(5 + speed * 1.35 + speed * speed * 0.012);
        if (rnd.nextDouble() < 0.10) i -= 55;
        if (rnd.nextDouble() < 0.05) i = 24;
        if (soc < 18) {
          phase = 1;
          phaseT = 0;
          speed = 0;
        }
        break;
      case 1:
        speed = 0;
        i = -1.2;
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
        i = -0.8;
        if (phaseT > 900) {
          phase = 0;
          phaseT = 0;
        }
    }
    onSpeed?.call(speed, dt);
    soc = (soc + i * dt / 3600 / ratedAh * 100).clamp(0.0, 100.0).toDouble();
    final cells = <double>[];
    for (var k = 0; k < n; k++) {
      final s = (soc / 100 + off[k]).clamp(0.0, 1.0).toDouble();
      var v = ocv(s) + i * r[k] + (i > 0 ? 0.02 : 0);
      if (i > 0 && soc > 97) v += (soc - 97) * 0.012;
      cells.add(double.parse(v.clamp(2.5, 3.6).toStringAsFixed(3)));
    }
    final v = cells.reduce((a, b) => a + b);
    return BmsData(
      t: clock,
      layout: JkLayout.s32,
      cells: cells,
      wireRes: List.generate(n, (k) => 0.06 + (k % 4) * 0.005),
      voltage: v,
      current: i,
      mosTemp: 30 + i.abs() / 25,
      balanceCurrent: cells.reduce(math.max) > 3.40 ? 0.4 : 0,
      remainingAh: soc / 100 * ratedAh,
      nominalAh: ratedAh,
      cycleAh: 3200,
      temps: [28 + i.abs() / 40, 27.5 + i.abs() / 45],
      soc: soc.round(),
      soh: 100,
      cycles: 12,
      balancing: cells.reduce(math.max) > 3.40 ? 1 : 0,
      alarms: 0,
      runtimeS: 0,
      wireWarnings: 0,
      chargeOn: true,
      dischargeOn: true,
      precharging: false,
      heating: false,
      demo: true,
    );
  }
}
