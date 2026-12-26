import 'package:ecosafar_admin/analysis.dart';
import 'package:ecosafar_admin/api.dart';
import 'package:flutter_test/flutter_test.dart';

const t0 = 1.7e12;

/// One point every 5 s going north; 0.001° of latitude is about 111 m.
List<double> p(int i, double lat, double kmh) => [t0 + i * 5000, lat, 73.0, kmh];

Car car(Map<String, dynamic> status, {Map<String, dynamic> device = const {}, String id = 'ES-01', Map<String, dynamic>? summary}) =>
    Car.from({'vehicle': id, 'device': device, 'status': status, 'seen': DateTime.now().millisecondsSinceEpoch, 'summary': summary});

void main() {
  test('speed bands', () {
    expect([0.0, 29.9, 30.0, 60.0, 89.0, 90.0, 200.0].map(speedBand), [0, 0, 1, 2, 2, 3, 3]);
  });

  test('a route is drawn as one line per colour and not across a gap or a jump', () {
    final t = Track([p(0, 33.6, 20), p(1, 33.6003, 20), p(2, 33.6008, 50), p(3, 33.6014, 50), p(4, 34.6, 50), p(5, 34.6005, 50)]);
    expect(t.breaks, {4});
    final runs = t.runs();
    expect(runs.map((r) => (r.from, r.to)), [(0, 1), (1, 3), (4, 5)]);
    expect(t.km, closeTo(0.21, 0.02));
    expect(Track([]).runs(), isEmpty);
    expect(Track([p(0, 33.6, 20)]).km, 0);
  });

  test('hard braking counts one stop once and ignores GPS errors', () {
    final t = Track([
      for (final (i, v) in [60.0, 48.0, 36.0, 24.0, 24.0, 24.0, 24.0, 90.0, 0.0].indexed) [t0 + i * 1000, 33.6 + i * 0.0001, 73, v]
    ]);
    expect(t.hardBraking(), [1]);
  });

  test('a single far GPS point is held back, a confirmed move is shown', () {
    final f = JumpFilter();
    expect(f.accept(33.6, 73, t0), isTrue);
    expect(f.accept(34.6, 73, t0 + 10000), isFalse);
    expect(f.accept(33.601, 73, t0 + 20000), isTrue);
    expect(f.accept(34.6, 73, t0 + 30000), isFalse);
    expect(f.accept(34.6005, 73, t0 + 40000), isTrue);
  });

  test('charging curve is split at gaps', () {
    final c = ChargeCurve.from({
      'points': [
        [t0, 50, 79, 30, 3.3, 3.31, 25, 50],
        [t0 + 60000, 51, 79, 30, 3.3, 3.31, 25, 51],
        [t0 + 900000, 60, 80, 30, 3.33, 3.36, 27, 66],
        [t0 + 960000, null, 80, 30],
      ],
      'gaps': [
        {'from': t0 + 60000, 'to': t0 + 900000, 'why': 'phone off'}
      ],
    });
    expect(c.lines(1).map((l) => l.length), [2, 1]);
    expect(c.missing.inMinutes, 14);
    expect(c.bmsDiffers, isTrue);
  });

  test('CO₂ is the driver app\'s estimate', () {
    expect(co2Saved(140, 10), closeTo(23.1 - 4.5, 1e-9));
    expect(lifetime(car({'energy_kwh': 100, 'wh_km': 100}))!.km, 1000);
    expect(lifetime(car({'energy_kwh': 100})), isNull);
  });

  test('checks: worst first, and only good when nothing is wrong', () {
    expect(checks(car({'soc': 80})).single.level, Level.good);
    final l = checks(car({'soc': 10, 'alarms': 'Cell over-voltage', 'delta_mv': 60, 'batt_temp': 30}));
    expect(l.first.title, 'BMS alarm');
    expect(l.map((f) => f.level), containsAllInOrder([Level.act, Level.watch, Level.watch]));
    expect(l.any((f) => f.level == Level.good), isFalse);
  });

  test('checks: false full charge, wrong capacity, the same BMS twice', () {
    final a = car({'soc': 100, 'capacity_ah': 185}, device: {'bms_id': 'X1'});
    final b = car({}, device: {'bms_id': 'X1'}, id: 'ES-02');
    final titles = checks(a, fleet: [
      a,
      b
    ], analysis: {
      'soc': {'shown': 100, 'settled': 84},
      'capacity': {'app_wrong': true, 'app_note': 'wrong'},
    }).map((f) => f.title);
    expect(titles, containsAll(['Battery % is not true yet', 'The app\'s capacity is wrong', 'Same battery as ES-02']));
    expect(sameBattery(car({}), [a, b]), isEmpty);
  });

  test('the real % is shown only when it clearly differs', () {
    expect(car({'soc': 100}, summary: {'soc_settled': 84}).realSoc, 84);
    expect(car({'soc': 84}, summary: {'soc_settled': 83}).realSoc, isNull);
    expect(car({'soc': 84}).realSoc, isNull);
  });

  test('cells by battery %', () {
    final m = SocMap.from({
      'rows': [
        {'soc': 90, 'v_lo': 3.33, 'v_hi': 3.34, 'cells': [3.33, 3.34], 'ir': [0.3, 0.5]},
        {'soc': 20, 'v_lo': 3.2, 'v_hi': 3.22, 'cells': null, 'ir': null},
        {'soc': 22, 'v_lo': 3.21, 'v_hi': 3.23},
      ],
      'cells': [
        {'cell': 1, 'low_mv': -45, 'high_mv': 2, 'ir': 0.3},
        {'cell': 2, 'low_mv': null, 'high_mv': 60},
      ],
    });
    expect(m.rows.map((r) => r.soc), [20, 22, 90]);
    expect(m.line((r) => r.lo).map((l) => l.length), [2, 1]);
    expect(m.nearest(80).irAvg, closeTo(0.4, 1e-9));
    expect(m.rows.first.irAvg, isNull);
    expect(m.cells.map((c) => c.worst), [45, 60]);
  });

  test('daily %: counted days win over estimated ones', () {
    final d = dailyPercent([
      {'day': '2026-12-02', 'used': 40, 'charged': 10}
    ], [
      {'day': '2026-12-02', 'kwh_out': 1, 'kwh_in': 0},
      {'day': '2026-12-01', 'kwh_out': 5, 'kwh_in': 10},
    ], 20);
    expect(d['2026-12-02'], (used: 40.0, charged: 10.0, estimate: false));
    expect(d['2026-12-01'], (used: 25.0, charged: 50.0, estimate: true));
  });

  test('false kilometres are taken out of the day', () {
    final at = DateTime(2026, 12, 2, 9).millisecondsSinceEpoch;
    final d = withoutFalseKm([
      {'day': '2026-12-02', 'km': 55, 'kwh_out': 1.3},
      {'day': '2026-12-01', 'km': 5},
    ], [
      {'start': at, 'km': 45, 'clean': {'km': 12, 'dropped': 3}},
      {'start': at, 'km': 10, 'clean': {'km': 9, 'ghost': true}},
      {'start': at, 'km': 3},
    ]);
    expect(d.map((x) => x['km']), [12, 5]);
    expect(d.first['kwh_out'], 1.3);
  });

  test('history is copied into the entry that still gets data', () {
    Car at(String id, int? hoursAgo) => Car.from({
          'vehicle': id, 'device': {'bms_id': 'X1'}, 'status': <String, dynamic>{},
          'seen': hoursAgo == null ? null : DateTime.now().subtract(Duration(hours: hoursAgo)).millisecondsSinceEpoch,
        });
    final old = at('A', 90), now = at('B', 1), never = at('C', null);
    for (final c in [old, now]) {
      final p = copyPair(c, [old, now])!;
      expect((p.from.id, p.to.id), ('A', 'B'));
    }
    expect(copyPair(never, [never, old])!.to.id, 'A');
    expect(copyPair(old, [old]), isNull);
    final c = CopyCount.from({'done': false, 'copied': {'trips': 1, 'daily': 2, 'files': 3}, 'already': {'trips': 4, 'files': 9}});
    expect((c.total, c.text, c.already, c.done), (6, '1 trip, 2 day totals, 3 log files', 4, false));
  });

  test('replies of an older server do not break anything', () {
    expect(Track.from({}).points, isEmpty);
    expect(ChargeCurve.from({}).points, isEmpty);
    expect(SocMap.from({}).rows, isEmpty);
    expect(car({}).summary, isNull);
    expect(dailyPercent([], [], null), isEmpty);
  });
}
