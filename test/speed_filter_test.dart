import 'dart:math' as math;

import 'package:ecosafar_drive/core/clock.dart';
import 'package:ecosafar_drive/sensors/gps_service.dart';
import 'package:ecosafar_drive/sensors/speed_filter.dart';
import 'package:flutter_test/flutter_test.dart';

const lat0 = 33.6844, lon0 = 73.0479;
(double, double) at(double north, double east) =>
    (lat0 + north / 111320, lon0 + east / (111320 * math.cos(lat0 * math.pi / 180)));

/// GPS that wanders slowly around one spot (how a phone lying on a table behaves).
class Drift {
  final math.Random r;
  final double std;
  double x = 0, y = 0;
  Drift(int seed, this.std) : r = math.Random(seed);
  double _g() {
    // Box-Muller
    final u = r.nextDouble().clamp(1e-12, 1.0), v = r.nextDouble();
    return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * v);
  }

  (double, double) next() {
    const phi = 0.95;
    final inn = std * math.sqrt(1 - phi * phi);
    x = phi * x + _g() * inn;
    y = phi * y + _g() * inn;
    return (x, y);
  }
}

void main() {
  test('a phone lying still on a cheap GPS (drift, 3-9 km/h reported) shows no speed', () {
    for (final seed in [1, 2, 3]) {
      final f = SpeedFilter(), d = Drift(seed, 10), r = math.Random(seed);
      var t = DateTime(2026, 12, 12, 9), moving = 0;
      for (var i = 0; i < 1800; i++) {
        t = t.add(const Duration(seconds: 2));
        final (n, e) = d.next();
        final (la, lo) = at(n, e);
        if (f.add(t, la, lo, 3 + r.nextDouble() * 6, 8) > 3) moving += 2;
      }
      expect(moving, lessThanOrEqualTo(60), reason: 'seed $seed: $moving s of false movement in an hour');
    }
  });

  test('white GPS noise of ±14 m with 5-9 km/h reported shows no speed', () {
    final f = SpeedFilter(), r = math.Random(4);
    var t = DateTime(2026, 12, 12, 9), max = 0.0;
    for (var i = 0; i < 900; i++) {
      t = t.add(const Duration(seconds: 2));
      final (la, lo) = at(r.nextDouble() * 28 - 14, r.nextDouble() * 28 - 14);
      max = math.max(max, f.add(t, la, lo, 5 + r.nextDouble() * 4, 12 + r.nextDouble() * 8));
    }
    expect(max, 0);
  });

  test('driving at 30 km/h is seen within 10 s at the right speed, and stopping brings 0', () {
    final f = SpeedFilter(), r = math.Random(5);
    var t = DateTime(2026, 12, 12, 9), north = 0.0;
    for (var i = 0; i < 6; i++) {
      t = t.add(const Duration(seconds: 2));
      final (la, lo) = at(r.nextDouble() * 8 - 4, r.nextDouble() * 8 - 4);
      f.add(t, la, lo, 0, 8);
    }
    int? seenAfter;
    final speeds = <double>[];
    for (var i = 0; i < 60; i++) {
      t = t.add(const Duration(seconds: 2));
      north += 30 / 3.6 * 2;
      final (la, lo) = at(north + r.nextDouble() * 8 - 4, r.nextDouble() * 8 - 4);
      final s = f.add(t, la, lo, 30, 8);
      if (seenAfter == null && s > 3) seenAfter = (i + 1) * 2;
      if (i > 20) speeds.add(s);
    }
    expect(seenAfter, isNotNull);
    expect(seenAfter!, lessThanOrEqualTo(10));
    final avg = speeds.reduce((a, b) => a + b) / speeds.length;
    expect(avg, closeTo(30, 3));
    var last = 99.0;
    for (var i = 0; i < 10; i++) {
      t = t.add(const Duration(seconds: 2));
      final (la, lo) = at(north + r.nextDouble() * 6 - 3, r.nextDouble() * 6 - 3);
      last = f.add(t, la, lo, r.nextDouble() * 1.5, 8);
    }
    expect(last, 0);
  });

  test('without a reported speed, 40 km/h is found from the positions', () {
    final f = SpeedFilter(), r = math.Random(6);
    var t = DateTime(2026, 12, 12, 9), north = 0.0;
    for (var i = 0; i < 6; i++) {
      t = t.add(const Duration(seconds: 2));
      final (la, lo) = at(0, 0);
      f.add(t, la, lo, -1, 6);
    }
    final speeds = <double>[];
    for (var i = 0; i < 40; i++) {
      t = t.add(const Duration(seconds: 2));
      north += 40 / 3.6 * 2;
      final (la, lo) = at(north + r.nextDouble() * 6 - 3, r.nextDouble() * 6 - 3);
      final s = f.add(t, la, lo, -1, 6);
      if (i > 15) speeds.add(s);
    }
    expect(speeds.reduce((a, b) => a + b) / speeds.length, closeTo(40, 5));
  });

  test('a phone that says 0 km/h all the way: speed and kilometres come from the positions', () {
    final r = math.Random(8), g = GpsService();
    var t = DateTime(2026, 12, 12, 9), north = 0.0;
    clockNow = () => t;
    addTearDown(() => clockNow = DateTime.now);
    void fix() {
      t = t.add(const Duration(seconds: 2));
      final (la, lo) = at(north + r.nextDouble() * 6 - 3, r.nextDouble() * 6 - 3);
      g.feed({'t': t.millisecondsSinceEpoch, 'lat': la, 'lon': lo, 'spd': 0.0, 'acc': 5.0, 'hdg': 0.0, 'prov': 'gps'});
    }

    for (var i = 0; i < 30; i++) {
      fix();
    }
    expect(g.odoKm, 0);
    final speeds = <double>[];
    for (var i = 0; i < 150; i++) {
      north += 40 / 3.6 * 2;
      fix();
      if (i > 15) speeds.add(g.speedKmh);
    }
    expect(speeds.reduce((a, b) => a + b) / speeds.length, closeTo(40, 4));
    expect(g.odoKm, closeTo(300 * 40 / 3600, 0.35)); // the first seconds are missing
    for (var i = 0; i < 20; i++) {
      fix();
    }
    expect(g.speedKmh, 0);
    final km = g.odoKm;
    for (var i = 0; i < 900; i++) {
      fix();
    }
    expect(g.odoKm, closeTo(km, 0.01));
    g.dispose();
  });

  test('a first position far away (other city, wrong fix) does not switch the speed off', () {
    for (final km in [3.0, 40.0, 12000.0]) {
      final g = GpsService();
      var t = DateTime(2026, 12, 12, 9), north = 0.0;
      clockNow = () => t;
      addTearDown(() => clockNow = DateTime.now);
      void fix(double off, double kmh) {
        t = t.add(const Duration(seconds: 2));
        north += kmh / 3.6 * 2;
        final (la, lo) = at(north, off);
        g.feed({'t': t.millisecondsSinceEpoch, 'lat': la, 'lon': lo, 'spd': kmh / 3.6, 'acc': 5.0, 'hdg': 0.0, 'prov': 'gps'});
      }

      for (var i = 0; i < 5; i++) {
        fix(-km * 1000, 0);
      }
      int? seen;
      for (var i = 0; i < 150; i++) {
        fix(0, 40);
        if (seen == null && g.speedKmh > 30) seen = i * 2;
      }
      expect(seen, isNotNull, reason: '$km km away: never any speed');
      expect(seen!, lessThan(45), reason: '$km km away');
      expect(g.speedKmh, closeTo(40, 1));
      expect(g.odoKm, closeTo(300 * 40 / 3600, 0.5), reason: '$km km away');
      g.dispose();
    }
  });

  test('a phone lying still that says 0 km/h: wandering and shifts stay at 0', () {
    for (final seed in [1, 2, 3, 4, 5]) {
      final f = SpeedFilter(), d = Drift(seed, seed < 4 ? 10 : 16), r = math.Random(seed);
      var t = DateTime(2026, 12, 12, 9), moving = 0, dn = 0.0;
      for (var i = 0; i < 1800; i++) {
        t = t.add(const Duration(seconds: 2));
        if (r.nextInt(200) == 0) dn += r.nextDouble() * 160 - 80; // the whole position shifts
        final (n, e) = d.next();
        final (la, lo) = at(n + dn, e);
        if (f.add(t, la, lo, r.nextDouble() * 1.5, 10) > 3) moving += 2;
      }
      expect(moving, lessThanOrEqualTo(60), reason: 'seed $seed: $moving s of false movement in an hour');
    }
  });

  test('a car that brakes to a stop shows 0 at once, not its average', () {
    final f = SpeedFilter();
    var t = DateTime(2026, 12, 12, 9), north = 0.0, max = 0.0;
    void fix(double kmh) {
      t = t.add(const Duration(seconds: 2));
      north += kmh / 3.6 * 2;
      final (la, lo) = at(north, 0);
      final s = f.add(t, la, lo, kmh, 5);
      if (kmh == 0) max = math.max(max, s);
    }

    for (var i = 0; i < 40; i++) {
      fix(50);
    }
    for (final v in [40.0, 25.0, 10.0]) {
      fix(v);
    }
    for (var i = 0; i < 30; i++) {
      fix(0);
    }
    expect(max, 0);
  });

  test('tower and Wi-Fi positions, and a single wild jump, never count as movement', () {
    final f = SpeedFilter(), r = math.Random(7);
    var t = DateTime(2026, 12, 12, 9), max = 0.0;
    for (var i = 0; i < 100; i++) {
      t = t.add(const Duration(seconds: 2));
      final (la, lo) = at(r.nextDouble() * 600 - 300, r.nextDouble() * 600 - 300);
      max = math.max(max, f.add(t, la, lo, -1, 400));
    }
    for (var i = 0; i < 50; i++) {
      t = t.add(const Duration(seconds: 2));
      final (la, lo) = i == 20 ? at(400, 0) : at(r.nextDouble() * 10 - 5, r.nextDouble() * 10 - 5);
      max = math.max(max, f.add(t, la, lo, 1, 10));
    }
    expect(max, 0);
  });
}
