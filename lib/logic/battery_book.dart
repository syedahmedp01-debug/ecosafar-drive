import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../bms/jk_protocol.dart';
import '../core/clock.dart';
import '../core/format.dart';
import '../core/mathx.dart';
import '../data/config.dart';
import '../data/db.dart';
import 'battery_analysis.dart';

/// All cells at one percent of charge.
class CellRow {
  final int t, soc, shown;
  final double i;
  final double? temp;
  final List<double> v, ir;
  const CellRow(this.t, this.soc, this.shown, this.i, this.temp, this.v, this.ir);

  double get lo => v.reduce((a, b) => a < b ? a : b);
  double get hi => v.reduce((a, b) => a > b ? a : b);

  static List<double> _list(Object? s) =>
      s is String && s.isNotEmpty ? [for (final x in s.split(',')) double.tryParse(x) ?? 0] : const [];

  static CellRow fromRow(Map<String, Object?> r) => CellRow(
      (r['t'] as num).toInt(), (r['soc'] as num).toInt(), (r['shown'] as num?)?.toInt() ?? 0, (r['i'] as num?)?.toDouble() ?? 0,
      (r['temp'] as num?)?.toDouble(), _list(r['v']), _list(r['ir']));
}

/// Resistance at one percent of charge (from real load steps at that percent).
class IrAtSoc {
  final int soc, n;
  final double pack; // mΩ at 25 °C
  final List<double> cells;
  const IrAtSoc(this.soc, this.n, this.pack, this.cells);

  /// The middle value of all measurements at each percent.
  static List<IrAtSoc> group(Iterable<(int soc, double r25, List<double> cells)> all) {
    final by = <int, List<(int, double, List<double>)>>{};
    for (final x in all) {
      (by[x.$1] ??= []).add(x);
    }
    final out = <IrAtSoc>[];
    for (final e in by.entries) {
      final cells = [for (final x in e.value) if (x.$3.isNotEmpty) x.$3];
      final n = cells.isEmpty ? 0 : cells.first.length;
      out.add(IrAtSoc(e.key, e.value.length, median(e.value.map((x) => x.$2)),
          [for (var k = 0; k < n; k++) median(cells.where((c) => c.length == n).map((c) => c[k]))]));
    }
    return out..sort((a, b) => a.soc.compareTo(b.soc));
  }
}

/// The battery's memory: keeps one small summary per day of readings, works out the true figures
/// ([BatteryAnalysis]) in the background, and corrects the BMS's percentage live.
class BatteryBook extends ChangeNotifier {
  final Db db;
  final AppConfig cfg;
  BatteryBook(this.db, this.cfg);

  /// Set by the engine: what the analysis needs to know about now.
  double Function() cycles = () => 0;
  int? Function() bmsSoh = () => null;
  double Function() nominalAh = () => 0;
  int? Function() shownSoc = () => null;
  bool Function() charging = () => false;

  /// The latest figures, or null until the first run is done.
  BatteryAnalysis? now;

  /// Times this phone was not recording, and why (newest first).
  List<Gap> stops = const [];

  /// The phone's own reason for each of [stops].
  List<String> stopWhy = const [];

  /// How long the last run took.
  Duration took = Duration.zero;

  /// Days of old readings still to be summarised (after an update of the app).
  int daysLeft = 0;
  DateTime? doneAt;

  // figures of the last run, kept across restarts of the app
  double _offset = 0;
  int? _realAh, _minAh;
  String _confidence = 'none';

  int? get realAh => now?.capacity.realAh ?? _realAh;
  int? get minAh => now?.capacity.minAh ?? _minAh;
  String get confidence => now?.capacity.confidence ?? _confidence;

  /// How far the BMS's % is from the counted charge (0 or negative).
  double get offset => _offset;

  /// The corrected percentage for what the BMS shows now.
  double real(num shown) => clampD(shown + _offset, 0, 100);

  final Map<String, String> _days = {}; // finished days, encoded
  DayDeriver _today = DayDeriver();
  String _dayKey = '';
  bool _again = false, _loaded = false;
  Future<void>? _running;

  /// Nothing is read or written (demo mode, tests without a database).
  bool memoryOnly = false;

  Future<void> load() async {
    try {
      final s = await db.get('analysis');
      if (s != null) {
        final m = jsonDecode(s) as Map<String, dynamic>;
        _offset = (m['off'] as num?)?.toDouble() ?? 0;
        _realAh = (m['real_ah'] as num?)?.toInt();
        _minAh = (m['min_ah'] as num?)?.toInt();
        _confidence = '${m['conf'] ?? 'none'}';
      }
    } catch (_) {}
    for (final r in await db.query('derived')) {
      if (r['v'] == DayDerived.version && r['data'] is String) _days['${r['day']}'] = r['data'] as String;
    }
    // today's readings so far
    final t = clockNow();
    _dayKey = dayKey(t);
    final from = DateTime(t.year, t.month, t.day).millisecondsSinceEpoch;
    _days.remove(_dayKey);
    _today = await _derive(from, from + 86400000);
    _loaded = true;
  }

