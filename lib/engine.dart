import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'db.dart';
import 'gps_service.dart';
import 'jk_protocol.dart';
import 'theme.dart';

class IrEvent {
  final DateTime t;
  final double rMilli; // pack resistance, milliohm
  final List<double> cellsMilli; // per-cell resistance, milliohm
  IrEvent(this.t, this.rMilli, this.cellsMilli);
}

class CurvePoint {
  final DateTime t;
  final double v, i;
  CurvePoint(this.t, this.v, this.i);
}

/// All the analysis: trips, km/Ah, range, charging sessions, capacity (SOH),
/// internal resistance, cycle life and daily usage.
class Engine extends ChangeNotifier {
  final Db db;
  final Settings s;
  final GpsService gps;
  Engine(this.db, this.s, this.gps);

  BmsData? d;
  BmsData? _prev;

  // ---- trip ----
  bool tripActive = false;
  DateTime? tripStart;
  double tripAh = 0, tripWh = 0, tripRegenAh = 0, tripRegenWh = 0, tripMaxA = 0;
  int tripSoc0 = 0;
  double _drvOn = 0, _drvOff = 0;

  // ---- charging ----
  bool charging = false, chgFromLow = false, chgFull = false, _chgCapDone = false;
  DateTime? chgStart;
  double chgAh = 0, chgWh = 0, chgMaxA = 0, chgMaxT = 0, chgV0 = 0;
  int chgSoc0 = 0;
  double _chgOn = 0, _chgOff = 0, _pendAh = 0, _pendWh = 0;
  final List<CurvePoint> chgCurve = [];

  // ---- capacity anchors and lifetime counters (saved) ----
  bool fullAnchor = false, _deepCapDone = false;
  double netAhSinceFull = 0;
  DateTime? lowAnchorAt;
  double totalOutAh = 0, totalOutWh = 0, totalInWh = 0;

  // ---- daily accumulation ----
  double _dOutWh = 0, _dInWh = 0, _lastGpsKm = 0;
  DateTime? _lastFlush, _lastSample;

  // ---- caches for the screens ----
  List<Map<String, Object?>> trips = [], charges = [], daily = [], capPts = [];
  final List<IrEvent> ir = [];
  double kmPerAh = 0.70, loggedKm = 0;
  bool kmPerAhMeasured = false;

  String get mode => charging ? 'Charging' : (tripActive ? 'Driving' : 'Parked');

  // ================= load / refresh =================

  Future<void> load() async {
    kmPerAh = s.defaultKmPerAh;
    final js = await db.get('engine');
    if (js != null) {
      final m = jsonDecode(js) as Map<String, dynamic>;
      double g(String k) => (m[k] as num?)?.toDouble() ?? 0;
      totalOutAh = g('outAh');
      totalOutWh = g('outWh');
      totalInWh = g('inWh');
      netAhSinceFull = g('netAhSinceFull');
      fullAnchor = m['fullAnchor'] == true;
      _deepCapDone = m['deepCapDone'] == true;
    }
    final rows = await db.query('ir', orderBy: 't DESC', limit: 3000);
    for (final r in rows.reversed) {
      final c = (r['cells'] as String?) ?? '';
      ir.add(IrEvent(DateTime.fromMillisecondsSinceEpoch(r['t'] as int), (r['r'] as num).toDouble(),
          c.isEmpty ? <double>[] : c.split(',').map(double.parse).toList()));
    }
    await refresh();
    if (charges.isNotEmpty) {
      final c = charges.first;
      final pts = await db.query('samples',
          where: 't >= ? AND t <= ?', whereArgs: [c['start_t'], c['end_t']], orderBy: 't ASC');
      chgCurve.addAll(pts.map((p) => CurvePoint(DateTime.fromMillisecondsSinceEpoch(p['t'] as int),
          (p['v'] as num).toDouble(), (p['i'] as num).toDouble())));
    }
  }

  Future<void> refresh() async {
    trips = await db.query('trips', orderBy: 'start_t DESC', limit: 300);
    charges = await db.query('charges', orderBy: 'start_t DESC', limit: 100);
    daily = await db.query('daily', orderBy: 'day DESC', limit: 400);
    capPts = await db.query('capacity', orderBy: 't ASC');
    _calcKmPerAh();
    notifyListeners();
  }

  void _calcKmPerAh() {
    double km = 0, ah = 0;
    loggedKm = 0;
    for (final t in trips) {
      final k = (t['km'] as num).toDouble();
      loggedKm += k;
      if (km < 300) {
        km += k;
        ah += (t['ah'] as num).toDouble();
      }
    }
    if (km >= 10 && ah > 1) {
      kmPerAh = km / ah;
      kmPerAhMeasured = true;
    } else {
      kmPerAh = s.defaultKmPerAh;
      kmPerAhMeasured = false;
    }
  }

