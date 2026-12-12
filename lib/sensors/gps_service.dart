import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/mathx.dart';
import 'speed_filter.dart';

class Fix {
  final DateTime t;
  final double lat, lon, speedKmh, accuracy, heading;
  Fix(this.t, this.lat, this.lon, this.speedKmh, this.accuracy, this.heading);
}

/// Phone GPS: speed, distance (odometer) and fixes for the trip track.
/// Since v2.5 the fixes come from the app's own logging service (NativeGps.kt), which asks
/// Android's GPS directly and keeps working after a restart and with the app closed. If GPS
/// has nothing for a minute, network (tower / Wi-Fi) positions fill in. When location fails,
/// [diagnose] finds out why and the engine reports it to EcoSafar.
class GpsService extends ChangeNotifier {
  /// Trusted speed (cheap-phone GPS noise filtered out, see SpeedFilter).
  double speedKmh = 0;

  /// What the phone itself reported (for diagnostics only).
  double rawSpeedKmh = 0;
  final SpeedFilter _filter = SpeedFilter();
  bool get moving => _filter.moving;
  double odoKm = 0; // distance driven while the app was running
  Fix? last;
  bool running = false, demo = false;
  String status = 'GPS off';
  void Function(Fix f)? onFix;

  static const _ch = MethodChannel('ecosafar/gps');
  static const _ev = EventChannel('ecosafar/gps/events');
  StreamSubscription<dynamic>? _sub;
  Timer? _watch;
  Fix? _prevGood;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  /// Where the last fix came from: 'gps' or 'network' (approximate).
  String source = '';

  bool get hasFix => last != null && DateTime.now().difference(last!.t).inSeconds < 20;

  Future<Map<String, dynamic>> diagnose() async {
    try {
      final m = await _ch.invokeMethod<Map<dynamic, dynamic>>('diag');
      return (m ?? const {}).cast<String, dynamic>();
    } catch (e) {
      return {'error': '$e'};
    }
  }

  /// One plain sentence: why there is no location (or null when location should work).
  static String? problemOf(Map<String, dynamic> d) {
    if (d['fine'] != true && d['coarse'] != true) return 'Location permission is off for EcoSafar Drive';
    if (d['locationOn'] == false || d['gpsOn'] == false) return 'Phone location (GPS) is switched off';
    if (d['service'] == true && d['serviceLocation'] == false) {
      return 'Location stopped in the background: the phone restarted and "Location: Allow all the time" is not '
          'given. Opening the app once fixes it until the next restart';
    }
    if (d['powerSave'] == true && d['unrestricted'] != true) {
      return 'Battery saver is on and the app is not "Unrestricted": the phone limits GPS';
    }
    return null;
  }

  Future<bool> permitted() async {
    final d = await diagnose();
    return d['fine'] == true || d['coarse'] == true;
  }

  Future<void> start() async {
    if (demo) return;
    try {
      _sub ??= _ev.receiveBroadcastStream().listen(_onNative, onError: (Object e) {
        status = 'GPS error: $e';
        debugPrint('GPS: stream error $e');
        _sub = null;
        notifyListeners();
      });
      final r = await _ch.invokeMethod<String>('start') ?? '?';
      running = r == 'started';
      status = switch (r) {
        'started' => last == null ? 'Searching for GPS…' : status,
        'no_permission' => 'Location permission needed',
        'no_gps_hardware' => 'This phone has no GPS',
        _ => 'GPS error ($r)',
      };
      debugPrint('GPS: native $r');
      notifyListeners();
    } catch (e) {
      status = 'GPS error: $e';
      running = false;
      notifyListeners();
    }
    _arm();
  }

  void _arm() {
    _watch?.cancel();
    _watch = Timer.periodic(const Duration(seconds: 60), (_) async {
      if (demo) return;
      if (!running || _sub == null) {
        await start();
      }
    });
  }

  void _onNative(dynamic e) {
    if (demo || e is! Map) return;
    double d(Object? v) => v is num ? v.toDouble() : 0;
    final spd = e['spd'] is num ? (e['spd'] as num).toDouble() : -1.0; // m/s, -1 = not given
    source = '${e['prov'] ?? 'gps'}';
    final t = DateTime.fromMillisecondsSinceEpoch((e['t'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch);
    final acc = e['acc'] is num ? d(e['acc']) : 999.0;
    rawSpeedKmh = spd > 0 ? spd * 3.6 : 0;
    // tower / Wi-Fi positions never count as movement
    final trusted = _filter.add(t, d(e['lat']), d(e['lon']), spd >= 0 ? spd * 3.6 : -1, source == 'network' ? 999 : acc);
    final f = Fix(t, d(e['lat']), d(e['lon']), trusted, acc, d(e['hdg']));
    running = true;
    if (!_gotFix) {
      _gotFix = true;
      debugPrint('GPS: first fix ($source ±${f.accuracy.round()} m)');
    }
    _accept(f, moving: _filter.moving);
  }

  bool _gotFix = false;

  void _accept(Fix f, {bool moving = true}) {
    last = f;
    speedKmh = f.speedKmh;
    status = source == 'network' ? 'Approximate (towers/Wi-Fi) ±${f.accuracy.toStringAsFixed(0)} m' : 'GPS ±${f.accuracy.toStringAsFixed(0)} m';
    if (f.accuracy <= 30) {
      final g = _prevGood;
      if (g != null) {
        final m = haversineM(g.lat, g.lon, f.lat, f.lon);
        final dt = f.t.difference(g.t).inMilliseconds / 1000.0;
        // Count distance only when really moving, and ignore GPS jumps.
        if (moving && dt > 0 && m / dt < 55 && (f.speedKmh > 3 || m > 3 * f.accuracy)) {
          odoKm += m / 1000;
        }
      }
      _prevGood = f;
    }
    onFix?.call(f);
    final now = DateTime.now();
    if (now.difference(_lastNotify).inMilliseconds > 800) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  /// Demo mode feeds a simulated drive around Islamabad.
  double _dLat = 33.6844, _dLon = 73.0479, _dHdg = 40;
  void demoTick(double kmh, double dtSec) {
    demo = dtSec > 0;
    if (!demo) {
      speedKmh = 0;
      _prevGood = null;
      last = null;
      notifyListeners();
      return;
    }
    final m = kmh / 3.6 * dtSec;
    _dHdg += (kmh > 1 ? 4 : 0) * (DateTime.now().millisecond % 3 - 1);
    final rad = _dHdg * math.pi / 180;
    _dLat += m * math.cos(rad) / 111320;
    _dLon += m * math.sin(rad) / (111320 * math.cos(_dLat * math.pi / 180));
    final base = last?.t ?? DateTime.now();
    _accept(Fix(base.add(Duration(milliseconds: (dtSec * 1000).round())), _dLat, _dLon, kmh, 5, _dHdg));
  }

  Future<void> stop() async {
    _watch?.cancel();
    await _sub?.cancel();
    _sub = null;
    running = false;
    status = 'GPS off';
    notifyListeners();
  }
}
