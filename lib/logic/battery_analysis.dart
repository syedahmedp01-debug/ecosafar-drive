import 'dart:convert';
import 'dart:math' as math;

import '../core/mathx.dart';

/// The battery's true figures, worked out on the phone from its own readings.
///
/// The same method as the EcoSafar server (cloud/EcoSafarFleet.gs, "derived figures"), so the
/// customer's app, EcoSafar Admin and the web dashboard show the same numbers:
///
///   samples --[DayDeriver]--> one small [DayDerived] per day --[analyse]--> [BatteryAnalysis]
///
/// Why it is needed: the JK BMS shows 100 % as soon as ONE cell reaches its "SOC-100 %" voltage,
/// although the other cells are not full, and a short voltage dip while accelerating looks like an
/// empty battery. Both are found by counting the charge (Ah) that really went in and out.

/// The phone samples every 10 s in use and every 5 min parked: longer = data missing.
const int kGapS = 330;

/// Below this current the cell voltages are close to their resting values.
const double kLowAmps = 45;
const double kFadeCycles = 20, kFadeYear = 2, kEndSoh = 80;

/// Kilograms of CO2: per litre of petrol, and per kWh from Pakistan's grid.
const double kPetrolCo2 = 2.31, kGridCo2 = 0.45;

double r1(double x) => (x * 10 + 0.5).floorToDouble() / 10;
double r2(double x) => (x * 100 + 0.5).floorToDouble() / 100;
int _jr(double x) => (x + 0.5).floor();

/// One battery reading (a row of the phone's "samples" table).
class Smp {
  final int t; // ms
  final double v, a; // volt, ampere (+ into the pack)
  final int soc; // what the BMS showed
  final double lo, hi; // lowest and highest cell, V
  final double? temp, spd, lat, lon;
  const Smp(this.t, this.v, this.a, this.soc, this.lo, this.hi, {this.temp, this.spd, this.lat, this.lon});

  static Smp? fromRow(Map<String, Object?> r) {
    final t = r['t'], v = r['v'], a = r['i'], soc = r['soc'];
    if (t is! num || v is! num || a is! num || soc is! num || v <= 10) return null;
    double? d(String k) => (r[k] as num?)?.toDouble();
    return Smp(t.toInt(), v.toDouble(), a.toDouble(), soc.toInt(), d('cmin') ?? 0, d('cmax') ?? 0,
        temp: d('temp'), spd: d('spd'), lat: d('lat'), lon: d('lon'));
  }
}

/// A battery row kept from a day: at every SOC change, at both ends of a data gap and every 30 min.
/// [ahIn], [ahOut], [whIn], [whOut] are running totals.
class BatRow {
  final int t;
  final int soc;
  final double ahIn, ahOut, whIn, whOut, a, lo, hi;
  const BatRow(this.t, this.soc, this.ahIn, this.ahOut, this.whIn, this.whOut, this.a, this.lo, this.hi);

  List<num> toJson() => [t, soc, ahIn, ahOut, whIn, whOut, a, lo, hi];
  static BatRow fromJson(List x) {
    double d(int i) => (x[i] as num).toDouble();
    return BatRow((x[0] as num).toInt(), (x[1] as num).toInt(), d(2), d(3), d(4), d(5), d(6), d(7), d(8));
  }
}

/// Charging seen in the samples (current into the pack while the car stands).
class ChargeRun {
  int s, e, s0, s1;
  double ah = 0, wh = 0, a = 0, hi = 0, lo = 0;
  double? t, lat, lon;
  ChargeRun(this.s, this.e, this.s0, this.s1);

  Map<String, Object?> toJson() =>
      {'s': s, 'e': e, 's0': s0, 's1': s1, 'ah': ah, 'wh': wh, 'a': a, 'hi': hi, 'lo': lo, 't': t, 'lat': lat, 'lon': lon};
  static ChargeRun fromJson(Map m) {
    double d(String k) => (m[k] as num?)?.toDouble() ?? 0;
    int i(String k) => (m[k] as num?)?.toInt() ?? 0;
    return ChargeRun(i('s'), i('e'), i('s0'), i('s1'))
      ..ah = d('ah')
      ..wh = d('wh')
      ..a = d('a')
      ..hi = d('hi')
      ..lo = d('lo')
      ..t = (m['t'] as num?)?.toDouble()
      ..lat = (m['lat'] as num?)?.toDouble()
      ..lon = (m['lon'] as num?)?.toDouble();
  }
}

/// One day of battery readings, made small. This is what the phone keeps for good.
class DayDerived {
  static const int version = 1; // raise when the figures below change: days are worked out again
  final List<BatRow> rows;
  final List<ChargeRun> runs;

