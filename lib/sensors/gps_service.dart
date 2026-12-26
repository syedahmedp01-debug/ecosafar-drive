import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/clock.dart';
import '../core/mathx.dart';
import '../logic/track.dart';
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

  /// The last believable position. A jump ("teleport") never becomes the car's position.
  Fix? last;
  bool running = false, demo = false;
  String status = 'GPS off';
  void Function(Fix f)? onFix;

  static const _ch = MethodChannel('ecosafar/gps');
  static const _ev = EventChannel('ecosafar/gps/events');
  StreamSubscription<dynamic>? _sub;
  Timer? _watch;
  Fix? _prevGood;
  final LiveTrackFilter _track = LiveTrackFilter();

  /// Jumps thrown away since the app started, and whether the GPS is jumping right now.
  int get jumps => _track.jumps;
  bool get jumping => _track.jumping && last != null && clockNow().difference(last!.t).inSeconds > 6;

  /// Set by the engine: the battery gives no current for a while, so the car stands. GPS
  /// wandering then is no distance.
  bool get carStands => _stands;
  bool _stands = false;
  Fix? _standAt, _quietAt;
  double? _quietOdo;

  /// The current just stopped: remember the distance, in case the car has parked.
  void quietFromHere() {
    _quietOdo = odoKm;
    _quietAt = _prevGood;
  }

  set carStands(bool v) {
    if (v == _stands) return;
    _stands = v;
    if (v) {
      _standAt = _prevGood;
      // the GPS wandered between the last current and now: only the straight way counts
      final a = _quietAt, b = _prevGood, o = _quietOdo;
      if (o != null && a != null && b != null) {
        final m = haversineM(a.lat, a.lon, b.lat, b.lon), straight = m > 60 ? m / 1000 : 0.0;
        if (odoKm - o > straight * 1.5 + 0.03) odoKm = o + straight;
      }
    } else {
      // it moves again: only if it is somewhere else now, the way there counts
      final a = _standAt, b = _prevGood;
      if (a != null && b != null && a != b) {
        final m = haversineM(a.lat, a.lon, b.lat, b.lon);
        if (m > 200) odoKm += m / 1000;
      }
      _standAt = null;
    }
  }

  /// GPS every 2 s while the car is on; every 2 min while it is parked (saves the phone's battery,
  /// a common reason for phones to close the app).
  bool _active = true;
  Future<void> setActive(bool on) async {
    if (on == _active || demo) return;
    _active = on;
    debugPrint('GPS: ${on ? 'every 2 s (car on)' : 'every 2 min (car off)'}');
    try {
      await _ch.invokeMethod<bool>('active', {'on': on});
    } catch (_) {}
  }

  /// After a restart of the app in the middle of a trip: go on from the last stored point.
  void seed(TrackPoint p) {
    _track.reset();
    _track.add(TrackPoint(p.t - 1, p.lat, p.lon, p.spd, p.acc));
    _track.add(p);
    _prevGood = Fix(DateTime.fromMillisecondsSinceEpoch(p.t), p.lat, p.lon, p.spd, p.acc, 0);
  }

  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  /// Where the last fix came from: 'gps' or 'network' (approximate).
  String source = '';

  bool get hasFix => last != null && clockNow().difference(last!.t).inSeconds < 20;

  /// The speed now: without a recent position the last speed is old news (0).
  double get nowKmh => hasFix ? speedKmh : 0;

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

  @visibleForTesting
  void feed(Map<String, Object?> e) => _onNative(e);

  void _onNative(dynamic e) {
    if (demo || e is! Map) return;
    double d(Object? v) => v is num ? v.toDouble() : 0;
    final spd = e['spd'] is num ? (e['spd'] as num).toDouble() : -1.0; // m/s, -1 = not given
    source = '${e['prov'] ?? 'gps'}';
    final t = DateTime.fromMillisecondsSinceEpoch((e['t'] as num?)?.toInt() ?? clockNow().millisecondsSinceEpoch);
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

  /// Tower / Wi-Fi position: approximate, so it never moves the car around and never adds distance.
  /// It only fills in when GPS has had nothing for 10 minutes.
  void _acceptNetwork(Fix f) {
    final l = last;
    if (l != null && f.t.difference(l.t).inMinutes < 10) return;
    last = Fix(f.t, f.lat, f.lon, 0, f.accuracy, 0);
    speedKmh = 0;
    status = 'Approximate (towers/Wi-Fi) ±${f.accuracy.toStringAsFixed(0)} m';
    notifyListeners();
  }

  void _accept(Fix f, {bool moving = true}) {
    if (!demo && source == 'network') return _acceptNetwork(f);
    final verdict = demo
        ? FixVerdict.good
        : _track.add(TrackPoint(f.t.millisecondsSinceEpoch, f.lat, f.lon, f.speedKmh, math.min(f.accuracy, 50)));
    if (verdict == FixVerdict.jump) {
      if (last == null) {
        status = 'Checking the first GPS position…';
      } else if (jumping) {
        status = 'GPS is jumping: position held';
        speedKmh = 0;
      }
      return;
    }
    if (verdict == FixVerdict.restart) _prevGood = null; // no distance across a jump
    last = f;
    speedKmh = f.speedKmh;
    status = 'GPS ±${f.accuracy.toStringAsFixed(0)} m';
    if (f.accuracy <= 30) {
      final g = _prevGood;
      if (g != null && !_stands) {
        final m = haversineM(g.lat, g.lon, f.lat, f.lon);
        // Count distance only when really moving.
        if (moving && f.t.isAfter(g.t) && (f.speedKmh > 3 || m > 3 * f.accuracy)) {
          odoKm += m / 1000;
        }
      }
      _prevGood = f;
    }
    onFix?.call(f);
    final now = clockNow();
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
      _track.reset();
      last = null;
      notifyListeners();
      return;
    }
    final m = kmh / 3.6 * dtSec;
    _dHdg += (kmh > 1 ? 4 : 0) * (clockNow().millisecond % 3 - 1);
    final rad = _dHdg * math.pi / 180;
    _dLat += m * math.cos(rad) / 111320;
    _dLon += m * math.sin(rad) / (111320 * math.cos(_dLat * math.pi / 180));
    final base = last?.t ?? clockNow();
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
