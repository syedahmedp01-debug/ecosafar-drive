import 'dart:math' as math;

import 'analysis.dart';
import 'api.dart';
import 'core/format.dart';

/// More pure calculations: how a car is used, one drive in detail, months, and what to notify about.
/// No widgets and no network here; tested in test/stats_test.dart.

// ---------------------------------------------------------------- when the car is used

enum Act { drive, charge }

/// Part of a day, in hours from midnight.
typedef Block = ({double from, double to, Act what});

/// What the car did on each of the last [days] days, today first. A drive or charge over midnight is cut in two.
List<({DateTime day, List<Block> blocks})> weekBlocks(
    List<Map<String, dynamic>> trips, List<Map<String, dynamic>> sessions, DateTime now, {int days = 7}) {
  final out = [for (var i = 0; i < days; i++) (day: DateTime(now.year, now.month, now.day - i), blocks: <Block>[])];
  void add(Map<String, dynamic> x, Act what) {
    final s = asTime(x['start']), e = asTime(x['end']);
    if (s == null || e == null || !e.isAfter(s)) return;
    for (final d in out) {
      final next = DateTime(d.day.year, d.day.month, d.day.day + 1);
      if (!s.isBefore(next) || !e.isAfter(d.day)) continue;
      double h(DateTime t) => t.difference(d.day).inSeconds / 3600;
      d.blocks.add((from: math.max(0, h(s)), to: math.min(24, h(e)), what: what));
    }
  }

  for (final t in sessions) {
    add(t, Act.charge);
  }
  for (final t in trips) {
    if (asMap(t['clean'])?['ghost'] != true) add(t, Act.drive);
  }
  return out;
}

/// Driving minutes for each weekday (0 = Monday) and hour.
List<List<double>> hourUse(List<Map<String, dynamic>> trips) {
  final m = List.generate(7, (_) => List.filled(24, 0.0));
  for (final t in trips) {
    final s = asTime(t['start']), e = asTime(t['end']);
    if (s == null || e == null || asMap(t['clean'])?['ghost'] == true || e.difference(s).inHours > 12) continue;
    var at = s;
    while (at.isBefore(e)) {
      final next = DateTime(at.year, at.month, at.day, at.hour + 1);
      final to = next.isBefore(e) ? next : e;
      m[at.weekday - 1][at.hour] += to.difference(at).inSeconds / 60;
      at = to;
    }
  }
  return m;
}

/// The weekday and hour the car is driven most, or null while there is too little.
({int day, int hour, double minutes})? busiest(List<List<double>> m) {
  ({int day, int hour, double minutes})? best;
  for (var d = 0; d < 7; d++) {
    for (var h = 0; h < 24; h++) {
      if (m[d][h] > (best?.minutes ?? 5)) best = (day: d, hour: h, minutes: m[d][h]);
    }
  }
  return best;
}

// ---------------------------------------------------------------- one drive

/// A route in numbers: time moving and standing, time at each speed, hardest braking and accelerating.
class DriveStats {
  final Duration moving, standing;
  final int stops;
  final List<double> bands; // seconds in each of kSpeedBands
  final double accel, brake; // m/s², the hardest
  final double avgMoving; // km/h while moving
  DriveStats(this.moving, this.standing, this.stops, this.bands, this.accel, this.brake, this.avgMoving);

  factory DriveStats.of(Track t) {
    final p = t.points;
    final bands = List.filled(kSpeedBands.length, 0.0);
    var mov = 0.0, still = 0.0, km = 0.0, run = 0.0, stops = 0, up = 0.0, down = 0.0;
    var drove = false;
    for (var i = 1; i < p.length; i++) {
      if (t.breaks.contains(i)) {
        run = 0;
        continue;
      }
      final dt = (p[i][0] - p[i - 1][0]) / 1000;
      if (dt <= 0) continue;
      final v = (p[i][3] + p[i - 1][3]) / 2;
      if (v < 3) {
        still += dt;
        final was = run;
        run += dt;
        if (drove && was < 10 && run >= 10) stops++; // standing for 10 seconds is a stop
      } else {
        drove = true;
        run = 0;
        mov += dt;
        km += v * dt / 3600;
        bands[speedBand(v)] += dt;
      }
      if (dt >= 0.8 && dt <= 6) {
        final a = (p[i][3] - p[i - 1][3]) / 3.6 / dt;
        if (a.abs() <= 8) {
          up = math.max(up, a);
          down = math.max(down, -a);
        }
      }
    }
    return DriveStats(Duration(seconds: mov.round()), Duration(seconds: still.round()), stops, bands, up, down, mov < 1 ? 0 : km / (mov / 3600));
  }
}