  /// [from, to] with no battery current for 2 min or more: the car stands.
  final List<List<int>> still;
  const DayDerived(this.rows, this.runs, this.still);

  String encode() => jsonEncode({
        'v': version,
        'rows': [for (final r in rows) r.toJson()],
        'runs': [for (final r in runs) r.toJson()],
        'still': still,
      });

  static DayDerived? decode(String s) {
    try {
      final m = jsonDecode(s) as Map<String, dynamic>;
      if (m['v'] != version) return null;
      return DayDerived(
        [for (final r in m['rows'] as List) BatRow.fromJson(r as List)],
        [for (final r in m['runs'] as List) ChargeRun.fromJson(r as Map)],
        [for (final r in m['still'] as List) [for (final x in r as List) (x as num).toInt()]],
      );
    } catch (_) {
      return null;
    }
  }
}

/// How far the cells are apart when the battery has really settled: after a minute without current,
/// and in three readings in a row. (While driving, the current and the cell voltages in one
/// reading are not from the same instant, which looks like a large difference.)
class RestSpread {
  int? _since, _t;
  final List<double> _v = [];
  double? add(int t, double amps, int soc, double mv) {
    if (amps.abs() >= 3 || (_t != null && t - _t! > 600000)) {
      _since = null;
      _v.clear();
    }
    _t = t;
    if (amps.abs() >= 3) return null;
    _since ??= t;
    if (t - _since! < 60000 || soc <= 15 || soc >= 92) return null;
    _v.add(mv);
    if (_v.length > 3) _v.removeAt(0);
    return _v.length < 3 ? null : _v.reduce(math.min);
  }
}

/// Makes a [DayDerived] from readings fed in time order, one at a time (so it also runs live).
class DayDeriver {
  final List<BatRow> _rows = [];
  final List<ChargeRun> _runs = [];
  final List<List<int>> _still = [];
  double _ai = 0, _ao = 0, _wi = 0, _wo = 0, _off = 0;
  ChargeRun? _run;
  List<int>? _st;
  double? _lat, _lon;
  Smp? _p;
  int count = 0;

  /// The largest difference between the cells at rest, mV (see [RestSpread]).
  double spread = 0;
  final _rest = RestSpread();

  Smp? get last => _p;

  BatRow _row(Smp r) => BatRow(r.t, r.soc, r2(_ai), r2(_ao), _jr(_wi).toDouble(), _jr(_wo).toDouble(), r.a, r.lo, r.hi);

  void _push(Smp r) {
    if (_rows.isEmpty || _rows.last.t != r.t) _rows.add(_row(r));
  }

  static bool _keepRun(ChargeRun? r) => r != null && r.e - r.s >= 120000 && r.ah >= 0.1;

  static ChargeRun _closed(ChargeRun r) => ChargeRun(r.s, r.e, r.s0, r.s1)
    ..ah = r2(r.ah)
    ..wh = _jr(r.wh).toDouble()
    ..a = r.a
    ..hi = r.hi
    ..lo = r.lo
    ..t = r.t
    ..lat = r.lat
    ..lon = r.lon;

  void _endRun() {
    if (_keepRun(_run)) _runs.add(_closed(_run!));
    _run = null;
  }

  void _endStill() {
    final s = _st;
    if (s != null && s[1] - s[0] >= 120000) _still.add(s);
    _st = null;
  }

  void add(Smp r) {
    final p = _p;
    if (p != null && r.t <= p.t) return; // in time order, no repeats
    final dt = p == null ? 0.0 : (r.t - p.t) / 1000;
    if (p != null && dt > kGapS) {
      _push(p);
      _endRun();
      _endStill();
    } else if (p != null) {
      final ah = (r.a + p.a) / 2 * dt / 3600, wh = (r.a * r.v + p.a * p.v) / 2 * dt / 3600;
      if (ah > 0) {
        _ai += ah;
        _wi += wh;
      } else {
        _ao -= ah;
        _wo -= wh;
      }
      final run = _run;
      if (run != null) {
        run.ah += math.max(0, ah);
        run.wh += math.max(0, wh);
      }
    }
    if (r.lat != null && r.lon != null) {
      _lat = r.lat;
      _lon = r.lon;
    }
    final charging = r.a > 1 && (r.spd == null || r.spd! < 5);
    if (charging) {
      _off = 0;
      final run = _run ??= ChargeRun(r.t, r.t, r.soc, r.soc);
      run.e = r.t;
      run.s1 = r.soc;
      run.a = math.max(run.a, r.a);
      if (r.temp != null) run.t = math.max(run.t ?? -99, r.temp!);
      if (r.hi >= run.hi) {
        run.hi = r.hi;
        run.lo = r.lo;
      }
      if (run.lat == null) {
        run.lat = _lat;
        run.lon = _lon;
      }
    } else if (_run != null) {
      _off += dt;
      if (r.a < -3 || _off > 180) _endRun();
    }
    if (r.a.abs() < 3) {
      final s = _st;
      if (s != null) {
        s[1] = r.t;
      } else {
        _st = [r.t, r.t];
      }
    } else {
      _endStill();
    }
    if (p == null || dt > kGapS || r.soc != p.soc || r.t - _rows.last.t >= 1800000) _push(r);
    if (r.lo > 1) spread = math.max(spread, _rest.add(r.t, r.a, r.soc, (r.hi - r.lo) * 1000) ?? 0);
    _p = r;
    count++;
  }

