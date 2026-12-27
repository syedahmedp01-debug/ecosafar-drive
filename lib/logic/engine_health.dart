part of 'engine.dart';

/// Raise when the check of finished trips changes: old trips are then checked again.
const int kTripCheck = 2;

/// Kilometres without energy: the battery shows that the car hardly moved (the GPS was wrong).
bool isGhost(double km, double wh) => km >= 1 && wh / km < 25;

/// Battery health, energy left, range, resistance and savings.
extension EngineHealth on Engine {
  // ---- capacity and health ----

  /// Real capacity in Ah, counted between full and nearly empty (null until it was measured once,
  /// on this phone or, for a car with several phones, by EcoSafar's server).
  double? get capacityAh => (book.realAh ?? cloudRealAh)?.toDouble();

  /// Measured health in % of the battery that was sold.
  double? get sohPct => capacityAh == null ? null : clampD(capacityAh! / cfg.ratedAh * 100, 0, 110);

  /// The health to show: EcoSafar's own correction if there is one (always marked as such), else
  /// the measured one.
  double? get shownSoh => ownerSoh?.value ?? sohPct;

  /// What the battery can really hold; the rating until it was measured.
  double get effCapacity => capacityAh ?? (ownerSoh != null ? cfg.ratedAh * ownerSoh!.value / 100 : cfg.ratedAh);

  double get remainingAh => (soc ?? 0) / 100 * effCapacity;
  double get toFullAh => d == null ? 0 : math.max(0, effCapacity - remainingAh);

  /// Minutes until the battery reaches [target] %: steady to about 95 %, then slowly less current.
  double? etaTo(double target) {
    final x = d, now = soc;
    if (x == null || now == null || x.current < 0.5) return null;
    if (now >= target) return 0;
    final cap = effCapacity;
    final iCc = math.max(x.current, chgMaxA * 0.9);
    var minutes = 0.0;
    if (now < 95) minutes += (math.min(95, target) - now) / 100 * cap / iCc * 60;
    if (target > 95) minutes += (target - math.max(now, 95)) / 100 * cap / math.max(1.0, iCc * 0.35) * 60;
    return minutes;
  }

  double? get etaMin => etaTo(100);

  /// The time at the car: the clock, or the simulated car's own time.
  DateTime get carTime => persist ? clockNow() : d?.t ?? clockNow();

  Future<List<IrAtSoc>> irByPercent() async =>
      persist ? await book.irByPercent() : IrAtSoc.group([for (final x in ir) if (x.soc != null) (x.soc!, x.r25Milli, x.cellsMilli)]);

  /// The counted percentage for one the BMS showed at time [t] (ms).
  int realSocAt(num shown, int t) => (book.now?.soc.real(shown, t) ?? shown.toDouble()).round();

  /// While the phone is away from the charging car: about how full it is by now (an estimate).
  double? get awaySoc {
    final a = away;
    if (a == null || a.amps < 1) return null;
    final h = clockNow().difference(a.since).inSeconds / 3600;
    return math.min(100, a.soc + a.amps * 0.95 * h / effCapacity * 100);
  }

  // ---- internal resistance from load steps, normalised to 25 °C ----
  void _detectIr(BmsData p, BmsData x, double dt) {
    if (dt > (x.demo ? 10 : 2.5)) return;
    final dI = x.current - p.current;
    if (dI.abs() < 30 || x.soc < 5 || x.soc > 97) return;
    final r = (x.voltage - p.voltage) / dI;
    if (r <= 0.002 || r > 0.3) return;
    final temp = clampD(x.battTemp ?? 25, 0, 45);
    // LiFePO4 resistance rises roughly 1.5 % per °C below 25 °C.
    final r25 = r / (1 + 0.015 * (25 - temp));
    final cells = <double>[];
    if (x.cells.length == p.cells.length) {
      for (var k = 0; k < x.cells.length; k++) {
        cells.add(clampD((x.cells[k] - p.cells[k]) / dI * 1000, 0, 20));
      }
    }
    final at = book.real(x.soc).round();
    final e = IrEvent(x.t, r * 1000, r25 * 1000, temp, cells, at);
    ir.add(e);
    _cellIr = null;
    if (ir.length > 3000) ir.removeAt(0);
    if (persist) {
      db.insert('ir', {
        't': x.t.millisecondsSinceEpoch,
        'r': e.rMilli,
        'r25': e.r25Milli,
        'temp': temp,
        'cells': cells.map((c) => c.toStringAsFixed(3)).join(','),
        'soc': at,
        'i': dI,
      });
    }
  }

