import 'dart:math' as math;

import '../core/mathx.dart';

/// GPS tracks without "teleporting": the same rules as the EcoSafar server (cleanTrack_, trackStats_),
/// plus a live version for the fixes as they arrive.
///
/// A phone reports ±5 m in the middle of a jump, so its accuracy is no help. What decides is
/// whether a car could have driven from the last good point to this one in that time.

/// 130 km/h: faster than this car can go.
const double kMaxCarMs = 36;

/// Braking estimate: converted Mehran with driver, rolling resistance, drag area (m²). Assumptions, not measured.
const double kCarKg = 900, kCarCrr = 0.012, kCarCda = 0.65;

class TrackPoint {
  final int t; // ms
  final double lat, lon, spd, acc; // km/h, m
  const TrackPoint(this.t, this.lat, this.lon, this.spd, [this.acc = 0]);

  static TrackPoint? fromRow(Map<String, Object?> r) {
    final t = r['t'], lat = r['lat'], lon = r['lon'];
    if (t is! num || lat is! num || lon is! num) return null;
    return TrackPoint(t.toInt(), lat.toDouble(), lon.toDouble(), ((r['spd'] as num?) ?? 0).toDouble(),
        ((r['acc'] as num?) ?? 0).toDouble());
  }
}

double trackMetres(TrackPoint a, TrackPoint b) => haversineM(a.lat, a.lon, b.lat, b.lon);

/// Can a car have driven from [a] to [b] in the time between them?
bool reachable(TrackPoint a, TrackPoint b) {
  final dt = (b.t - a.t) / 1000;
  final v = dt > 30 ? kMaxCarMs : math.min(kMaxCarMs, math.max(a.spd, b.spd) / 3.6 * 1.3 + 12);
  return trackMetres(a, b) <= v * dt + 25 + math.min(30, a.acc + b.acc);
}

class CleanTrack {
  final List<TrackPoint> points;

  /// Indexes where a new piece starts: do not join the line (or count distance) there.
  final Set<int> breaks;
  final int dropped;

  /// Points no car could have reached ([dropped] also counts points left out while the car stood).
  final int jumps;
  const CleanTrack(this.points, this.breaks, this.dropped, [this.jumps = 0]);
}

/// Keeps the longest chain of points in which each one can be reached from the one before; points
/// off that chain are dropped. [still]: times with no battery current (GPS wandering is not driving).
CleanTrack cleanTrack(List<TrackPoint> pts, [List<List<int>> still = const []]) {
  final p = [
    for (final x in pts)
      if (x.lat.isFinite && x.lon.isFinite && (x.lat != 0 || x.lon != 0) && x.lat.abs() <= 90 && x.lon.abs() <= 180 && !(x.acc > 50)) x
  ];
  final total = pts.length;
  if (p.length < 2) return CleanTrack(p, const {}, total - p.length);
  const look = 40, penalty = 8;
  final n = p.length;
  final best = List<int>.filled(n, 0), from = List<int>.filled(n, -1);
  final brk = List<bool>.filled(n, false);
  var end = 0;
  for (var i = 0; i < n; i++) {
    best[i] = 1;
    for (var j = i - 1; j >= 0 && j >= i - look; j--) {
      final ok = reachable(p[j], p[i]);
      final b = best[j] + (ok ? 1 : 1 - penalty);
      if (b > best[i]) {
        best[i] = b;
        from[i] = j;
        brk[i] = !ok;
      }
      if (ok && j == i - 1 && best[j] >= best[i] - 1) break; // the normal case
    }
    if (best[i] >= best[end]) end = i;
  }
  final keep = <(TrackPoint, bool)>[];
  for (var i = end; i >= 0; i = from[i]) {
    keep.add((p[i], brk[i]));
  }
  final jumps = n - keep.length;
  var line = keep.reversed.toList();
  // the car stands and is still there afterwards: one point is enough
  for (final z in still) {
    final a = line.indexWhere((k) => k.$1.t > z[0] + 15000);
    if (a < 1) continue;
    var e = a;
    while (e < line.length && line[e].$1.t < z[1] - 15000) {
      e++;
    }
    if (e == a || e >= line.length) continue;
    if (trackMetres(line[a - 1].$1, line[e].$1) > 300) continue;
    line = [...line.sublist(0, a), ...line.sublist(e)];
  }
  final points = <TrackPoint>[];
  final breaks = <int>{};
  for (var i = 0; i < line.length; i++) {
    final q = line[i].$1;
    if (i > 0 && (line[i].$2 || q.t - line[i - 1].$1.t > 5 * 60000)) breaks.add(i);
    points.add(q.spd > kMaxCarMs * 3.6 ? TrackPoint(q.t, q.lat, q.lon, 0, q.acc) : q);
  }
  return CleanTrack(points, breaks, total - points.length, jumps);
}