  /// The day so far (the deriver can go on afterwards).
  DayDerived snapshot() {
    final rows = List<BatRow>.of(_rows);
    final p = _p;
    if (p != null && (rows.isEmpty || rows.last.t != p.t)) rows.add(_row(p));
    return DayDerived(
      rows,
      [..._runs, if (_keepRun(_run)) _closed(_run!)],
      [..._still, if (_st != null && _st![1] - _st![0] >= 120000) List.of(_st!)],
    );
  }
}

/// The BMS said 100 % (or jumped up) without the charge to back it.
class FalseFull {
  final int t, shown, real;
  final double cellMax, cellMin;
  const FalseFull(this.t, this.shown, this.real, this.cellMax, this.cellMin);
}

/// How far the BMS's percentage is from the counted charge, over time.
class SocCheck {
  /// (time, offset in %): the offset holds from that time on. Real % = shown % + offset.
  final List<(int, double)> off;
  final List<FalseFull> falseFull;
  final List<int> fulls; // rows at an honest 100 %
  final double now;
  const SocCheck(this.off, this.falseFull, this.fulls, this.now);

  double at(int t) {
    var lo = 0, hi = off.length; // first entry after t
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (off[m].$1 <= t) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    return lo == 0 ? 0 : off[lo - 1].$2;
  }

  /// The corrected percentage for a shown one at time [t].
  double real(num shown, int t) => clampD(shown + at(t), 0, 100);
}

/// One capacity measurement: from an honest 100 % down to 15 % or less.
class CapTest {
  final double ah, minAh, wh, restV;
  final int from, to, socEnd;
  const CapTest(this.ah, this.minAh, this.wh, this.from, this.to, this.socEnd, this.restV);
}

class CapacityResult {
  final int? realAh, minAh;
  final String confidence; // high | medium | none
  final List<CapTest> tests;
  final String basis;

  /// The best attempt so far when there is no valid test: went down to this %.
  final int? deepest;
  const CapacityResult(this.realAh, this.minAh, this.confidence, this.tests, this.basis, this.deepest);
}

class Gap {
  final int from, to;
  String why;
  Gap(this.from, this.to, [this.why = '']);
  int get ms => to - from;
}

/// One charging session, put together again across Bluetooth and phone gaps.
class ChargeSession {
  int start, end;
  final int socStart;
  int socEnd, socRealEnd = 0, socRealStart = 0;
  double ah, wh, estAh, maxA, hi, lo;
  double? maxTemp, lat, lon;
  int parts;
  List<Gap> gaps;
  bool full = false;
  FalseFull? falseFull;
  ChargeSession(this.start, this.end, this.socStart, this.socEnd, this.ah, this.wh, this.estAh, this.parts, this.maxA,
      this.maxTemp, this.hi, this.lo, this.lat, this.lon, this.gaps);

  Duration get length => Duration(milliseconds: end - start);
  int get gapMs => gaps.fold(0, (a, g) => a + g.ms);
  int? get spreadMv => hi > 0 ? ((hi - lo) * 1000).round() : null;
  double get avgA => end > start ? ah / ((end - start) / 3600000) : 0;
  bool get estimated => parts == 0;
}

class ChargePlace {
  double lat, lon, kwh = 0;
  int n = 0, last = 0, night = 0, share = 0, socStart = 0;
  double ahPerH = 0;
  final List<int> hours = [], socs = [];
  String label = '';
  ChargePlace(this.lat, this.lon);
}

class NextCharge {
  final int usualSoc, socPerDay, hours, sessions;
  final double? lat, lon;
  final int? share;
  const NextCharge(this.usualSoc, this.socPerDay, this.hours, this.sessions, this.lat, this.lon, this.share);
}

/// Percent used and charged in one day, on the corrected percentage.
class SocDay {
  final String day;
  int used = 0, charged = 0, start = 0, end = 0, min = 100, max = 0;
  double usedRaw = 0, chargedRaw = 0, ahOut = 0, ahIn = 0;
  SocDay(this.day);
}