  double? get packIrMilli => ir.isEmpty ? null : median(ir.reversed.take(30).map((e) => e.r25Milli));

  /// Each cell's resistance: the middle of its last 40 load steps (kept until a new one comes).
  List<double> get cellIrMilli {
    final have = _cellIr;
    if (have != null) return have;
    final rec = ir.reversed.where((e) => e.cellsMilli.isNotEmpty).take(40).toList();
    if (rec.isEmpty) return _cellIr = const [];
    final n = rec.first.cellsMilli.length;
    final same = rec.where((e) => e.cellsMilli.length == n).toList();
    return _cellIr = List<double>.generate(n, (k) => median(same.map((e) => e.cellsMilli[k])));
  }

  List<MapEntry<DateTime, double>> get irDaily {
    final m = <String, List<double>>{};
    for (final e in ir) {
      (m[dayKey(e.t)] ??= []).add(e.r25Milli);
    }
    return m.entries.map((en) => MapEntry(dayFromKey(en.key), median(en.value))).toList()
      ..sort((a, b) => a.key.compareTo(b.key));
  }

  void _lowCell(BmsData x, DateTime t) {
    if (x.soc > 30 || x.current > -5) return;
    if (_lastLowCell != null && t.difference(_lastLowCell!).inSeconds < 60) return;
    _lastLowCell = t;
    if (lowCellCount.length != x.cells.length) lowCellCount = List.filled(x.cells.length, 0);
    lowCellCount[x.minIdx]++;
  }

  /// The cell that is most often the lowest when the battery is low, or null.
  int? get weakestCell {
    if (lowCellCount.isEmpty) return null;
    final total = lowCellCount.reduce((a, b) => a + b);
    if (total < 20) return null;
    var best = 0;
    for (var i = 1; i < lowCellCount.length; i++) {
      if (lowCellCount[i] > lowCellCount[best]) best = i;
    }
    return lowCellCount[best] / total > 0.4 ? best : null;
  }

  double get weakestShare {
    final w = weakestCell;
    return w == null ? 0 : lowCellCount[w] / lowCellCount.reduce((a, b) => a + b);
  }

  // ---- range ----
  double get usableAh => math.max(0, remainingAh - cfg.reservePct / 100 * effCapacity);
  double get usableWh => usableAh * cfg.nominalPackV;
  double get rangeKm => usableWh / whKmNow;

  /// Wh/km the range is worked out with: what this car usually needs and, more with every kilometre, what the
  /// journey under way needs. A motorway day costs more than a week in town, and nobody should learn that at its end.
  double get whKmNow {
    final (km, wh) = _journey;
    if (km < 1) return whPerKm;
    final usual = whKmMeasured ? 15.0 : 10.0; // so many kilometres of the journey count as much as the usual figure
    // a long way down has an end: never much better than usual
    return math.max(whPerKm * 0.85, (whPerKm * usual + wh) / (usual + km));
  }