class TrackStats {
  final double km, maxSpd, brakeWh, hardBrakes;

  /// Energy that pushing the air away took (estimate).
  final double airWh;

  /// Kilometres driven per speed band: 0-30, 30-60, 60-90, 90+ km/h.
  final List<double> bands;
  final int dropped;
  const TrackStats(this.km, this.maxSpd, this.brakeWh, this.hardBrakes, this.bands, this.dropped, [this.airWh = 0]);
}

/// Speed band of a route colour (0-30, 30-60, 60-90, 90+), the same everywhere in EcoSafar.
int speedBand(double kmh) => kmh < 30 ? 0 : (kmh < 60 ? 1 : (kmh < 90 ? 2 : 3));

/// Distance, top speed and energy lost in the brakes along a cleaned track.
TrackStats trackStats(CleanTrack c) {
  var m = 0.0, top = 0.0, brake = 0.0, hard = 0.0, air = 0.0;
  final bands = List<double>.filled(4, 0);
  for (var i = 1; i < c.points.length; i++) {
    final a = c.points[i - 1], b = c.points[i];
    top = math.max(top, b.spd);
    if (c.breaks.contains(i)) continue;
    final d = trackMetres(a, b);
    if (a.spd <= 0 && b.spd <= 0 && d < 40) continue; // standing, GPS noise
    m += d;
    bands[speedBand((a.spd + b.spd) / 2)] += d / 1000;
    final v1 = a.spd / 3.6, v2 = b.spd / 3.6;
    air += 0.6 * kCarCda * (v1 * v1 + v2 * v2) / 2 * d / 3600;
    if (v2 < v1 && b.t - a.t <= 60000) {
      final vm = (v1 + v2) / 2;
      final coast = (kCarKg * 9.81 * kCarCrr + 0.6 * kCarCda * vm * vm) * d; // slows the car without brakes
      brake += math.max(0, 0.5 * kCarKg * (v1 * v1 - v2 * v2) - coast) / 3600;
      final dt = (b.t - a.t) / 1000;
      if (dt > 0 && dt <= 12 && (v1 - v2) / dt > 2.8) hard++;
    }
  }
  return TrackStats(m / 1000, top, brake, hard, bands, c.dropped, air);
}

enum FixVerdict {
  /// Drive on from the last good point.
  good,

  /// A point no car could have reached: not shown, not counted.
  jump,

  /// The fixes have settled somewhere else: a new piece of the track starts here (no distance across).
  restart,
}

/// The live version: judges each fix as it arrives. One wrong point (or a run of them) is held
/// back; only when the phone keeps reporting the new place for a while does the track go on there.
class LiveTrackFilter {
  TrackPoint? _good;
  final List<TrackPoint> _away = [];
  int jumps = 0;

  /// This many points in a row, over this time, must agree before a far-away place is believed.
  static const int believePoints = 8;
  static const int believeMs = 20000;

  /// True while the last fixes were jumps.
  bool get jumping => _away.isNotEmpty;

  FixVerdict add(TrackPoint f) {
    final g = _good;
    if (g == null) {
      // the very first position must be confirmed by a second one near it
      if (_away.isNotEmpty && f.t > _away.last.t && reachable(_away.last, f)) {
        _good = f;
        _away.clear();
        return FixVerdict.restart;
      }
      _away
        ..clear()
        ..add(f);
      return FixVerdict.jump;
    }
    if (f.t <= g.t) return FixVerdict.jump;
    if (reachable(g, f)) {
      _good = f;
      _away.clear();
      return FixVerdict.good;
    }
    jumps++;
    if (_away.isNotEmpty && !(f.t > _away.last.t && reachable(_away.last, f))) _away.clear();
    _away.add(f);
    if (_away.length >= believePoints && f.t - _away.first.t >= believeMs) {
      _good = f;
      _away.clear();
      return FixVerdict.restart;
    }
    return FixVerdict.jump;
  }

  void reset() {
    _good = null;
    _away.clear();
  }
}