class HealthView {
  final int? bms, measured;
  final double? expected, cycles, ageYears, yearsLeft;
  final int? usedPerDay;
  const HealthView(this.bms, this.measured, this.expected, this.cycles, this.ageYears, this.usedPerDay, this.yearsLeft);
}

class AnalysisInput {
  /// Encoded [DayDerived] per day key (yyyy-mm-dd), oldest first or not.
  final Map<String, String> days;
  final double nominalAh, claimedAh, bmsSoh, cycles, ratedCycles;
  final int? conversionMs;
  final int now;
  final int? shownSoc;
  final bool charging;
  final List<Gap> stops; // times the phone was not recording, and why
  const AnalysisInput({
    required this.days,
    required this.nominalAh,
    required this.claimedAh,
    required this.now,
    this.bmsSoh = 0,
    this.cycles = 0,
    this.ratedCycles = 4500,
    this.conversionMs,
    this.shownSoc,
    this.charging = false,
    this.stops = const [],
  });
}

class BatteryAnalysis {
  /// Percent used on a normal day, the same figure on every screen.
  int? get usePerDay => health.usedPerDay ?? next?.socPerDay;

  final SocCheck soc;
  final CapacityResult capacity;
  final List<ChargeSession> sessions; // newest first
  final List<ChargePlace> places; // most used first
  final NextCharge? next;
  final List<SocDay> days; // newest first
  final HealthView health;

  /// Average % used per hour of the week: [weekday 0..6][hour 0..23].
  final List<List<double>> useByHour;
  final int from, rowCount;
  const BatteryAnalysis(this.soc, this.capacity, this.sessions, this.places, this.next, this.days, this.health, this.useByHour,
      this.from, this.rowCount);

  FalseFull? get lastFalseFull => soc.falseFull.isEmpty ? null : soc.falseFull.last;
}

/// All days' battery rows in one list, totals running on.
List<BatRow> joinRows(Iterable<DayDerived> days) {
  final out = <BatRow>[];
  var a = 0.0, b = 0.0, c = 0.0, d = 0.0;
  for (final day in days) {
    for (final r in day.rows) {
      out.add(BatRow(r.t, r.soc, r.ahIn + a, r.ahOut + b, r.whIn + c, r.whOut + d, r.a, r.lo, r.hi));
    }
    if (day.rows.isNotEmpty) {
      final z = out.last;
      a = z.ahIn;
      b = z.ahOut;
      c = z.whIn;
      d = z.whOut;
    }
  }
  return out;
}

/// If SOC rises by more than the charger can have supplied, the extra is not real charge. The
/// difference is carried along until charging has really put it in, or the BMS reaches 100 % by counting.
SocCheck socCheck(List<BatRow> rows, double nominal) {
  final off = <(int, double)>[], falseFull = <FalseFull>[], fulls = <int>[];
  var o = 0.0;
  var from = 0;
  ({int j, double o})? creep; // a slow false rise under way
  var creepX = 0.0;
  // % that the BMS added from row j to row i beyond what really went in
  double excess(int j, int i) =>
      rows[i].soc - rows[j].soc - (rows[i].ahIn - rows[j].ahIn - (rows[i].ahOut - rows[j].ahOut)) / nominal * 100;
  for (var i = 1; i < rows.length; i++) {
    final a = rows[i - 1], b = rows[i];
    final dt = (b.t - a.t) / 1000;
    final gap = dt > kGapS && (b.ahIn - a.ahIn).abs() + (b.ahOut - a.ahOut).abs() < 0.01;
    var net = b.ahIn - a.ahIn - (b.ahOut - a.ahOut);
    // phone away: at most what the charger could give (its current if seen, else 45 A)
    if (gap) net = math.max(math.max(a.a, b.a), dt > 1200 ? 45.0 : 0.0) * dt / 3600;
    final sup = net / nominal * 100, d = b.soc - a.soc, was = o;
    if (gap || d < 0) {
      from = i;
      creep = null;
    }
    // the same false rise in steps of 1 %: compared over up to 45 minutes
    if (creep == null && !gap && d > 0 && d < 3) {
      var j = i, best = i;
      while (j > from && b.t - rows[j - 1].t <= 45 * 60000) {
        j--;
        if (excess(j, i) > excess(best, i)) best = j;
      }
      final up = b.soc - rows[best].soc, x = excess(best, i);
      if (up >= 4 && x > 2.5 && x > up / 2) {
        creep = (j: best, o: o);
        creepX = 0;
      }
    }
    if (creep != null) {
      final x = excess(creep.j, i);
      if (x < creepX - 1) {
        creep = null;
        from = i;
      } else if (x > creepX) {
        creepX = x;
        o = creep.o - x;
        if (b.soc >= 99 && a.soc < 99) falseFull.add(FalseFull(b.t, 100, _jr(b.soc + o), b.hi, b.lo));
      }
    } else if (d >= 3 && d > math.max(0, sup) + 2.5) {
      from = i;
      o -= d - math.max(0.0, sup);
      if (b.soc >= 99) falseFull.add(FalseFull(b.t, b.soc, _jr(b.soc + o), b.hi, b.lo));
    } else if (b.soc >= 99 && a.soc >= 99 && !gap && net > 0 && o < 0) {
      o = math.min(0, o + sup); // the BMS waits at 99-100 % while charge still goes in
    }
    if (b.soc >= 100 && a.soc < 100 && d <= 1 && creep == null) o = 0; // counted up to 100 %, not jumped
    if (b.soc >= 100 && o > -3) {
      o = 0;
      fulls.add(i);
    }
    if (o != was || off.isEmpty) off.add((b.t, r2(o)));
  }
  return SocCheck(off, falseFull, fulls, o);
}