  /// Kilometres and Wh of the running trip and of those shortly before it: after a tea break it is still the same journey.
  (double, double) get _journey {
    var km = 0.0, wh = 0.0;
    var from = carTime.millisecondsSinceEpoch;
    void add(double k, double w) {
      if (k < 1 || w / k > 400) return; // without GPS the kilometres are missing
      km += k;
      wh += w;
    }

    if (tripActive) {
      add(tripKm, tripNetWh);
      from = tripStart?.millisecondsSinceEpoch ?? from;
    }
    for (final t in trips) {
      final start = (t['start_t'] as num?)?.toInt(), end = (t['end_t'] as num?)?.toInt();
      if (start == null || end == null) continue; // the running one
      if (from - end > 2 * 3600000) break;
      add(Engine.kmOf(t), ((t['wh'] as num?) ?? 0).toDouble());
      from = start;
    }
    return (km, wh);
  }

  double get fullRangeKm => whPerKm > 0 ? effCapacity * (1 - cfg.reservePct / 100) * cfg.nominalPackV / whPerKm : 0;
  double get kmPerAh => whPerKm > 0 ? cfg.nominalPackV / whPerKm : 0;

  double? binWhKm(int bin) {
    final b = speedBins[bin];
    // less than 40 Wh/km on average is no driving: such figures come from GPS errors
    if (b == null || b[0] < 3 || b[1] / b[0] < 40) return null;
    return math.min(500, b[1] / b[0]);
  }

  double? rangeAtBin(int bin) {
    final w = binWhKm(bin);
    return w == null ? null : usableWh / w;
  }

  /// Wh/km at a speed: measured for this car where there is enough data, else what the range is worked out with.
  double whKmAt(double kmh) => binWhKm(math.min(4, kmh ~/ 20)) ?? whKmNow;

  /// Where [whKmAt] comes from, in words.
  String whKmBasis(double kmh) {
    if (binWhKm(math.min(4, kmh ~/ 20)) != null) return 'measured on this car at about ${f0(kmh)} km/h';
    final now = _journey.$1 >= 1;
    return whKmMeasured
        ? (now ? 'from your average and this journey' : 'your average so far')
        : (now ? 'from this journey and the usual figure for such a car' : 'the usual figure for such a car, until the app knows yours');
  }

  /// The percentage left after [km] more kilometres at about [kmh].
  double arriveWith(double km, double kmh) =>
      (soc ?? 0) - km * whKmAt(kmh) / (effCapacity * cfg.nominalPackV) * 100;

  /// Wh/km over the last [km] kilometres of driving (null with too little data).
  double? recentWhKm(double km) {
    final n = math.min(recentUse.length, (km * 2).round());
    if (n < 4) return null;
    return recentUse.sublist(recentUse.length - n).reduce((a, b) => a + b) / n;
  }

  /// Minutes left at the current power draw.
  double? get minutesLeftNow {
    final x = d;
    if (x == null || x.powerKw > -0.3) return null;
    return usableWh / 1000 / (-x.powerKw) * 60;
  }

  String get rangeBasis => whKmMeasured
      ? 'From your last ${f0(math.min(loggedKm, 1000))} km'
      : 'Estimate. Learns your driving in the first 10 km';

  // ---- life ----
  double get efc => totalOutAh / effCapacity;

  double get cyclesUsed => math.max(efc, (d?.cycles ?? 0).toDouble());

  ({double cycles, String basis}) get cyclesLeft {
    final tests = book.now?.capacity.tests ?? const <CapTest>[];
    if (tests.length >= 4) {
      final days = [for (final t in tests) (t.to - tests.first.to) / 86400000];
      if (days.last >= 60) {
        final fit = linearFit(days, [for (final t in tests) t.ah / cfg.ratedAh]);
        final perDay = cyclesPerDay;
        if (fit != null && fit.b < 0 && perDay > 0.05) {
          final fade = -fit.b / perDay; // of the rating, per full cycle
          return (
            cycles: math.max(0.0, ((sohPct ?? 100) / 100 - 0.8) / fade),
            basis: 'Measured fade ${f2(fade * 1e4)}% per 100 cycles'
          );
        }
      }
    }
    return (cycles: math.max(0.0, cfg.ratedCycles - cyclesUsed), basis: 'Cell rating (${f0(cfg.ratedCycles)}) minus cycles used');
  }