/// How gently the car is driven, 0 to 100: hard braking and hard accelerating per 10 km, and time above 80 km/h
/// are taken off. Null while there are less than 10 km.
({int score, double hardPer10, double km})? driving(List<Map<String, dynamic>> trips) {
  var km = 0.0, hard = 0.0, fast = 0.0;
  for (final t in trips) {
    final c = asMap(t['clean']);
    if (c?['ghost'] == true) continue;
    final k = n(c?['km']) ?? n(t['km']) ?? 0;
    km += k;
    hard += n(t['harsh']) ?? 0;
    if ((n(c?['max_spd']) ?? n(t['max_spd']) ?? 0) > 80) fast += k;
  }
  if (km < 10) return null;
  final per = hard / km * 10;
  return (score: (100 - per * 8 - fast / km * 15).clamp(0, 100).round(), hardPer10: per, km: km);
}

// ---------------------------------------------------------------- energy

/// Where the energy from the socket went, in kWh. The parts add up to [grid].
typedef EnergyFlow = ({double grid, double charger, double brakes, double driving, double regen});

EnergyFlow? energyFlow(Map<String, dynamic>? e) {
  final used = n(e?['kwh_used']), grid = n(e?['grid_kwh']);
  if (used == null || grid == null || used < 0.5) return null;
  // the braking loss is known for some of the trips: its share is used for the rest
  final brakes = used * (n(e?['brake_pct']) ?? 0) / 100;
  return (grid: grid, charger: math.max(0, grid - used), brakes: brakes, driving: math.max(0, used - brakes), regen: (n(e?['regen_wh']) ?? 0) / 1000);
}

/// Wh per km for each week with at least 10 km, oldest first.
List<({DateTime week, double whKm, double km})> weeklyEfficiency(List<Map<String, dynamic>> daily) {
  final km = <DateTime, double>{}, wh = <DateTime, double>{};
  for (final d in daily) {
    final k = '${d['day']}';
    if (k.length != 10) continue;
    final t = dayFromKey(k), monday = DateTime(t.year, t.month, t.day - t.weekday + 1);
    km[monday] = (km[monday] ?? 0) + (n(d['km']) ?? 0);
    wh[monday] = (wh[monday] ?? 0) + (n(d['kwh_out']) ?? 0) * 1000;
  }
  final weeks = km.keys.toList()..sort();
  return [
    for (final w in weeks)
      if (km[w]! >= 10 && wh[w]! > 0) (week: w, whKm: wh[w]! / km[w]!, km: km[w]!)
  ];
}

// ---------------------------------------------------------------- months

/// One car in one month.
class CarMonth {
  final String id, customer;
  final List<double> kmByDay;
  double km = 0, used = 0, charged = 0, regen = 0, driveH = 0, chargeH = 0, trips = 0, top = 0;
  int days = 0;
  CarMonth(this.id, this.customer, int length) : kmByDay = List.filled(length, 0);
  double get grid => used / kChargerEfficiency;
  double get petrolL => km / 14;
  double get co2 => co2Saved(km, grid);
  double saved(double petrolRs, double kwhRs) => petrolL * petrolRs - grid * kwhRs;
}

class MonthReport {
  final DateTime month;
  final List<CarMonth> cars; // most km first
  MonthReport(this.month, this.cars);

  int get length => DateTime(month.year, month.month + 1, 0).day;
  double sum(double Function(CarMonth) f) => cars.fold(0, (a, c) => a + f(c));

  /// [replies] are the cars' full reports, as the car page gets them.
  factory MonthReport.of(DateTime month, List<Map<String, dynamic>> replies) {
    final len = DateTime(month.year, month.month + 1, 0).day, key = dayKey(month).substring(0, 7);
    final out = <CarMonth>[];
    for (final r in replies) {
      final v = asMap(r['vehicle']);
      if (v == null) continue;
      final c = CarMonth('${v['vehicle']}', '${asMap(v['device'])?['customer'] ?? ''}', len);
      for (final d in withoutFalseKm(asMaps(r['daily']), asMaps(r['trips']))) {
        final day = '${d['day']}';
        if (!day.startsWith(key) || day.length != 10) continue;
        final km = n(d['km']) ?? 0;
        c.kmByDay[int.parse(day.substring(8)) - 1] += km;
        c.km += km;
        if (km >= 0.5) c.days++;
        c.used += n(d['kwh_out']) ?? 0;
        c.charged += n(d['kwh_in']) ?? 0;
        c.regen += n(d['kwh_regen']) ?? 0;
        c.driveH += n(d['drive_h']) ?? 0;
        c.chargeH += n(d['charge_h']) ?? 0;
        c.trips += n(d['trips']) ?? 0;
        c.top = math.max(c.top, n(d['max_spd']) ?? 0);
      }
      out.add(c);
    }
    out.sort((a, b) => b.km.compareTo(a.km));
    return MonthReport(month, out);
  }