/// Real capacity: Ah counted from a full battery down to a nearly empty one (15 % or less, and the
/// cells rested at 3.25 V or less).
CapacityResult measureCapacity(List<BatRow> rows, SocCheck chk, double nominal) {
  final found = <CapTest>[];
  int? deepest;
  for (var k = 0; k < chk.fulls.length; k++) {
    final f = chk.fulls[k];
    if (k + 1 < chk.fulls.length && rows[chk.fulls[k + 1]].ahOut - rows[f].ahOut < 2) continue; // still at 100 %
    var low = f;
    var bridged = 0.0, lowLost = 0.0;
    double? lowV;
    for (var i = f + 1; i < rows.length; i++) {
      final a = rows[i - 1], b = rows[i];
      if (b.soc >= 99 && b.soc > a.soc) break;
      if (b.ahIn - rows[f].ahIn > nominal * 0.05) break; // charged in between
      final gap = b.t - a.t > kGapS * 1000 && (b.ahOut - a.ahOut).abs() + (b.ahIn - a.ahIn).abs() < 0.01;
      if (gap && b.soc > a.soc + 1) break;
      if (gap) bridged += (a.soc - b.soc) * nominal / 100;
      if (b.soc <= rows[low].soc) {
        low = i;
        lowLost = bridged;
        if (b.a.abs() < 3 && b.lo > 2.5) lowV = b.lo;
      }
    }
    final a = rows[f], b = rows[low];
    if (deepest == null || b.soc < deepest) deepest = b.soc;
    final net = b.ahOut - a.ahOut - (b.ahIn - a.ahIn) + lowLost;
    if (b.soc > 15 || !(net > 0) || lowLost > net * 0.1 || lowV == null || lowV > 3.25) continue;
    found.add(CapTest(net / (1 - b.soc / 100), net, b.whOut - a.whOut, a.t, b.t, b.soc, lowV));
  }
  if (found.isEmpty) {
    return CapacityResult(null, null, 'none', const [],
        'Not measured yet. It needs one drive from 100% down to 15% or less while the phone is recording.', deepest);
  }
  final last = found.sublist(math.max(0, found.length - 3));
  final ahs = [for (final x in last) x.ah]..sort();
  final z = last.last;
  return CapacityResult(
    _jr(ahs[ahs.length ~/ 2]),
    _jr(last.map((x) => x.minAh).reduce(math.max)),
    last.length >= 3 ? 'high' : 'medium',
    found,
    'Counted ${_jr(z.minAh)} Ah (${(z.wh / 1000).toStringAsFixed(1)} kWh) out of the battery from 100% to ${z.socEnd}%, '
        'with ${z.socEnd}% left in it',
    deepest,
  );
}

class _Part {
  final double s, e, ah, wh, a, hi, lo;
  final int s0, s1;
  final double? t, lat, lon;
  final bool real;
  const _Part(this.s, this.e, this.s0, this.s1, this.ah, this.wh, this.a, this.t, this.hi, this.lo, this.lat, this.lon, this.real);
}