  /// Average full cycles per day over the last 30 days of data.
  double get cyclesPerDay {
    final rows = daily.take(30).toList();
    if (rows.isEmpty) return 0;
    final wh = rows.fold<double>(0, (a, r) => a + (r['out_wh'] as num).toDouble());
    return wh / 1000 / cfg.ratedKwh / rows.length;
  }

  // ---- summaries ----

  /// Totals of the last [days] days (0 = everything), without kilometres that the GPS made up.
  Summary summarize(int days, {int skip = 0}) {
    final s = Summary(cfg);
    final now = clockNow();
    final cut = days <= 0 ? '' : dayKey(DateTime(now.year, now.month, now.day - skip - days + 1));
    final last = dayKey(DateTime(now.year, now.month, now.day - skip));
    for (final r in daily) {
      final day = r['day'] as String;
      if (day.compareTo(cut) < 0 || (skip > 0 && day.compareTo(last) > 0)) continue;
      s.km += (r['km'] as num).toDouble();
      s.outWh += (r['out_wh'] as num).toDouble();
      s.inWh += (r['in_wh'] as num).toDouble();
      s.regenWh += (r['regen_wh'] as num).toDouble();
      s.driveS += (r['drive_s'] as num).toDouble();
      s.chargeS += (r['charge_s'] as num).toDouble();
      s.trips += (r['trips'] as num).toInt();
      s.days++;
    }
    for (final t in trips) {
      final day = dayKey(DateTime.fromMillisecondsSinceEpoch(t['start_t'] as int));
      if (day.compareTo(cut) < 0 || (skip > 0 && day.compareTo(last) > 0)) continue;
      if (t['ghost'] == 1) s.km -= ((t['km'] as num?) ?? 0).toDouble();
      s.brakeWh += ((t['brake_wh'] as num?) ?? 0).toDouble();
      if (t['brake_wh'] != null && t['ghost'] != 1) s.brakeOfWh += ((t['wh'] as num?) ?? 0).toDouble();
    }
    s.km = math.max(0, s.km);
    if (skip == 0) {
      // add what has not been flushed yet (it belongs to today)
      s.km += _openKm;
      s.outWh += _dOut;
      s.inWh += _dIn;
    }
    return s;
  }

  /// Where the energy of the last [days] days went, from every trip's distance, speed and braking.
  /// Tyres, air and brakes are worked out (see track.dart for the car's weight and drag), the rest
  /// is what the battery gave beyond that: motor, controller, gearbox and hills.
  EnergySplit energySplit(int days) {
    final from = clockNow().subtract(Duration(days: days)).millisecondsSinceEpoch;
    var tyres = 0.0, air = 0.0, brakes = 0.0, standing = 0.0, all = 0.0, regen = 0.0, km = 0.0;
    for (final t in trips) {
      if ((t['start_t'] as int) < from || t['brake_wh'] == null) continue;
      final k = Engine.kmOf(t), wh = ((t['wh'] as num?) ?? 0).toDouble();
      if (k < 0.5 || wh <= 0) continue;
      // speed changes on the way: the mean of the squares is about a fifth above the squared mean
      final v = clampD(((t['avg_spd'] as num?) ?? 0).toDouble(), 5, 110) / 3.6;
      tyres += kCarKg * 9.81 * kCarCrr * k * 1000 / 3600;
      air += (t['air_wh'] as num?)?.toDouble() ?? 0.6 * kCarCda * v * v * 1.2 * k * 1000 / 3600;
      standing += ((t['idle_wh'] as num?) ?? 0).toDouble();
      brakes += (t['brake_wh'] as num).toDouble();
      regen += ((t['regen_wh'] as num?) ?? 0).toDouble();
      all += wh;
      km += k;
    }
    return EnergySplit(tyres, air, brakes, standing, math.max(0, all - tyres - air - brakes - standing), regen, all, km);
  }

