import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../bms/bms_service.dart';
import '../bms/jk_protocol.dart';
import '../data/db.dart';
import '../logic/engine.dart';
import '../platform/native.dart';
import '../sensors/gps_service.dart';

/// Carries out EcoSafar's remote commands (sent from EcoSafar Admin) on the car's BMS: charging
/// and driving power (discharge) on/off, balancer on/off, protection settings.
///
///  * Only the phone that is connected to the car's BMS does them. A phone away from the car
///    leaves them for the phone that is with the car.
///  * Driving power is never switched off while the car moves: the command waits until the car
///    has stood still for 20 s, and the driver is told to park safely.
///  * Every setting is checked against the related limits first, written, then read back from the
///    BMS. The result goes back to EcoSafar and into the car's history.
class RemoteCommands extends ChangeNotifier {
  final Db db;
  final BmsService bms;
  final GpsService gps;
  final Engine engine;
  RemoteCommands(this.db, this.bms, this.gps, this.engine);

  final Map<String, Map<String, dynamic>> _todo = {};

  /// Results not yet confirmed by the server: {id, status, result, t}.
  final List<Map<String, Object?>> results = [];
  final List<String> _done = [];
  Timer? _timer;
  bool _busy = false;
  DateTime? _stillSince;

  /// Shown to the driver while a command waits (e.g. "park safely").
  String? note;

  /// Set by the uploader: send the results now.
  void Function()? report;

  bool get pending => _todo.isNotEmpty;

  Future<void> load() async {
    try {
      final s = await db.get('remote_done');
      if (s != null) _done.addAll([for (final x in jsonDecode(s) as List) '$x']);
    } catch (_) {}
  }

  /// The server's list of commands still to do for this car (an empty list clears them).
  void offer(Object? list) {
    if (list is! List) return;
    final ids = <String>{};
    for (final c in list) {
      if (c is! Map) continue;
      final id = '${c['id'] ?? ''}';
      if (id.isEmpty) continue;
      ids.add(id);
      if (_done.contains(id)) continue;
      _todo.putIfAbsent(id, () => Map<String, dynamic>.from(c));
    }
    final before = _todo.length;
    _todo.removeWhere((id, _) => !ids.contains(id)); // cancelled or expired meanwhile
    if (_todo.isEmpty) {
      _timer?.cancel();
      _timer = null;
      if (note != null || before > 0) {
        note = null;
        notifyListeners();
      }
      return;
    }
    debugPrint('REMOTE: ${_todo.length} command(s) from EcoSafar');
    _timer ??= Timer.periodic(const Duration(seconds: 2), (_) => _run());
    unawaited(_run());
  }

  Future<void> _run() async {
    _trackStill();
    if (_busy || _todo.isEmpty) return;
    // only the phone that is connected to the car's BMS can do them
    if (bms.state != LinkState.connected || bms.settings == null) return;
    _busy = true;
    try {
      for (final c in _todo.values.toList()) {
        await _one(c);
      }
    } catch (e) {
      debugPrint('REMOTE: error $e');
    } finally {
      _busy = false;
    }
  }

  void _trackStill() {
    final i = bms.last?.current ?? 0;
    final spd = gps.hasFix ? gps.speedKmh : 0.0;
    if (spd < 3 && i.abs() < 15) {
      _stillSince ??= DateTime.now();
    } else {
      _stillSince = null;
    }
  }

  /// Standing still for 20 s (during a trip: by the trip detector's own still timer).
  bool get _standing {
    if (engine.tripActive) return engine.drive.stillS >= 20;
    return _stillSince != null && DateTime.now().difference(_stillSince!).inSeconds >= 20;
  }

  Future<void> _one(Map<String, dynamic> c) async {
    final id = '${c['id']}', type = '${c['type']}';
    final label = '${c['label'] ?? type}';
    if (type == 'discharge' && c['value'] == false && !_standing) {
      if (c['_told'] != true) {
        c['_told'] = true;
        _result(id, 'waiting', 'The car is moving: driving power switches off as soon as it stands still');
        note = 'EcoSafar will switch off driving power when the car stands still. Please park safely.';
        unawaited(Native.alert(4201, 'EcoSafar: please park safely', note!));
        debugPrint('REMOTE: $label waits until the car stands still');
        notifyListeners();
      }
      return;
    }
    String? err;
    final st = bms.settings!;
    if (type == 'setting') {
      final key = '${c['key']}';
      JkParam? p;
      for (final x in kJkParams) {
        if (x.key == key) p = x;
      }
      final v = c['value'] is num ? (c['value'] as num).toDouble() : double.nan;
      if (p == null || p.readOnly || !st.values.containsKey(key)) {
        err = 'This setting is not available on this BMS';
      } else {
        err = validateParam(p, v, st.values) ?? await bms.writeParam(p, v);
      }
    } else {
      JkSwitch? sw;
      for (final x in kJkSwitches) {
        if (x.key == type) sw = x;
      }
      if (sw == null || c['value'] is! bool || !st.switches.containsKey(type)) {
        err = 'This switch is not available on this BMS';
      } else {
        err = await bms.writeSwitch(sw, c['value'] as bool);
      }
    }
    _todo.remove(id);
    _done.add(id);
    if (_done.length > 200) _done.removeRange(0, _done.length - 200);
    await db.set('remote_done', jsonEncode(_done));
    final ok = err == null;
    _result(id, ok ? 'done' : 'failed', ok ? 'Done and read back from the BMS' : err);
    debugPrint('REMOTE: $label: ${ok ? 'done' : 'failed: $err'}');
    if (type == 'discharge') note = null;
    await engine.event('remote_command', '$label (EcoSafar): ${ok ? 'done' : 'failed, $err'}');
    if (ok && (type == 'charge' || type == 'discharge')) {
      final on = c['value'] == true;
      unawaited(Native.alert(4202, 'EcoSafar changed your battery',
          '${type == 'charge' ? 'Charging' : 'Driving power'} switched ${on ? 'ON' : 'OFF'} by EcoSafar. Call EcoSafar if you need help.'));
    }
    notifyListeners();
  }

  void _result(String id, String status, String result) {
    results.removeWhere((r) => r['id'] == id);
    results.add({'id': id, 'status': status, 'result': result, 't': DateTime.now().millisecondsSinceEpoch});
    report?.call();
  }

  /// The server has these results: forget them.
  void confirmed(Iterable<String> ids) {
    final s = ids.toSet();
    results.removeWhere((r) => s.contains(r['id']));
  }
}