/// Charging sessions put together again across Bluetooth and phone gaps. Newest first.
List<ChargeSession> buildSessions(List<DayDerived> days, List<BatRow> rows, SocCheck chk, double nominal, List<Gap> stops) {
  final parts = <_Part>[
    for (final d in days)
      for (final r in d.runs)
        _Part(r.s.toDouble(), r.e.toDouble(), r.s0, r.s1, r.ah, r.wh, r.a, r.t, r.hi, r.lo, r.lat, r.lon, true)
  ];
  // charge that went in while no data came: SOC is higher after the gap than before it
  for (var i = 1; i < rows.length; i++) {
    final a = rows[i - 1], b = rows[i];
    final dt = (b.t - a.t).toDouble();
    if (dt <= kGapS * 1000 || b.soc - a.soc < 1 || b.ahIn - a.ahIn > 0.01) continue;
    final before = a.a > 1, after = b.a > 1;
    final amps = math.max(math.max(a.a, b.a), before || after ? 1.0 : 37.0);
    var ah = (b.soc + chk.at(b.t) - a.soc - chk.at(a.t)) * nominal / 100;
    if (!(ah > 0)) continue;
    ah = math.min(ah, amps * 1.2 * dt / 3600000);
    final len = before && after ? dt : math.min(dt, ah / amps * 3600000);
    // when only one end was seen charging, the other end is an estimate from the current
    final s = before ? a.t.toDouble() : b.t - len, e = before ? a.t + len : b.t.toDouble();
    parts.add(_Part(s, e, a.soc, b.soc, ah, ah * 3.35 * 24, before || after ? amps : 0, null, 0, 0, null, null, false));
  }
  parts.sort((x, y) {
    final c = x.s.compareTo(y.s);
    return c != 0 ? c : x.e.compareTo(y.e);
  });
  double outAt(double t) {
    // ah out at the last row not after t
    var lo = 0, hi = rows.length;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (rows[m].t <= t) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    return lo == 0 ? double.nan : rows[lo - 1].ahOut;
  }

  double outAh(double t0, double t1) {
    final x = outAt(t0), y = outAt(t1);
    return x.isNaN || y.isNaN ? 0 : y - x;
  }

  final out = <ChargeSession>[];
  final ends = <double>[]; // exact ends of the sessions in [out]
  double? rec; // where the last session's last recorded piece ended
  for (final p in parts) {
    final c = out.isEmpty ? null : out.last;
    if (c != null && p.s - ends.last <= 25 * 60000 && p.s1 >= c.socEnd - 1 && outAh(ends.last, p.s) < 1.5) {
      if (!p.real || p.s - ends.last > 60000) {
        c.gaps.add(Gap((p.real ? ends.last : p.s).round(), (p.real ? p.s : p.e).round()));
      }
      ends.last = math.max(ends.last, p.e);
      c.end = ends.last.round();
      c.socEnd = math.max(c.socEnd, p.s1);
      c.ah += p.ah;
      c.wh += p.wh;
      if (!p.real) c.estAh += p.ah;
      if (p.real) {
        // a recording that only goes on after midnight is the same piece
        if (rec == null || p.s - rec > 60000) c.parts++;
        rec = p.e;
      }
      c.maxA = math.max(c.maxA, p.a);
      if (p.t != null) c.maxTemp = math.max(c.maxTemp ?? -99, p.t!);
      if (p.hi >= c.hi) {
        c.hi = p.hi;
        c.lo = p.lo;
      }
      if (c.lat == null) {
        c.lat = p.lat;
        c.lon = p.lon;
      }
      continue;
    }
    out.add(ChargeSession(p.s.round(), p.e.round(), p.s0, p.s1, p.ah, p.wh, p.real ? 0 : p.ah, p.real ? 1 : 0, p.a, p.t, p.hi,
        p.lo, p.lat, p.lon, p.real ? [] : [Gap(p.s.round(), p.e.round())]));
    ends.add(p.e);
    rec = p.real ? p.e : null;
  }
  final list = [for (final c in out) if (c.ah >= 1) c];
  for (final c in list) {
    // gaps next to each other are one gap; why: from the app's own report after it came back
    final gaps = <Gap>[];
    c.gaps.sort((x, y) => x.from.compareTo(y.from));
    for (final g in c.gaps) {
      if (gaps.isNotEmpty && g.from <= gaps.last.to + 60000) {
        final l = gaps.removeLast();
        gaps.add(Gap(l.from, math.max(l.to, g.to)));
      } else {
        gaps.add(g);
      }
    }
    for (final g in gaps) {
      g.why = gapWhy(g, stops);
    }
    c.gaps = gaps;
    for (final f in chk.falseFull) {
      if (f.t >= c.start && f.t <= c.end + 60000) {
        c.falseFull = f;
        break;
      }
    }
    c.socRealStart = clampD(_jr(c.socStart + chk.at(c.start)).toDouble(), 0, 100).toInt();
    c.socRealEnd = clampD(_jr(c.socEnd + chk.at(c.end + 60000)).toDouble(), 0, 100).toInt();
    c.full = c.socEnd >= 99 && c.socRealEnd >= 97 && c.falseFull == null;
    c.ah = r2(c.ah);
    c.estAh = r2(c.estAh);
    c.wh = _jr(c.wh).toDouble();
  }
  return list.reversed.toList();
}