  /// Totals per calendar month, newest last.
  List<(DateTime, Summary)> months(int n) {
    final now = clockNow();
    final by = <String, Summary>{};
    for (final r in daily) {
      final s = by.putIfAbsent((r['day'] as String).substring(0, 7), () => Summary(cfg));
      s.km += (r['km'] as num).toDouble();
      s.outWh += (r['out_wh'] as num).toDouble();
      s.regenWh += (r['regen_wh'] as num).toDouble();
      s.days++;
    }
    for (final t in trips) {
      if (t['ghost'] != 1) continue;
      final s = by[dayKey(DateTime.fromMillisecondsSinceEpoch(t['start_t'] as int)).substring(0, 7)];
      if (s != null) s.km = math.max(0, s.km - ((t['km'] as num?) ?? 0).toDouble());
    }
    return [
      for (var i = n - 1; i >= 0; i--)
        () {
          final m = DateTime(now.year, now.month - i);
          return (m, by[dayKey(m).substring(0, 7)] ?? Summary(cfg));
        }()
    ];
  }

  double? get paybackMonths {
    if (cfg.conversionCost <= 0) return null;
    final s = summarize(30);
    if (s.days < 3 || s.saved <= 0) return null;
    return cfg.conversionCost / (s.saved / s.days * 30);
  }

  // ---- readings and tracks for the charts ----

  /// The stored readings between two times (every 10 s in use), thinned out to about [max].
  Future<List<Smp>> samplesBetween(int from, int to, {int max = 1500}) async {
    List<Smp> all;
    if (!persist) {
      all = [for (final s in demoSamples) if (s.t >= from && s.t <= to) s];
    } else {
      final n = (await db.raw('SELECT COUNT(*) AS n FROM samples WHERE t >= ? AND t <= ?', [from, to])).first['n'] as int? ?? 0;
      final step = math.max(1, n ~/ max);
      final rows = await db.raw(
          'SELECT t, v, i, soc, cmin, cmax, temp, spd, lat, lon FROM samples WHERE t >= ? AND t <= ?'
          '${step > 1 ? ' AND id % $step = 0' : ''} ORDER BY t LIMIT 6000',
          [from, to]);
      all = rows.map(Smp.fromRow).nonNulls.toList();
    }
    return all;
  }

  /// The GPS points of a stored trip.
  Future<List<TrackPoint>> trackOf(Map<String, Object?> t) async {
    final id = (t['id'] as num?)?.toInt() ?? 0;
    if (id < 0) return demoTracks[id] ?? const [];
    final rows = await db.query('gps',
        columns: ['t', 'lat', 'lon', 'spd', 'acc'], where: 'trip = ?', whereArgs: [id], orderBy: 't', limit: 20000);
    return rows.map(TrackPoint.fromRow).nonNulls.toList();
  }

  /// The cleaned track of a trip: GPS jumps out, standing still as one point.
  Future<CleanTrack> cleanTrackOf(Map<String, Object?> t) async {
    final pts = await trackOf(t);
    if (pts.length < 2) return CleanTrack(pts, const {}, 0);
    final still = book.stillOfDays({
      dayKey(DateTime.fromMillisecondsSinceEpoch(pts.first.t)),
      dayKey(DateTime.fromMillisecondsSinceEpoch(pts.last.t)),
    });
    return compute2(_cleanJob, (pts, still));
  }
}

CleanTrack _cleanJob((List<TrackPoint>, List<List<int>>) x) => cleanTrack(x.$1, x.$2);

/// Wh per use, see [EngineHealth.energySplit].
class EnergySplit {
  /// Wh. [standing] is measured; [tyres], [air] and [brakes] are worked out from the speed; [rest] is
  /// what the battery gave beyond that (motor, controller, gearbox, hills).
  final double tyres, air, brakes, standing, rest, regen, all, km;
  const EnergySplit(this.tyres, this.air, this.brakes, this.standing, this.rest, this.regen, this.all, this.km);
}