  // ================= live data =================

  void onData(BmsData x) {
    final p = _prev;
    _prev = x;
    d = x;
    if (p == null) {
      _lastFlush = x.t;
      _lastGpsKm = gps.totalKm;
      notifyListeners();
      return;
    }
    var dt = x.t.difference(p.t).inMilliseconds / 1000.0;
    if (dt <= 0) return;
    final gap = dt > 15;
    if (gap) dt = 0; // data gap: do not integrate across it

    final iAvg = (x.current + p.current) / 2, vAvg = (x.voltage + p.voltage) / 2;
    final ah = iAvg * dt / 3600, wh = iAvg * vAvg * dt / 3600; // + in, - out
    if (ah < 0) {
      totalOutAh -= ah;
      totalOutWh -= wh;
      _dOutWh -= wh;
    } else {
      totalInWh += wh;
      _dInWh += wh;
    }

    if (!gap) _detectIr(p, x, dt);
    _charging(x, dt, ah, wh);
    _driving(x, dt, ah, wh);
    _anchors(x, ah);

    if (_lastSample == null || x.t.difference(_lastSample!).inSeconds >= 10) {
      _lastSample = x.t;
      db.insert('samples', {
        't': x.t.millisecondsSinceEpoch,
        'v': x.voltage,
        'i': x.current,
        'soc': x.soc,
        'cmin': x.minCell,
        'cmax': x.maxCell,
        'temp': x.battTemp,
        'mos': x.mosTemp,
        'spd': gps.speedKmh,
      });
      if (charging) chgCurve.add(CurvePoint(x.t, x.voltage, x.current));
    }
    if (_lastFlush == null || x.t.difference(_lastFlush!).inSeconds >= 60) {
      _lastFlush = x.t;
      _flush(x.t);
    }
    notifyListeners();
  }

  // ---- internal resistance from load steps: R = dV / dI ----
  void _detectIr(BmsData p, BmsData x, double dt) {
    if (dt > (x.demo ? 10 : 3)) return;
    final dI = x.current - p.current;
    if (dI.abs() < 30) return;
    final r = (x.voltage - p.voltage) / dI; // ohm
    if (r <= 0.002 || r > 0.3) return;
    final cells = <double>[];
    if (x.cells.length == p.cells.length) {
      for (var k = 0; k < x.cells.length; k++) {
        cells.add(((x.cells[k] - p.cells[k]) / dI * 1000).clamp(0.0, 20.0).toDouble());
      }
    }
    final e = IrEvent(x.t, r * 1000, cells);
    ir.add(e);
    if (ir.length > 3000) ir.removeAt(0);
    db.insert('ir', {'t': x.t.millisecondsSinceEpoch, 'r': e.rMilli, 'cells': cells.map((c) => c.toStringAsFixed(3)).join(',')});
  }

  // ---- charging sessions ----
  void _charging(BmsData x, double dt, double ah, double wh) {
    if (!charging) {
      if (x.current > 1.0 && gps.speedKmh < 3) {
        _chgOn += dt;
        _pendAh += math.max(0, ah);
        _pendWh += math.max(0, wh);
        if (_chgOn >= 20) _startCharge(x);
      } else {
        _chgOn = _pendAh = _pendWh = 0;
      }
      return;
    }
    if (ah > 0) {
      chgAh += ah;
      chgWh += wh;
    }
    chgMaxA = math.max(chgMaxA, x.current);
    final bt = x.battTemp;
    if (bt != null) chgMaxT = math.max(chgMaxT, bt);
    if (x.current < 0.3) {
      _chgOff += dt;
      if (_chgOff >= 60) _endCharge(x);
    } else {
      _chgOff = 0;
    }
  }

  void _startCharge(BmsData x) {
    if (tripActive) endTrip();
    charging = true;
    chgStart = x.t.subtract(Duration(seconds: _chgOn.round()));
    chgAh = _pendAh;
    chgWh = _pendWh;
    chgMaxA = x.current;
    chgMaxT = x.battTemp ?? 0;
    chgV0 = x.voltage;
    chgSoc0 = x.soc;
    chgFull = false;
    _chgCapDone = false;
    chgFromLow = lowAnchorAt != null && x.t.difference(lowAnchorAt!).inMinutes < 120;
    chgCurve.clear();
    _chgOn = _pendAh = _pendWh = 0;
  }