String gapWhy(Gap g, List<Gap> stops) {
  for (final q in stops) {
    if (q.from < g.to && q.to > g.from) return q.why;
  }
  return 'No data from the BMS (Bluetooth or phone)';
}

/// The app's own "not recording" events as times.
List<Gap> stopsFromEvents(Iterable<Map<String, Object?>> events) {
  final re = RegExp(r'Not recording for ([\d.]+) (min|h|days)');
  return [
    for (final e in events)
      if (e['type'] == 'app_stopped')
        () {
          final s = '${e['detail'] ?? ''}';
          final m = re.firstMatch(s);
          final len = m == null
              ? 0
              : (double.parse(m[1]!) * (m[2] == 'min' ? 60000 : (m[2] == 'h' ? 3600000 : 86400000))).round();
          final t = (e['t'] as num?)?.toInt() ?? 0;
          return Gap(t - len, t, s.contains('switched off or restarted') ? 'The phone was off or restarted' : 'The phone stopped the app');
        }()
  ];
}

double? _med(Iterable<num> a) {
  final s = [for (final x in a) x.toDouble()]..sort();
  return s.isEmpty ? null : s[s.length ~/ 2];
}

/// Where charging usually happens (sessions within 200 m).
List<ChargePlace> findPlaces(List<ChargeSession> sessions) {
  final ps = <ChargePlace>[];
  final speeds = <ChargePlace, List<double>>{};
  for (final s in sessions) {
    final lat = s.lat, lon = s.lon;
    if (lat == null || lon == null) continue;
    ChargePlace? p;
    for (final q in ps) {
      if (haversineM(q.lat, q.lon, lat, lon) < 200) {
        p = q;
        break;
      }
    }
    if (p == null) ps.add(p = ChargePlace(lat, lon));
    p.lat += (lat - p.lat) / (p.n + 1);
    p.lon += (lon - p.lon) / (p.n + 1);
    p.n++;
    p.kwh += s.wh / 1000;
    p.last = math.max(p.last, s.end);
    p.hours.add(DateTime.fromMillisecondsSinceEpoch(s.start).hour);
    p.socs.add(s.socStart);
    if (s.maxA > 0) (speeds[p] ??= []).add(s.maxA);
  }
  ps.sort((a, b) => b.n - a.n);
  final all = ps.fold<int>(0, (a, p) => a + p.n);
  for (var i = 0; i < ps.length; i++) {
    final p = ps[i];
    p.night = p.hours.where((h) => h >= 20 || h < 7).length;
    p.share = _jr(p.n / all * 100);
    p.socStart = _med(p.socs)!.round();
    p.ahPerH = _med(speeds[p] ?? const []) ?? 0;
    p.label = p.n < 3
        ? 'Charged here ${p.n == 1 ? 'once' : 'twice'}'
        : '${i == 0 ? 'Main' : 'Regular'} charging place${p.night > p.n / 2 ? ', mostly at night' : ''}';
  }
  return ps.take(12).toList();
}

/// When the next charge is likely, from this car's own habits (null while there is too little history).
NextCharge? nextCharge(List<ChargeSession> sessions, List<ChargePlace> places, List<BatRow> rows, double? socNow, bool charging) {
  if (charging || socNow == null || sessions.length < 3 || rows.length < 2) return null;
  final at = _med([for (final s in sessions.take(15)) s.socStart])!;
  // SOC used per day over the last 7 days of data
  final end = rows.last.t, from = end - 7 * 86400000;
  var used = 0.0;
  int? first;
  for (var i = 1; i < rows.length; i++) {
    if (rows[i].t < from) continue;
    first ??= rows[i].t;
    used += math.max(0, rows[i - 1].soc - rows[i].soc);
  }
  if (first == null) return null;
  final days = (end - first) / 86400000;
  if (days < 1 || used < 10) return null;
  final perDay = used / days;
  ChargePlace? p;
  for (final x in places) {
    if (x.n >= 3) {
      p = x;
      break;
    }
  }
  return NextCharge(at.round(), _jr(perDay), _jr(math.max(0, socNow - at) / perDay * 24), math.min(15, sessions.length), p?.lat, p?.lon,
      p?.share);
}

