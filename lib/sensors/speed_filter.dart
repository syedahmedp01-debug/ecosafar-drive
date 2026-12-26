import 'dart:math' as math;

import '../core/mathx.dart';

/// Turns raw phone GPS fixes into a speed that can be trusted.
///
/// Cheap and old phones report 3–10 km/h and wander 10–40 m while lying still, so their reported
/// speed is not trusted on its own:
///  * The phone counts as moving only once the average of its last 3 positions has left the spot
///    where it was resting by more than the GPS error (at least 25 m).
///  * While moving, the reported speed must be matched by real progress over ~15–20 s (wandering
///    GPS goes back and forth, a moving car gets somewhere). Otherwise the progress is used.
///  * Some phones report 0 km/h all the way although the positions drive along. Then the speed comes
///    from the positions, if they go one way steadily (a single jump does not).
///  * Slower than 4 km/h for 8 s: stopped again.
///  * Tower / Wi-Fi positions and fixes worse than 50 m never count as movement; a jump faster
///    than any car is ignored.
class SpeedFilter {
  bool moving = false;

  /// Trusted speed in km/h (0 while resting).
  double speed = 0;
  DateTime? _slowSince, _lastGood;
  final List<_P> _win = []; // good fixes of the last 24 s
  final List<_P> _rest = []; // fixes while resting (last 12)

  final List<_P> _away = []; // fixes in a row that no car could have reached

  static const double maxAcc = 50;
  static const double minLeave = 25;

  /// One fix. [rawKmh] is the phone's own speed, or -1 when it gives none. [acc] in metres.
  double add(DateTime t, double lat, double lon, double rawKmh, double acc) {
    final good = acc > 0 && acc <= maxAcc && lat.isFinite && lon.isFinite;
    if (!good) {
      if (_lastGood == null || t.difference(_lastGood!).inSeconds > 10) speed = 0;
      return speed;
    }
    if (_win.isNotEmpty) {
      final p = _win.last;
      final dt = (t.millisecondsSinceEpoch - p.t) / 1000.0;
      if (dt <= 0) return speed;
      if (_tooFar(p, t, lat, lon)) {
        // One wild fix is ignored. Several in a row that fit together: the car is there, and the
        // old place was the wrong one (a bad first fix, or the phone was off on the way).
        if (_away.isNotEmpty && _tooFar(_away.last, t, lat, lon)) _away.clear();
        _away.add(_P(t.millisecondsSinceEpoch, lat, lon, acc, rawKmh));
        if (_away.length < 5) return speed;
        final here = [..._away];
        reset();
        _win.addAll(here.take(4));
        _rest.addAll(_win);
      } else {
        _away.clear();
      }
    }
    _lastGood = t;
    final f = _P(t.millisecondsSinceEpoch, lat, lon, acc, rawKmh);
    _win.add(f);
    _win.removeWhere((p) => f.t - p.t > 24000);

    if (!moving) {
      _rest.add(f);
      if (_rest.length > 12) _rest.removeAt(0);
      if (_rest.length < 4) return speed = 0;
      final rc = _centroid(_rest.sublist(0, _rest.length - 3));
      final nc = _centroid(_rest.sublist(_rest.length - 3));
      final d = haversineM(rc.lat, rc.lon, nc.lat, nc.lon);
      final leave = math.max(minLeave, 2 * math.max(nc.acc, rc.acc));
      if (d <= leave) return speed = 0;
      moving = true;
      _slowSince = null;
    }

    final prog = _progressKmh();
    var s = rawKmh >= 0 ? rawKmh : (prog ?? 0.0);
    if (prog != null && (rawKmh < 0 || (rawKmh < 30 && prog < rawKmh && prog < math.max(5.0, rawKmh * 0.5)))) s = prog;
    if (s < 4 && prog != null && prog >= 15 && _noSpeedGiven() && _steady()) s = prog;
    if (s < 4) {
      _slowSince ??= t;
      if (t.difference(_slowSince!).inSeconds >= 8) {
        moving = false;
        _rest
          ..clear()
          ..addAll(_win.sublist(math.max(0, _win.length - 4)));
        return speed = 0;
      }
    } else {
      _slowSince = null;
    }
    return speed = s < 3 ? 0 : s;
  }

  static bool _tooFar(_P p, DateTime t, double lat, double lon) {
    final dt = (t.millisecondsSinceEpoch - p.t) / 1000;
    return dt <= 0 || haversineM(p.lat, p.lon, lat, lon) / dt > 60;
  }

  /// Progress between the first and the last 3 fixes of the window (km/h), GPS error taken off.
  double? _progressKmh() {
    if (_win.length < 6) return null;
    final a = _centroid(_win.sublist(0, 3));
    final b = _centroid(_win.sublist(_win.length - 3));
    final dt = (b.t - a.t) / 1000.0;
    if (dt < 14) return null;
    final m = haversineM(a.lat, a.lon, b.lat, b.lon) - (a.acc + b.acc) / 4;
    return math.max(0.0, m) / dt * 3.6;
  }

  /// The phone has said "standing" for the whole window (a car that has just stopped has not).
  bool _noSpeedGiven() => _win.every((p) => p.raw < 3);

  /// The window went the same way in each of its three parts.
  bool _steady() {
    final n = _win.length;
    if (n < 6) return false;
    final a = _win.first, b = _win.last;
    final k = math.cos(a.lat * math.pi / 180);
    final x = (b.lon - a.lon) * k, y = b.lat - a.lat, all = x * x + y * y;
    if (all <= 0) return false;
    var from = 0.0;
    for (var i = 1; i <= 3; i++) {
      final at = a.t + (b.t - a.t) * i / 3;
      final p = _win.lastWhere((p) => p.t <= at + 1);
      final share = ((p.lon - a.lon) * k * x + (p.lat - a.lat) * y) / all;
      if (share - from < 0.2 || share - from > 0.5) return false;
      from = share;
    }
    return true;
  }

  static _P _centroid(List<_P> ps) {
    var t = 0.0, lat = 0.0, lon = 0.0, acc = 0.0;
    for (final p in ps) {
      t += p.t;
      lat += p.lat;
      lon += p.lon;
      acc += p.acc;
    }
    final n = ps.length;
    return _P((t / n).round(), lat / n, lon / n, acc / n);
  }

  void reset() {
    moving = false;
    speed = 0;
    _slowSince = _lastGood = null;
    _win.clear();
    _rest.clear();
    _away.clear();
  }
}

class _P {
  final int t; // ms
  final double lat, lon, acc, raw;
  _P(this.t, this.lat, this.lon, this.acc, [this.raw = 0]);
}