  /// A table that Excel, Google Sheets and WhatsApp take from the clipboard.
  String table(double petrolRs, double kwhRs) => [
        ['Car', 'Customer', 'km', 'Trips', 'Days driven', 'kWh used', 'Wh/km', 'kWh charged', 'CO2 avoided kg', 'Saved Rs'].join('\t'),
        for (final c in cars)
          [
            c.id,
            c.customer.replaceAll(RegExp(r'[\t\n]'), ' '),
            f1(c.km),
            f0(c.trips),
            '${c.days}',
            f1(c.used),
            c.km < 1 ? '' : f0(c.used * 1000 / c.km),
            f1(c.charged),
            f0(c.co2),
            f0(c.saved(petrolRs, kwhRs))
          ].join('\t'),
      ].join('\n');
}

// ---------------------------------------------------------------- notifications

/// What the owner can be told about while the app is closed.
const kNoticeKinds = <(String, String, String)>[
  ('alarm', 'BMS alarm', 'A car reports a battery alarm'),
  ('hot', 'Hot battery', '50 °C or more'),
  ('low', 'Low battery', '20% or less'),
  ('full', 'Charging finished', 'A car was charging and is full or unplugged'),
  ('silent', 'No data for 2 days', 'The customer\'s phone stopped sending'),
  ('phone', 'Phone waiting', 'A new phone wants to be activated'),
  ('lead', 'New enquiry', 'Somebody asked about a conversion on the website'),
];

typedef Notice = ({String kind, String car, String title, String body});

/// The few facts that are remembered between two looks at the fleet.
Map<String, dynamic> noticeState(List<Car> cars, int waiting, DateTime now, {int leads = 0}) => {
      'waiting': waiting,
      'leads': leads,
      'cars': {
        for (final c in cars)
          c.id: {
            'alarm': c.alarms,
            'hot': (n(c.status['batt_temp']) ?? 0) >= 50,
            'low': c.lowBattery,
            'charging': c.charging,
            'silent': c.seen != null && now.difference(c.seen!).inHours >= 48,
          }
      },
    };

/// What is new since [was]. Nothing on the first look: the owner sees the present state in the app.
List<Notice> notices(Map<String, dynamic>? was, List<Car> cars, int waiting, DateTime now, Set<String> on, {int leads = 0}) {
  if (was == null) return const [];
  final out = <Notice>[];
  void add(String kind, String car, String title, String body) {
    if (on.contains(kind)) out.add((kind: kind, car: car, title: title, body: body));
  }

  final before = asMap(was['cars']) ?? const {}, after = asMap(noticeState(cars, waiting, now)['cars'])!;
  for (final c in cars) {
    final a = asMap(before[c.id]), b = asMap(after[c.id])!;
    if (a == null) continue; // a new car: no history to compare with
    if (c.alarms.isNotEmpty && a['alarm'] != c.alarms) add('alarm', c.id, '${c.id}: battery alarm', c.alarms);
    if (b['hot'] == true && a['hot'] != true) add('hot', c.id, '${c.id}: battery is hot', '${f0(n(c.status['batt_temp'])!)} °C in the last report.');
    if (b['low'] == true && a['low'] != true && c.soc != null) add('low', c.id, '${c.id}: battery is low', '${f0(c.soc!)}% left.');
    if (a['charging'] == true && !c.charging && c.online) add('full', c.id, '${c.id}: charging finished', '${c.soc == null ? '' : '${f0(c.soc!)}%'}${c.rangeKm == null ? '' : ', about ${f0(c.rangeKm!)} km'}');
    if (b['silent'] == true && a['silent'] != true) add('silent', c.id, '${c.id}: no data for 2 days', 'Ask the customer to open EcoSafar Drive once.');
  }
  if (waiting > (n(was['waiting']) ?? 0)) add('phone', '', 'A phone is waiting', 'Open Customers to activate it.');
  if (leads > (n(was['leads']) ?? 0)) add('lead', '', 'New enquiry from the website', leads == 1 ? 'Somebody asked about a conversion.' : '$leads enquiries are waiting for an answer.');
  return out;
}