/// Percent used and charged each day, on the corrected SOC. Moves of 1 % back and forth are not counted.
List<SocDay> socPerDay(Map<String, DayDerived> days, SocCheck chk) {
  final out = <SocDay>[];
  double? ref;
  var dir = 0, lastT = 0;
  var off = 0.0;
  int pct(double x) => clampD(_jr(x).toDouble(), 0, 100).toInt();
  for (final day in days.keys.toList()..sort()) {
    final rows = days[day]!.rows;
    if (rows.isEmpty) continue;
    final o = SocDay(day);
    double at(BatRow r) => r.soc + chk.at(r.t);
    o.start = pct(at(rows.first));
    o.end = pct(at(rows.last));
    for (final r in rows) {
      final c = at(r), f = c - r.soc;
      if (ref == null || r.t - lastT > 86400000) {
        ref = c;
        dir = 0;
      } else if (f - off > 0.5) {
        ref = ref + (f - off); // the correction ended at an honest 100 %: nothing was charged
      }
      final cut = f - off < -0.5;
      off = f;
      lastT = r.t;
      final m = c - ref;
      if (cut) {
        // a false rise was found: take back what it added, it is not use
        o.chargedRaw = math.max(0, o.chargedRaw + math.min(0, m));
        if (m < 0) ref = c;
      } else if (m != 0 && (m.sign == dir || m.abs() >= 2)) {
        if (m > 0) {
          o.chargedRaw += m;
        } else {
          o.usedRaw -= m;
        }
        dir = m.sign.toInt();
        ref = c;
      }
      final x = pct(c);
      if (x < o.min) o.min = x;
      if (x > o.max) o.max = x;
    }
    o.used = _jr(o.usedRaw);
    o.charged = _jr(o.chargedRaw);
    o.ahOut = r2(rows.last.ahOut);
    o.ahIn = r2(rows.last.ahIn);
    out.add(o);
  }
  return out.reversed.toList();
}

/// Battery health: what the BMS says, what was counted, and what age and use would explain.
HealthView healthView(AnalysisInput x, CapacityResult cap, List<SocDay> days) {
  final measured = cap.realAh == null ? null : _jr(cap.realAh! / x.claimedAh * 100);
  final made = x.conversionMs;
  final years = made != null && made > 0 && made < x.now ? (x.now - made) / (365.25 * 86400000) : null;
  final known = x.cycles > 0 || years != null;
  final expected = known ? math.max(0.0, 100 - x.cycles / x.ratedCycles * kFadeCycles - (years ?? 0) * kFadeYear) : null;
  final full = days.skip(1).take(30).toList(); // today is not over
  final perDay = full.length >= 5 ? full.fold<int>(0, (a, d) => a + d.used) / full.length : null;
  final now = measured?.toDouble() ?? expected;
  final perYear = perDay == null ? null : perDay / 100 * 365.25 / x.ratedCycles * kFadeCycles + kFadeYear;
  return HealthView(
    x.bmsSoh > 0 ? x.bmsSoh.round() : null,
    measured,
    expected == null ? null : r1(expected),
    x.cycles > 0 ? r1(x.cycles) : null,
    years == null ? null : r1(years),
    perDay == null ? null : _jr(perDay),
    now != null && perYear != null ? r1(math.max(0, (now - kEndSoh) / perYear)) : null,
  );
}

/// Average % of the battery used in each hour of the week (driving), for "when is this car used".
List<List<double>> _useByHour(List<BatRow> rows) {
  final sum = List.generate(7, (_) => List<double>.filled(24, 0));
  if (rows.length < 2) return sum;
  for (var i = 1; i < rows.length; i++) {
    final d = rows[i - 1].soc - rows[i].soc;
    if (d <= 0 || rows[i].t - rows[i - 1].t > 3600000) continue;
    final t = DateTime.fromMillisecondsSinceEpoch(rows[i].t);
    sum[t.weekday - 1][t.hour] += d;
  }
  final weeks = math.max(1.0, (rows.last.t - rows.first.t) / (7 * 86400000));
  return [
    for (final d in sum) [for (final x in d) x / weeks]
  ];
}

/// Everything at once (pure and self-contained: runs in a background isolate).
BatteryAnalysis analyse(AnalysisInput x) {
  final days = <String, DayDerived>{};
  for (final k in x.days.keys.toList()..sort()) {
    final d = DayDerived.decode(x.days[k]!);
    if (d != null) days[k] = d;
  }
  final list = days.values.toList();
  final rows = joinRows(list);
  final chk = socCheck(rows, x.nominalAh);
  final sessions = buildSessions(list, rows, chk, x.nominalAh, x.stops);
  final places = findPlaces(sessions);
  final cap = measureCapacity(rows, chk, x.nominalAh);
  final soc = socPerDay(days, chk);
  final settled = x.shownSoc == null ? null : clampD(x.shownSoc! + chk.now, 0, 100);
  return BatteryAnalysis(chk, cap, sessions, places, nextCharge(sessions, places, rows, settled, x.charging), soc,
      healthView(x, cap, soc), _useByHour(rows), rows.isEmpty ? 0 : rows.first.t, rows.length);
}
