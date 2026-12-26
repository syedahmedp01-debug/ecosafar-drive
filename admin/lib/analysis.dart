import 'dart:math' as math;

import 'package:flutter/material.dart' show Color;

import 'api.dart';
import 'core/format.dart';
import 'core/theme.dart';

/// Pure calculations for the owner's screens (no widgets, no network): unit tested in test/.

Map<String, dynamic>? asMap(Object? o) => o is Map ? o.cast<String, dynamic>() : null;
List<Map<String, dynamic>> asMaps(Object? o) =>
    [for (final x in (o is List ? o : const [])) if (x is Map) x.cast<String, dynamic>()];
DateTime? asTime(Object? ms) {
  final t = n(ms);
  return t == null || t <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(t.toInt());
}

// ---------------------------------------------------------------- routes

/// The speed bands of a route's colours, the same in the app and on the web page.
const kSpeedBands = <(double, Color, String)>[
  (30, C.teal, '0–30'),
  (60, C.blue, '30–60'),
  (90, C.warn, '60–90'),
  (double.infinity, C.danger, '90+'),
];

int speedBand(double kmh) => kSpeedBands.indexWhere((b) => kmh < b.$1).clamp(0, kSpeedBands.length - 1);

double metres(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0, d = math.pi / 180;
  final a = math.pow(math.sin((lat2 - lat1) * d / 2), 2) +
      math.cos(lat1 * d) * math.cos(lat2 * d) * math.pow(math.sin((lon2 - lon1) * d / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

/// A route reply: points [t_ms, lat, lon, km/h] and where the line must not be joined.
class Track {
  final List<List<double>> points;
  final Set<int> breaks; // index of the first point after a gap
  final int dropped; // GPS jumps the server removed
  final Map<String, dynamic> raw;
  Track(this.points, {Set<int> breaks = const {}, this.dropped = 0, this.raw = const {}})
      : breaks = {...breaks, ..._gaps(points)};

  factory Track.from(Map<String, dynamic> m) => Track(
        [
          for (final p in (m['points'] as List? ?? []))
            if (p is List && p.length >= 4) [for (final x in p.take(4)) n(x) ?? 0]
        ],
        breaks: {for (final x in (m['breaks'] as List? ?? [])) if (n(x) != null) n(x)!.toInt()},
        dropped: n(m['dropped'])?.toInt() ?? 0,
        raw: m,
      );

  /// No data for 5 minutes, or a jump no car can make: not a road that was driven.
  static Set<int> _gaps(List<List<double>> p) {
    final out = <int>{};
    for (var i = 1; i < p.length; i++) {
      final dt = (p[i][0] - p[i - 1][0]) / 1000;
      final m = metres(p[i - 1][1], p[i - 1][2], p[i][1], p[i][2]);
      if (dt > 300 || (m > 200 && m / math.max(dt, 1) > 50)) out.add(i);
    }
    return out;
  }

  /// Parts of the route with one colour: far fewer lines to draw than one per GPS point.
  List<({int band, int from, int to})> runs() {
    final out = <({int band, int from, int to})>[];
    var start = 0;
    int? band;
    for (var i = 1; i < points.length; i++) {
      if (breaks.contains(i)) {
        if (band != null) out.add((band: band, from: start, to: i - 1));
        band = null;
        start = i;
        continue;
      }
      final b = speedBand((points[i][3] + points[i - 1][3]) / 2);
      if (band != null && b != band) {
        out.add((band: band, from: start, to: i - 1));
        start = i - 1;
      }
      band = b;
    }
    if (band != null) out.add((band: band, from: start, to: points.length - 1));
    return out;
  }

  double get km {
    var m = 0.0;
    for (var i = 1; i < points.length; i++) {
      if (!breaks.contains(i)) m += metres(points[i - 1][1], points[i - 1][2], points[i][1], points[i][2]);
    }
    return m / 1000;
  }

  double get top => points.fold(0, (a, p) => math.max(a, p[3]));

  /// Points where the car slowed harder than 2.5 m/s² (about 9 km/h every second).
  List<int> hardBraking() {
    final out = <int>[];
    for (var i = 1; i < points.length; i++) {
      final dt = (points[i][0] - points[i - 1][0]) / 1000;
      if (breaks.contains(i) || dt < 0.8 || dt > 6) continue;
      final a = (points[i - 1][3] - points[i][3]) / 3.6 / dt;
      if (a < 2.5 || a > 11) continue; // harder than 11 is a GPS error, not a brake
      if (out.isNotEmpty && points[i][0] - points[out.last][0] < 5000) continue; // the same stop
      out.add(i);
    }
    return out;
  }
}

/// Live positions: one far-away point is held back until a second one confirms it, so a bad GPS fix
/// does not make the car jump across the map.
class JumpFilter {
  double? _lat, _lon, _t, _pLat, _pLon, _pT;

  /// True when the car may be shown at this position ([tMs] = when it was measured).
  bool accept(double lat, double lon, double tMs) {
    if (_t == null || tMs - _t! > 10 * 60000 || _near(_lat!, _lon!, _t!, lat, lon, tMs)) {
      _set(lat, lon, tMs);
      return true;
    }
    if (_pT != null && tMs > _pT! && _near(_pLat!, _pLon!, _pT!, lat, lon, tMs)) {
      _set(lat, lon, tMs);
      return true;
    }
    _pLat = lat;
    _pLon = lon;
    _pT = tMs;
    return false;
  }

  void _set(double lat, double lon, double t) {
    _lat = lat;
    _lon = lon;
    _t = t;
    _pT = null;
  }

  /// Reachable at 180 km/h, with 150 m allowed for GPS error.
  static bool _near(double a, double b, double t0, double c, double d, double t1) =>
      metres(a, b, c, d) <= 150 + math.max(0, t1 - t0) / 1000 * 50;
}

// ---------------------------------------------------------------- energy

/// CO₂ avoided against a petrol Mehran. The same estimate as EcoSafar Drive (lib/logic/engine.dart):
/// 14 km per litre, 2.31 kg CO₂ per litre, 0.45 kg per kWh from the Pakistan grid.
double co2Saved(double km, double gridKwh, {double kmPerLitre = 14}) => km / kmPerLitre * 2.31 - gridKwh * 0.45;

/// Share of the electricity from the socket that reaches the battery, as in EcoSafar Drive.
const kChargerEfficiency = 0.92;

/// km, CO₂ and energy of a car since its app started recording, from its last report.
({double km, double kwh, double co2})? lifetime(Car c) {
  final kwh = n(c.status['energy_kwh']), whkm = n(c.status['wh_km']);
  if (kwh == null || whkm == null || kwh <= 0 || whkm < 20) return null;
  final km = kwh * 1000 / whkm;
  return (km: km, kwh: kwh, co2: co2Saved(km, kwh / kChargerEfficiency));
}

// ---------------------------------------------------------------- checks

enum Level { act, watch, good }

/// Something the owner should know about a car, with the numbers behind it.
class Finding {
  final Level level;
  final String title, detail, action;
  const Finding(this.level, this.title, this.detail, [this.action = '']);

  factory Finding.from(Map<String, dynamic> m) => Finding(
      switch ('${m['level']}') { 'act' => Level.act, 'good' => Level.good, _ => Level.watch },
      '${m['title'] ?? ''}', '${m['detail'] ?? ''}', '${m['action'] ?? ''}');
}

/// Fixed checks on a car's own figures (they work without AI), most urgent first.
List<Finding> checks(Car c, {Map<String, dynamic>? analysis, List<Car> fleet = const []}) {
  final out = <Finding>[];
  final s = c.status;
  void add(Level l, String t, String d, [String a = '']) => out.add(Finding(l, t, d, a));

  if (c.alarms.isNotEmpty) add(Level.act, 'BMS alarm', c.alarms, 'Call the customer and check the battery before the next charge.');
  final temp = n(s['batt_temp']);
  if (temp != null && temp >= 50) {
    add(Level.act, 'Battery is hot', '${f1(temp)} °C in the last report.', 'Stop charging and driving until it is below 45 °C.');
  }
  final delta = n(s['delta_mv']);
  if (delta != null && delta >= 100) {
    add(Level.act, 'Cells are far apart', '${f0(delta)} mV between the highest and lowest cell.',
        'Check the busbars of the lowest and highest cell, then balance.');
  } else if (delta != null && delta >= 40) {
    add(Level.watch, 'Cells drift apart', '${f0(delta)} mV between the highest and lowest cell.',
        'A long, slow charge with the balancer on should bring this below 20 mV.');
  }
  if (c.lowBattery && c.soc != null) add(Level.watch, 'Battery is low', '${f0(c.soc!)}% left.', 'Remind the customer to charge.');

  final cap = asMap(analysis?['capacity']);
  final real = n(cap?['real_ah']), claimed = n(cap?['claimed_ah']);
  if (real != null && claimed != null && claimed > 0) {
    final pct = real / claimed * 100;
    if (pct < 85) {
      add(Level.watch, 'Less capacity than sold', '${f0(real)} Ah measured against ${f0(claimed)} Ah rated (${f0(pct)}%).',
          'Confirm with one full charge from below 10% before telling the customer.');
    }
  }
  final soc = asMap(analysis?['soc']);
  final shown = n(soc?['shown']), settled = n(soc?['settled']);
  if (shown != null && settled != null && (shown - settled).abs() >= 5) {
    add(Level.watch, 'Battery % is not true yet', 'The BMS shows ${f0(shown)}%, the settled value is ${f0(settled)}%. ${soc?['note'] ?? ''}'.trim(),
        'A cell that spikes early ends the charge. Balance the pack.');
  }
  final twins = sameBattery(c, fleet);
  if (twins.isNotEmpty) {
    add(Level.watch, 'Same battery as ${twins.join(', ')}', 'Both entries report the same BMS, so they are probably one car.',
        'Keep the right one and delete the other in Customers.');
  }
  if (c.phoneIssues.isNotEmpty && c.phoneIssues != 'All phone settings OK') {
    add(Level.watch, 'Customer\'s phone needs a fix', c.phoneIssues, 'Without it, recording can stop in the background.');
  }
  if (c.gpsProblem.isNotEmpty) add(Level.watch, 'No GPS from the phone', c.gpsProblem);
  if (c.seen != null && DateTime.now().difference(c.seen!).inHours >= 48) {
    add(Level.watch, 'No data for ${ago(c.seen).replaceAll(' ago', '')}', 'The phone has not sent anything since ${dateTimeLabel(c.seen!)}.',
        'Ask the customer to open EcoSafar Drive once.');
  }
  if (out.isEmpty) add(Level.good, 'Nothing needs attention', 'No alarms, and the cells, temperature and phone are fine in the last report.');
  out.sort((a, b) => a.level.index.compareTo(b.level.index));
  return out;
}

/// Other cars in the fleet that report the same BMS.
List<String> sameBattery(Car c, List<Car> fleet) {
  final id = '${c.device['bms_id'] ?? ''}'.trim();
  if (id.isEmpty) return const [];
  return [for (final x in fleet) if (x.id != c.id && '${x.device['bms_id'] ?? ''}'.trim() == id) x.id];
}

// ---------------------------------------------------------------- charging curve

/// One recorded stretch of charging: [t_ms, SOC %, V, A, lowest cell, highest cell, °C] per point,
/// and the times nothing was recorded (BMS link or phone lost).
class ChargeCurve {
  final List<List<double?>> points;
  final List<({double from, double to, String why})> gaps;
  ChargeCurve(this.points, this.gaps);

  factory ChargeCurve.from(Map<String, dynamic> m) => ChargeCurve(
        [
          for (final p in (m['points'] as List? ?? []))
            if (p is List && p.isNotEmpty && n(p[0]) != null) [for (var i = 0; i < 7; i++) i < p.length ? n(p[i]) : null]
        ],
        [
          for (final g in asMaps(m['gaps']))
            if (n(g['from']) != null && n(g['to']) != null) (from: n(g['from'])!, to: n(g['to'])!, why: '${g['why'] ?? ''}')
        ],
      );

  /// One measurement as lines, split where recording stopped.
  List<List<(double, double)>> lines(int col) {
    final out = <List<(double, double)>>[];
    var cur = <(double, double)>[];
    double? last;
    for (final p in points) {
      final t = p[0]!, v = p[col];
      if (v == null) continue;
      if (last != null && gaps.any((g) => g.from < t && g.to > last!)) {
        if (cur.isNotEmpty) out.add(cur);
        cur = [];
      }
      cur.add((t, v));
      last = t;
    }
    if (cur.isNotEmpty) out.add(cur);
    return out;
  }

  Duration get missing => Duration(milliseconds: gaps.fold(0.0, (a, g) => a + g.to - g.from).round());
}