  static const _cols = ['t', 'v', 'i', 'soc', 'cmin', 'cmax', 'temp', 'spd', 'lat', 'lon'];

  /// Reads one day in small pages, with pauses, so the screen stays smooth on a slow phone.
  Future<DayDeriver> _derive(int from, int to, {bool gentle = false}) async {
    final d = DayDeriver();
    var after = from - 1;
    while (true) {
      final rows = await db.query('samples',
          columns: _cols, where: 't > ? AND t < ?', whereArgs: [after, to], orderBy: 't', limit: 800);
      for (final r in rows) {
        final s = Smp.fromRow(r);
        if (s != null) d.add(s);
      }
      if (rows.length < 800) break;
      after = (rows.last['t'] as num).toInt();
      if (gentle) await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    return d;
  }

  /// Summarises old days that have readings but no summary yet (once, after the update to v3).
  Future<void> catchUp() async {
    final r = await db.raw('SELECT MIN(t) AS a FROM samples');
    final first = (r.first['a'] as num?)?.toInt();
    if (first == null) {
      await run();
      return;
    }
    final today = clockNow();
    final todo = <String>[];
    final a = DateTime.fromMillisecondsSinceEpoch(first);
    for (var d = DateTime(today.year, today.month, today.day - 1);
        !d.isBefore(DateTime(a.year, a.month, a.day)) && todo.length < 400;
        d = DateTime(d.year, d.month, d.day - 1)) {
      if (!_days.containsKey(dayKey(d))) todo.add(dayKey(d));
    }
    daysLeft = todo.length;
    if (todo.length > 1) notifyListeners();
    var n = 0;
    for (final day in todo) {
      final d = dayFromKey(day);
      final from = d.millisecondsSinceEpoch, to = DateTime(d.year, d.month, d.day + 1).millisecondsSinceEpoch;
      final dv = await _derive(from, to, gentle: true);
      await _store(day, dv.snapshot());
      if (!memoryOnly && dv.count > 0) await db.db.rawUpdate('UPDATE daily SET max_delta = ? WHERE day = ?', [dv.spread, day]);
      daysLeft--;
      // show the newest days first, the rest as they come
      if (++n == 14 || n % 30 == 0) await run();
    }
    daysLeft = 0;
    await run();
  }

  Future<void> _store(String day, DayDerived d) async {
    final data = d.encode();
    _days[day] = data;
    if (!memoryOnly) await db.db.rawInsert('INSERT OR REPLACE INTO derived(day, v, data) VALUES(?, ?, ?)', [day, DayDerived.version, data]);
  }

  /// One new reading (called for every stored sample, in time order).
  void add(Smp s) {
    final day = dayKey(DateTime.fromMillisecondsSinceEpoch(s.t));
    if (day != _dayKey) {
      if (_dayKey.isNotEmpty && _today.count > 0) {
        final old = _dayKey, snap = _today.snapshot();
        unawaited(_store(old, snap).then((_) => run()));
      }
      _dayKey = day;
      _today = DayDeriver();
    }
    final p = _today.last;
    _today.add(s);
    // the percentage jumped: find out at once whether the charge backs it
    if (p != null && s.soc - p.soc >= 3) unawaited(run());
  }

  /// Times with no battery current on these days (GPS wandering then is not driving).
  List<List<int>> stillOfDays(Iterable<String> keys) => [
        for (final k in keys)
          if (k == _dayKey) ..._today.snapshot().still else if (_days[k] != null) ...?DayDerived.decode(_days[k]!)?.still
      ];

  /// Times with readings on one day (pauses up to 10 minutes are joined).
  List<(int, int)> recorded(String day) {
    final d = day == _dayKey ? _today.snapshot() : (_days[day] == null ? null : DayDerived.decode(_days[day]!));
    final out = <(int, int)>[];
    for (final r in d?.rows ?? const <BatRow>[]) {
      if (out.isNotEmpty && r.t - out.last.$2 <= 600000) {
        out[out.length - 1] = (out.last.$1, r.t);
      } else {
        out.add((r.t, r.t));
      }
    }
    return out;
  }

  AnalysisInput _input(List<Gap> stops) => AnalysisInput(
        days: {..._days, if (_today.count > 0) _dayKey: _today.snapshot().encode()},
        nominalAh: nominalAh() > 10 ? nominalAh() : cfg.ratedAh,
        claimedAh: cfg.ratedAh,
        bmsSoh: (bmsSoh() ?? 0).toDouble(),
        cycles: cycles(),
        ratedCycles: cfg.ratedCycles,
        conversionMs: parseDate(cfg.conversionDate)?.millisecondsSinceEpoch,
        now: math.max(clockNow().millisecondsSinceEpoch, memoryOnly ? _today.last?.t ?? 0 : 0), // the simulated car's clock runs faster
        shownSoc: shownSoc(),
        charging: charging(),
        stops: stops,
      );

  static DateTime? parseDate(String s) {
    final d = DateTime.tryParse(s.trim());
    if (d != null) return d;
    final m = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$').firstMatch(s.trim());
    return m == null ? null : DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  }

  /// Works everything out again, in the background. Calls while it runs are joined into one more run.
  /// The future ends when figures that include everything known at the time of the call are ready.
  Future<void> run() {
    if (!_loaded && !memoryOnly) return Future.value();
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _work().whenComplete(() => _running = null);
  }

  Future<void> _work() async {
    try {
      do {
        _again = false;
        final ev = memoryOnly
            ? const <Map<String, Object?>>[]
            : await db.query('events', where: "type = 'app_stopped'", orderBy: 't DESC', limit: 500);
        stops = stopsFromEvents(ev);
        stopWhy = [for (final e in ev) RegExp(r'\)?: (.*?)(\. Back by|$)').firstMatch('${e['detail'] ?? ''}')?[1] ?? ''];
        final x = _input(stops);
        final sw = Stopwatch()..start();
        final r = await compute2(analyse, x);
        took = sw.elapsed;
        now = r;
        doneAt = clockNow();
        _offset = r.soc.now;
        _realAh = r.capacity.realAh;
        _minAh = r.capacity.minAh;
        _confidence = r.capacity.confidence;
        if (!memoryOnly) {
          await db.set('analysis', jsonEncode({'off': r2(_offset), 'real_ah': _realAh, 'min_ah': _minAh, 'conf': _confidence}));
        }
        notifyListeners();
      } while (_again);
    } catch (e) {
      debugPrint('BOOK: analysis failed: $e');
    }
  }

  /// Runs again when the last figures are older than [age].
  void refreshIfOlder(Duration age) {
    if (doneAt == null || clockNow().difference(doneAt!) > age) unawaited(run());
  }

  // ---------------------------------------------------------------- every cell at every percent

  int _cellSoc = -1;
  bool _cellLow = false;
  DateTime? _cellAt;

  /// Stores all cells once per percent, and again when the current is lower (a truer voltage).
  void cellReading(BmsData x, List<double> ir) {
    final soc = real(x.soc).round(), low = x.current.abs() < kLowAmps;
    final better = low && !_cellLow;
    final again = low && _cellAt != null && x.t.difference(_cellAt!).inHours >= 6;
    if (soc == _cellSoc && !better && !again) return;
    _cellSoc = soc;
    _cellLow = low;
    _cellAt = x.t;
    final row = {
      't': x.t.millisecondsSinceEpoch,
      'soc': soc,
      'shown': x.soc,
      'i': x.current,
      'temp': x.battTemp,
      'v': [for (final v in x.cells) v.toStringAsFixed(3)].join(','),
      'ir': [for (final r in ir) r.toStringAsFixed(2)].join(','),
    };
    if (memoryOnly) {
      demoCells[soc] = CellRow.fromRow(row);
    } else {
      unawaited(db.insert('cells', row));
    }
  }

  final Map<int, CellRow> demoCells = {};

  /// The newest reading at each percent; one at low current is preferred.
  Future<List<CellRow>> cellsByPercent() async {
    if (memoryOnly) return demoCells.values.toList()..sort((a, b) => a.soc.compareTo(b.soc));
    final out = <int, CellRow>{};
    for (final r in await db.raw('SELECT * FROM cells WHERE id IN (SELECT MAX(id) FROM cells GROUP BY soc)')) {
      final c = CellRow.fromRow(r);
      if (c.v.isNotEmpty) out[c.soc] = c;
    }
    for (final r in await db.raw('SELECT * FROM cells WHERE id IN (SELECT MAX(id) FROM cells WHERE ABS(i) < $kLowAmps GROUP BY soc)')) {
      final c = CellRow.fromRow(r);
      if (c.v.isNotEmpty) out[c.soc] = c;
    }
    return out.values.toList()..sort((a, b) => a.soc.compareTo(b.soc));
  }

  /// All stored readings at one percent, newest first (how a cell changed over time).
  Future<List<CellRow>> historyAt(int soc) async => [
        for (final r in await db.query('cells', where: 'soc = ?', whereArgs: [soc], orderBy: 't DESC', limit: 200)) CellRow.fromRow(r)
      ];

  /// Resistance at each percent, from load steps of the last 120 days.
  Future<List<IrAtSoc>> irByPercent() async {
    final from = clockNow().subtract(const Duration(days: 120)).millisecondsSinceEpoch;
    return IrAtSoc.group([
      for (final r in await db.query('ir', where: 't > ? AND soc IS NOT NULL', whereArgs: [from], orderBy: 't DESC', limit: 4000))
        ((r['soc'] as num).toInt(), ((r['r25'] ?? r['r']) as num).toDouble(), CellRow._list(r['cells']))
    ]);
  }

  /// Forgets everything (demo mode starts or stops, or the data was wiped).
  void clear() {
    now = null;
    _days.clear();
    _today = DayDeriver();
    _dayKey = '';
    _offset = 0;
    _realAh = _minAh = null;
    _confidence = 'none';
    demoCells.clear();
    _cellSoc = -1;
  }
}

/// `Isolate.run`, or the same thing here where isolates are not available (tests with fake time).
bool kInlineCompute = false;
Future<R> compute2<Q, R>(R Function(Q) f, Q x) => kInlineCompute ? Future.sync(() => f(x)) : Isolate.run(() => f(x));
