import 'package:ecosafar_admin/analysis.dart';
import 'package:ecosafar_admin/api.dart';
import 'package:ecosafar_admin/stats.dart';
import 'package:flutter_test/flutter_test.dart';

double ms(DateTime t) => t.millisecondsSinceEpoch.toDouble();
Map<String, dynamic> span(DateTime a, DateTime b, [Map<String, dynamic> more = const {}]) => {'start': ms(a), 'end': ms(b), ...more};
Car car(Map<String, dynamic> status, {DateTime? seen}) =>
    Car.from({'vehicle': 'ES-01', 'device': <String, dynamic>{}, 'status': status, 'seen': ms(seen ?? DateTime.now())});

void main() {
  final all = {for (final k in kNoticeKinds) k.$1};

  test('a charge over midnight is on both days, a false trip on none', () {
    final w = weekBlocks([
      span(DateTime(2026, 12, 26, 9), DateTime(2026, 12, 26, 10), {'clean': {'ghost': true}}),
      span(DateTime(2026, 12, 26, 12), DateTime(2026, 12, 26, 12, 30)),
    ], [span(DateTime(2026, 12, 25, 22), DateTime(2026, 12, 26, 3))], DateTime(2026, 12, 26, 18));
    expect(w.length, 7);
    expect(w[0].blocks, [(from: 0.0, to: 3.0, what: Act.charge), (from: 12.0, to: 12.5, what: Act.drive)]);
    expect(w[1].blocks, [(from: 22.0, to: 24.0, what: Act.charge)]);
  });

  test('driving minutes are split over the hours', () {
    final m = hourUse([span(DateTime(2026, 12, 21, 8, 45), DateTime(2026, 12, 21, 10, 15))]); // a Monday
    expect([m[0][8], m[0][9], m[0][10]], [15, 60, 15]);
    expect(busiest(m), (day: 0, hour: 9, minutes: 60.0));
    expect(busiest(hourUse([])), isNull);
  });

  test('one drive: moving, standing, stops and the hardest braking', () {
    const speeds = [0.0, 18.0, 36.0, 36.0, 18.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 18.0, 36.0];
    final t = Track([for (final (i, v) in speeds.indexed) [1.7e12 + i * 2500, 33.6 + i * 0.0001, 73.0, v]]);
    final s = DriveStats.of(t);
    expect(s.stops, 1);
    expect(s.standing.inSeconds, 13);
    expect(s.moving.inSeconds + s.standing.inSeconds, closeTo(30, 1));
    expect(s.brake, closeTo(2, 0.01));
    expect(s.bands.reduce((a, b) => a + b), closeTo(17.5, 0.01));
  });

  test('driving score needs 10 km and falls with hard braking', () {
    expect(driving([{'km': 5, 'harsh': 0}]), isNull);
    expect(driving([{'km': 50, 'harsh': 0, 'max_spd': 60}])!.score, 100);
    expect(driving([{'km': 50, 'harsh': 20, 'max_spd': 60}])!.score, 68);
  });

  test('the parts of the energy add up to the socket', () {
    final f = energyFlow({'kwh_used': 9.2, 'grid_kwh': 10, 'brake_pct': 10})!;
    expect(f.charger + f.brakes + f.driving, closeTo(10, 1e-9));
    expect(energyFlow(null), isNull);
  });

  test('a month holds only its own days and copies as a table', () {
    final r = MonthReport.of(DateTime(2026, 2), [
      {
        'vehicle': {'vehicle': 'ES-01', 'device': {'customer': 'A\tB'}},
        'daily': [
          {'day': '2026-02-28', 'km': 40, 'kwh_out': 4},
          {'day': '2026-03-01', 'km': 99, 'kwh_out': 9},
        ],
        'trips': [],
      }
    ]);
    expect(r.length, 28);
    expect(r.cars.single.km, 40);
    expect(r.cars.single.kmByDay.last, 40);
    final rows = r.table(265, 60).split('\n').map((l) => l.split('\t')).toList();
    expect(rows[1].length, rows[0].length);
    expect(rows[1][6], '100');
  });

  test('a notice comes once, when something changes', () {
    final now = DateTime.now();
    final before = noticeState([car({'soc': 50})], 0, now);
    expect(notices(null, [car({'soc': 10})], 0, now, all), isEmpty);
    final hot = [car({'soc': 50, 'batt_temp': 55})];
    expect(notices(before, hot, 1, now, all).map((x) => x.kind), ['hot', 'phone']);
    expect(notices(noticeState(hot, 1, now), hot, 1, now, all), isEmpty);
    expect(notices(before, hot, 1, now, {'low'}), isEmpty);
    expect(notices(before, [car({'soc': 50}, seen: now.subtract(const Duration(days: 3)))], 0, now, all).map((x) => x.kind), ['silent']);
  });
}