  Future<void> _endCharge(BmsData x) async {
    charging = false;
    _chgOff = 0;
    await db.insert('charges', {
      'start_t': chgStart!.millisecondsSinceEpoch,
      'end_t': x.t.millisecondsSinceEpoch,
      'ah': chgAh,
      'wh': chgWh,
      'soc_start': chgSoc0,
      'soc_end': x.soc,
      'v_start': chgV0,
      'v_end': x.voltage,
      'max_a': chgMaxA,
      'max_temp': chgMaxT,
      'full': chgFull ? 1 : 0,
    });
    await refresh();
  }

  // ---- trips (auto start/stop, or manual) ----
  void _driving(BmsData x, double dt, double ah, double wh) {
    final moving = gps.speedKmh > 5 || x.current < -20;
    if (!tripActive) {
      if (!charging && moving) {
        _drvOn += dt;
        if (_drvOn >= 5) startTrip();
      } else {
        _drvOn = 0;
      }
      return;
    }
    if (ah < 0) {
      tripAh -= ah;
      tripWh -= wh;
    } else {
      tripRegenAh += ah;
      tripRegenWh += wh;
    }
    tripMaxA = math.max(tripMaxA, -x.current);
    if (gps.speedKmh < 2 && x.current.abs() < 10) {
      _drvOff += dt;
      if (_drvOff >= 180) endTrip();
    } else {
      _drvOff = 0;
    }
  }

  void startTrip() {
    if (tripActive) return;
    tripActive = true;
    tripStart = d?.t ?? DateTime.now();
    tripAh = tripWh = tripRegenAh = tripRegenWh = tripMaxA = 0;
    tripSoc0 = d?.soc ?? 0;
    _drvOn = _drvOff = 0;
    gps.startTrip();
    notifyListeners();
  }

  Future<void> endTrip() async {
    if (!tripActive) return;
    tripActive = false;
    gps.stopTrip();
    final km = gps.tripKm;
    if (km >= 0.2 || tripAh >= 0.5) {
      await db.insert('trips', {
        'start_t': tripStart!.millisecondsSinceEpoch,
        'end_t': (d?.t ?? DateTime.now()).millisecondsSinceEpoch,
        'km': km,
        'ah': tripAh - tripRegenAh,
        'wh': tripWh - tripRegenWh,
        'regen_wh': tripRegenWh,
        'soc_start': tripSoc0,
        'soc_end': d?.soc ?? 0,
        'max_a': tripMaxA,
      });
    }
    await refresh();
  }

  double get tripKm => gps.tripKm;
  double? get tripWhPerKm => tripKm > 0.1 ? (tripWh - tripRegenWh) / tripKm : null;

  // ---- capacity measurement from full -> low anchors ----
  // Full: charged to the top (SOC 100 or max cell >= 3.44 V with taper current).
  // Low:  min cell <= 3.00 V at light load (~7% left on LiFePO4).
  void _anchors(BmsData x, double ah) {
    final full = x.soc >= 100 || (charging && x.maxCell >= 3.44 && x.current < 0.05 * s.ratedAh);
    if (full) {
      if (charging) {
        chgFull = true;
        if (chgFromLow && !_chgCapDone && chgAh > 0.5 * s.ratedAh) {
          _addCapacity(chgAh * 0.995 / 0.93, 'Charge ~7% to full');
          _chgCapDone = true;
        }
      }
      fullAnchor = true;
      netAhSinceFull = 0;
      _deepCapDone = false;
      return;
    }
    if (fullAnchor) netAhSinceFull -= ah;
    final light = x.current.abs() < 0.05 * s.ratedAh;
    if (light && x.minCell <= 3.00 && x.minCell > 2.5) {
      lowAnchorAt = x.t;
      if (fullAnchor && !_deepCapDone && netAhSinceFull > 0.5 * s.ratedAh) {
        _addCapacity(netAhSinceFull / 0.93, 'Discharge full to ~7%');
        _deepCapDone = true;
        fullAnchor = false;
      }
    }
  }

  Future<void> _addCapacity(double ah, String method) async {
    await db.insert('capacity', {
      't': (d?.t ?? DateTime.now()).millisecondsSinceEpoch,
      'ah': ah,
      'efc': efc,
      'method': method,
    });
    await refresh();
  }

  Future<void> _flush(DateTime t) async {
    final km = gps.totalKm - _lastGpsKm;
    _lastGpsKm = gps.totalKm;
    final o = _dOutWh, i = _dInWh;
    _dOutWh = 0;
    _dInWh = 0;
    await db.addDaily('${t.year}-${two(t.month)}-${two(t.day)}', km, o, i);
    await db.set(
        'engine',
        jsonEncode({
          'outAh': totalOutAh,
          'outWh': totalOutWh,
          'inWh': totalInWh,
          'netAhSinceFull': netAhSinceFull,
          'fullAnchor': fullAnchor,
          'deepCapDone': _deepCapDone,
        }));
    daily = await db.query('daily', orderBy: 'day DESC', limit: 400);
  }

  // ================= derived values =================

  double? get capacityAh {
    if (capPts.isEmpty) return null;
    return median(capPts.reversed.take(3).map((r) => (r['ah'] as num).toDouble()).toList());
  }

  double get effCapacity => capacityAh ?? s.ratedAh;
  double? get sohPct => capacityAh == null ? null : (capacityAh! / s.ratedAh * 100).clamp(0.0, 110.0).toDouble();

  double get remainingAh {
    final x = d;
    if (x == null) return 0;
    return x.remainingAh > 1 ? x.remainingAh : x.soc / 100 * effCapacity;
  }

  double get usableAh => math.max(0, remainingAh - s.reservePct / 100 * effCapacity);
  double get rangeKm => usableAh * kmPerAh;
  double get whPerKm => kmPerAh > 0 ? (d?.voltage ?? 78.0) / kmPerAh : 0;
  double get fullRangeKm => effCapacity * (1 - s.reservePct / 100) * kmPerAh;
  String get rangeBasis => kmPerAhMeasured
      ? 'From your last ${f0(math.min(loggedKm, 300))} km of driving'
      : 'Estimate. Accurate after 10 km of logged trips';

  double get efc => totalOutAh / effCapacity; // equivalent full cycles

  // charging live
  double get toFullAh => d == null ? 0 : (100 - d!.soc) / 100 * effCapacity;
  double get expectedTotalAh => chgAh + toFullAh;
  double? get etaMin {
    final x = d;
    if (x == null || x.current < 0.5) return null;
    return toFullAh / x.current * 60 * 1.1; // +10% for the taper at the end
  }

  // resistance
  double? get packIrMilli => ir.isEmpty ? null : median(ir.reversed.take(30).map((e) => e.rMilli).toList());

  List<double> get cellIrMilli {
    final rec = ir.reversed.where((e) => e.cellsMilli.isNotEmpty).take(40).toList();
    if (rec.isEmpty) return [];
    final n = rec.first.cellsMilli.length;
    final same = rec.where((e) => e.cellsMilli.length == n).toList();
    return List<double>.generate(n, (k) => median(same.map((e) => e.cellsMilli[k]).toList()));
  }

  List<MapEntry<DateTime, double>> get irDaily {
    final m = <String, List<double>>{};
    final days = <String, DateTime>{};
    for (final e in ir) {
      final k = '${e.t.year}-${e.t.month}-${e.t.day}';
      (m[k] ??= []).add(e.rMilli);
      days[k] = DateTime(e.t.year, e.t.month, e.t.day);
    }
    final out = m.entries.map((en) => MapEntry(days[en.key]!, median(en.value))).toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return out;
  }

  // life
  ({double cycles, String basis}) get cyclesLeft {
    final used = math.max(efc, (d?.cycles ?? 0).toDouble());
    if (capPts.length >= 3) {
      final xs = capPts.map((r) => (r['efc'] as num).toDouble()).toList();
      final ys = capPts.map((r) => (r['ah'] as num).toDouble() / s.ratedAh).toList();
      if (xs.last - xs.first >= 20) {
        final mx = xs.reduce((a, b) => a + b) / xs.length, my = ys.reduce((a, b) => a + b) / ys.length;
        double sxy = 0, sxx = 0;
        for (var k = 0; k < xs.length; k++) {
          sxy += (xs[k] - mx) * (ys[k] - my);
          sxx += (xs[k] - mx) * (xs[k] - mx);
        }
        final slope = sxx > 0 ? sxy / sxx : 0.0;
        if (slope < 0) {
          final soh = (sohPct ?? 100) / 100;
          return (
            cycles: math.max(0.0, (soh - 0.8) / -slope),
            basis: 'Measured fade: ${f2(-slope * 1e4)}% per 100 cycles'
          );
        }
        return (cycles: math.max(0.0, s.ratedCycles - used), basis: 'No measurable fade yet; using cell rating');
      }
    }
    return (cycles: math.max(0.0, s.ratedCycles - used), basis: 'Cell rating (${f0(s.ratedCycles)}) minus cycles used');
  }

  Future<void> wipe() async {
    await db.wipe();
    ir.clear();
    chgCurve.clear();
    totalOutAh = totalOutWh = totalInWh = netAhSinceFull = 0;
    fullAnchor = false;
    await refresh();
  }
}
