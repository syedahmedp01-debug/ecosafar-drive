import 'dart:math' as math;

import 'package:ecosafar_drive/core/clock.dart';
import 'package:ecosafar_drive/logic/engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'car_sim.dart';

Map<String, Object?> _fix(DateTime t, double lat, double lon, double kmh, [double acc = 6]) =>
    {'t': t.millisecondsSinceEpoch, 'lat': lat, 'lon': lon, 'spd': kmh / 3.6, 'acc': acc, 'hdg': 0.0, 'prov': 'gps'};

/// Drives [seconds] north at [kmh] with a reading every second. Returns the end time.
DateTime drive(Phone p, Pack b, DateTime t, int seconds, double kmh, {double amps = -80, double lat = 33.70}) {
  var at = lat;
  for (var i = 0; i < seconds; i++) {
    t = t.add(const Duration(seconds: 1));
    at += kmh / 3.6 / 111320;
    if (i.isEven) p.gps.feed(_fix(t, at, 73.05, kmh));
    p.bms.lastFrameAt = t;
    p.engine.onBms(b.read(t, amps, 1));
  }
  return t;
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(useTestDb);

  test('a trip goes on after the phone closed the app', () async {
    final path = Phone.tempPath(), b = Pack(real: 200);
    var p = await Phone.start(path);
    var t = DateTime.now().subtract(const Duration(minutes: 8));
    t = drive(p, b, t, 300, 40);
    await settle();
    expect(p.engine.tripActive, isTrue);
    final km = p.engine.tripKm, wh = p.engine.tripWh, id = p.engine.tripId;
    expect(km, closeTo(300 * 40 / 3600, 0.4));
    await p.close();

    // 100 s later the app is back: 80 A went on flowing, the BMS counted it
    p = await Phone.start(path);
    expect(p.engine.tripActive, isTrue, reason: 'the trip was forgotten');
    expect(p.engine.tripId, id);
    expect(p.engine.tripResumed, isTrue);
    expect(p.engine.tripKm, closeTo(km, 0.25));
    t = t.add(const Duration(seconds: 100));
    p.engine.onBms(b.read(t, -80, 100));
    expect(p.engine.tripWh - wh, closeTo(80 * 77 * 100 / 3600, 60), reason: 'energy while closed is missing');
    t = drive(p, b, t, 60, 40, lat: 33.75);
    await p.engine.endTrip(at: t);
    expect(p.engine.trips.length, 1);
    expect(p.engine.trips.first['resumed'], 1);
    expect((await p.db.query('trips')).length, 1);
    await p.close();
  });

  test('a trip that was open days ago is closed with its last figures', () async {
    final path = Phone.tempPath(), b = Pack(real: 200);
    var p = await Phone.start(path);
    drive(p, b, DateTime.now().subtract(const Duration(minutes: 8)), 300, 40);
    await settle();
    final id = p.engine.tripId;
    await p.db.set('running', (await p.db.get('running'))!.replaceFirstMapped(RegExp(r'"t":(\d+)'), (m) => '"t":${int.parse(m[1]!) - 3 * 3600000}'));
    await p.close();
    p = await Phone.start(path);
    expect(p.engine.tripActive, isFalse);
    expect(p.engine.trips.single['id'], id);
    expect(p.engine.trips.single['km'] as double, greaterThan(2.5));
    expect(p.engine.trips.single['wh'] as double, greaterThan(300));
    await p.close();
  });

  test('a charge that nobody saw is found from the BMS counter', () async {
    final path = Phone.tempPath(), b = Pack(real: 90);
    var p = await Phone.start(path);
    var t = DateTime.now().subtract(const Duration(hours: 6));
    p.engine.onBms(b.read(t, -1, 1));
    t = t.add(const Duration(seconds: 1));
    p.engine.onBms(b.read(t, -1, 1));
    // the phone is away for 5 h, meanwhile 120 Ah go in
    b.read(t, 30, 4 * 3600);
    t = t.add(const Duration(hours: 5));
    p.engine.onBms(b.read(t, 0, 0));
    await settle();
    final c = p.engine.charges.single;
    expect(c['est'], 1);
    expect(c['ah'] as double, closeTo(120, 3));
    expect(p.engine.totalInWh / 1000, closeTo(120 * 77.5 / 1000, 0.6));
    await p.close();
  });

  test('a false jump to 100 % is not counted as charge, and the driver is told', () async {
    final path = Phone.tempPath(), b = Pack(real: 60);
    final p = await Phone.start(path);
    var t = DateTime.now().subtract(const Duration(hours: 9));
    void run(double hours, double amps) {
      for (var i = 0; i < hours * 360; i++) {
        t = t.add(const Duration(seconds: 10));
        p.engine.onBms(b.read(t, amps, 10));
      }
    }

    run(0.05, -5);
    run(4, 40); // 160 Ah in: about 72 % by the count
    b.top = 0.36; // one cell reaches the top first: the BMS says 100 %
    b.forceSoc = 100;
    run(0.02, 6);
    run(0.1, 0);
    await settle();
    await p.engine.book.run();
    expect(p.engine.charging, isFalse);
    final c = p.engine.charges.first;
    expect(c['ah'] as double, closeTo(160, 4));
    expect(c['full'], 0, reason: 'false 100 % stored as a full charge');
    expect(p.engine.soc!, closeTo(72, 4));
    expect(p.engine.socCorrected, isTrue);
    expect(p.engine.lastFullAt, isNull);
    expect(p.engine.active.any((a) => a.title.startsWith('Charged to about 7')), isTrue);
    await p.close();
  });

  test('GPS jumps and wandering while parked add no kilometres', () async {
    final path = Phone.tempPath(), b = Pack(real: 200);
    final p = await Phone.start(path);
    var t = drive(p, b, DateTime.now().subtract(const Duration(minutes: 20)), 240, 36);
    final km = p.gps.odoKm;
    expect(km, closeTo(2.4, 0.2));
    // the phone says for 10 s that the car is 60 km away, then it is back
    for (var i = 0; i < 5; i++) {
      t = t.add(const Duration(seconds: 2));
      p.gps.feed(_fix(t, 34.2, 73.4, 36));
    }
    expect(p.gps.last!.lat, lessThan(33.9), reason: 'the car was moved by a GPS jump');
    t = drive(p, b, t, 60, 36, lat: 33.70 + (240 + 10) * 10 / 111320);
    expect(p.gps.odoKm, closeTo(3.0, 0.35));
    expect(p.engine.liveTrack.every((x) => x.lat < 33.9), isTrue);
    // parked with no current: the position wanders 100 m around
    final before = p.gps.odoKm, r = math.Random(4);
    for (var i = 0; i < 300; i++) {
      t = t.add(const Duration(seconds: 2));
      p.engine.onBms(b.read(t, -0.4, 2));
      p.gps.feed(_fix(t, 33.73 + r.nextDouble() * 0.001, 73.05 + r.nextDouble() * 0.001, 8, 25));
    }
    expect(p.gps.odoKm - before, lessThan(0.4));
    await p.close();
  });

  test('Android froze the app for a night: the trip ended in the evening, the charge is its own', () async {
    final b = Pack(real: 150), p = await Phone.start(Phone.tempPath());
    addTearDown(() => clockNow = DateTime.now);
    final evening = DateTime.now().subtract(const Duration(hours: 12));
    clockNow = () => p.engine.d?.t ?? evening;
    var t = drive(p, b, evening, 300, 40);
    await settle();
    final wh = p.engine.tripWh, stopped = t;
    // no reading and no timer for 9 hours; the charger gave 100 Ah meanwhile
    t = t.add(const Duration(hours: 9));
    p.bms.lastFrameAt = t;
    p.engine.onBms(b.read(t, 40, 2.5 * 3600));
    expect(p.engine.tripActive, isFalse);
    await settle();
    final trip = p.engine.trips.single;
    expect((trip['end_t'] as int) - stopped.millisecondsSinceEpoch, inInclusiveRange(-10000, 10000));
    expect(trip['wh'] as double, closeTo(wh, 1), reason: 'the charge was taken off the trip');
    expect(p.engine.charging, isTrue);
    expect(p.engine.chgAh, closeTo(100, 2));
    await p.close();
  });

  test('a charge starts although the GPS was lost while the car was still moving', () async {
    final b = Pack(real: 150), p = await Phone.start(Phone.tempPath());
    addTearDown(() => clockNow = DateTime.now);
    var t = DateTime.now().subtract(const Duration(hours: 5));
    clockNow = () => t;
    void step(double amps) {
      t = t.add(const Duration(seconds: 1));
      p.bms.lastFrameAt = t;
      p.engine.onBms(b.read(t, amps, 1));
    }

    for (var i = 0; i < 200; i++) {
      p.gps.feed(_fix(t, 33.70 + i * 1e-4, 73.05, 40));
      step(-80);
    }
    expect(p.engine.tripActive, isTrue);
    // down into the basement garage, straight to the charger
    for (var i = 0; i < 400; i++) {
      step(i < 40 ? -20 : 41);
    }
    expect(p.engine.charging, isTrue);
    expect(p.engine.tripActive, isFalse);
    await p.close();
  });

  test('the phone leaves the parked car in a bus: no kilometres for the car', () async {
    final b = Pack(real: 150), p = await Phone.start(Phone.tempPath());
    addTearDown(() => clockNow = DateTime.now);
    var t = DateTime.now().subtract(const Duration(hours: 5)), lat = 33.70;
    clockNow = () => t;
    void second(double kmh, double? amps) {
      t = t.add(const Duration(seconds: 1));
      lat += kmh / 3.6 / 111320;
      if (t.second.isEven) p.gps.feed(_fix(t, lat, 73.05, kmh.abs()));
      if (amps != null) {
        p.bms.lastFrameAt = t;
        p.engine.onBms(b.read(t, amps, 1));
      } else if (t.second.isEven) {
        p.engine.tickNow();
      }
    }

    for (var i = 0; i < 300; i++) {
      second(40, -80);
    }
    second(0, -2);
    // switched off at once; ten minutes later a bus ride of half an hour
    for (var i = 0; i < 2400; i++) {
      second(i < 600 ? 0 : (i < 1500 ? 50 : -50), null);
    }
    // back at the car, a short drive
    for (var i = 0; i < 90; i++) {
      second(0, -1);
    }
    await settle();
    p.engine.tickNow();
    expect(p.engine.trips.single['km'] as double, closeTo(300 * 40 / 3600, 0.4));
    final day = (await p.db.query('daily')).fold<double>(0, (a, r) => a + (r['km'] as num));
    expect(day, closeTo(300 * 40 / 3600, 0.4), reason: 'the bus ride was counted');
    expect(p.engine.odoKm, closeTo(300 * 40 / 3600, 0.4));
    for (var i = 0; i < 180; i++) {
      second(40, -80);
    }
    expect(p.engine.tripActive, isTrue);
    expect(p.engine.tripKm, closeTo(180 * 40 / 3600, 0.3));
    expect(p.engine.odoNowKm, closeTo(480 * 40 / 3600, 0.5));
    await p.close();
  });

  test('Bluetooth is lost for five minutes on the road: one trip, nothing missing', () async {
    final b = Pack(real: 200), p = await Phone.start(Phone.tempPath());
    addTearDown(() => clockNow = DateTime.now);
    var t = DateTime.now().subtract(const Duration(hours: 5)), lat = 33.70;
    clockNow = () => t;
    void second(double kmh, double amps, {bool heard = true}) {
      t = t.add(const Duration(seconds: 1));
      lat += kmh / 3.6 / 111320;
      if (t.second.isEven) p.gps.feed(_fix(t, lat, 73.05, kmh));
      final x = b.read(t, amps, 1);
      if (heard) {
        p.bms.lastFrameAt = t;
        p.engine.onBms(x);
      } else if (t.second.isEven) {
        p.engine.tickNow();
      }
    }

    for (var i = 0; i < 1500; i++) {
      second(45, -90, heard: i < 600 || i >= 900);
    }
    for (var i = 0; i < 700; i++) {
      second(0, -1);
    }
    await settle();
    final trip = p.engine.trips.single;
    expect(trip['km'] as double, closeTo(1500 * 45 / 3600, 0.5));
    expect(trip['ah'] as double, closeTo(90 * 1500 / 3600, 1.5));
    expect(p.engine.odoNowKm, closeTo(1500 * 45 / 3600, 0.5));
    expect(((trip['end_t'] as int) - (trip['start_t'] as int)) / 1000, closeTo(1500, 40));
    await p.close();
  });

  test('no GPS: said after three minutes with the car on, not the moment the app starts', () async {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const ch = MethodChannel('ecosafar/gps');
    m.setMockMethodCallHandler(ch, (c) async => c.method == 'diag' ? {'fine': true, 'coarse': true, 'locationOn': true, 'gpsOn': true} : null);
    addTearDown(() => m.setMockMethodCallHandler(ch, null));
    final b = Pack(real: 200), p = await Phone.start(Phone.tempPath());
    addTearDown(() => clockNow = DateTime.now);
    var t = DateTime.now().subtract(const Duration(hours: 2));
    clockNow = () => t;
    Future<void> on(int seconds) async {
      for (var i = 0; i < seconds; i++) {
        t = t.add(const Duration(seconds: 1));
        p.bms.lastFrameAt = t;
        p.engine.onBms(b.read(t, -40, 1));
        if (i % 5 == 0) {
          p.engine.tickNow();
          await Future<void>.delayed(Duration.zero);
        }
      }
      await settle();
    }

    await on(120);
    expect(p.engine.gpsProblem, isNull);
    await on(260);
    expect(p.engine.gpsProblem, contains('No GPS position'));
    await p.close();
  });

  test('the range learns on the road: first drive, motorway day, tea break, long descent, no GPS', () async {
    addTearDown(() => clockNow = DateTime.now);
    var t = DateTime(2026, 12, 20, 9);
    clockNow = () => t;
    // amps that make [wh] per km at [kmh]
    double amps(double wh, double kmh) => -wh * kmh / 77.6;

    // a new car: nothing is known, so the usual 110 Wh/km counts. This one needs 160
    var p = await Phone.start(Phone.tempPath());
    var e = p.engine;
    expect((e.whKmNow, e.whKmMeasured), (110, false));
    expect(e.whKmBasis(50), contains('usual figure for such a car'));
    t = drive(p, Pack(real: 280), t, 300, 60, amps: amps(160, 60)); // 5 km
    expect(e.whKmNow, inInclusiveRange(122, 132), reason: 'a third of the way after 5 km');
    expect(e.rangeKm, closeTo(e.usableWh / e.whKmNow, 0.01));
    expect(e.whKmBasis(50), contains('this journey and the usual'));
    await e.endTrip(at: t);
    expect(e.whPerKm, inInclusiveRange(130, 140), reason: 'half of it is known, the usual figure fills the rest');
    t = drive(p, Pack(real: 270), t.add(const Duration(minutes: 5)), 420, 60, amps: amps(160, 60), lat: 33.75); // 7 km more
    await e.endTrip(at: t);
    expect(e.whKmMeasured, isTrue);
    expect(e.whPerKm, closeTo(160, 8), reason: 'measured after 10 km: only the own figure is left');
    await p.close();

    // a car that needs 110 in town (100 km known) goes on the motorway and needs 170 there
    p = await Phone.start(Phone.tempPath());
    e = p.engine;
    for (var i = 0; i < 10; i++) {
      final s = t.subtract(Duration(days: 12 - i));
      await p.db.insert('trips', {'start_t': s.millisecondsSinceEpoch, 'end_t': s.add(const Duration(minutes: 20)).millisecondsSinceEpoch, 'km': 10.0, 'wh': 1100.0, 'ah': 14.0});
    }
    await e.refresh();
    expect((e.whPerKm.round(), e.whKmNow.round(), e.whKmMeasured), (110, 110, true));
    final town = e.fullRangeKm;
    t = drive(p, Pack(real: 280), t.add(const Duration(hours: 5)), 900, 80, amps: amps(170, 80)); // 20 km
    final road = e.whKmNow;
    expect(road, inInclusiveRange(138, 150), reason: 'the motorway counts more than half after 20 km');
    expect(e.fullRangeKm, closeTo(town, 0.5), reason: 'what a full battery usually reaches stays');
    // tea: parked and driving on, still the same journey
    await e.endTrip(at: t);
    t = t.add(const Duration(minutes: 40));
    expect(e.whKmNow, closeTo(road, 6), reason: 'no jump because of a break');
    // home, the next morning: a new day in town
    t = t.add(const Duration(hours: 9));
    expect(e.whKmNow, e.whPerKm);
    expect(e.whPerKm, inInclusiveRange(111, 120));

    // down from the hills with almost no energy: the range grows a little, not without end
    final usual = e.whPerKm;
    t = drive(p, Pack(real: 200), t, 1500, 60, amps: amps(15, 60)); // 25 km
    expect(e.whKmNow, closeTo(usual * 0.85, 0.01));
    await e.endTrip(at: t);

    // the GPS sees one kilometre of ten: such a figure is not used
    t = t.add(const Duration(hours: 6));
    final before = e.whPerKm;
    final b = Pack(real: 180);
    t = drive(p, b, t, 70, 60, amps: amps(120, 60));
    for (var i = 0; i < 540; i++) {
      t = t.add(const Duration(seconds: 1));
      p.bms.lastFrameAt = t;
      e.onBms(b.read(t, amps(120, 60), 1));
    }
    expect(e.whKmNow, closeTo(before, 8), reason: 'the kilometres are missing, not the efficiency');
    await p.close();
  });

  test('kilometres without energy are no trip', () {
    expect(isGhost(12, 40), isTrue);
    expect(isGhost(12, 1200), isFalse);
    expect(isGhost(0.4, 0), isFalse);
  });

  test('the health figures: measured, or corrected by EcoSafar and marked', () async {
    final p = await Phone.start(Phone.tempPath());
    p.engine.cloudRealAh = 287;
    expect(p.engine.sohPct, closeTo(94.1, 0.1));
    p.engine.ownerSoh = (value: 97, measured: 94, reason: 'cells matched');
    expect(p.engine.shownSoh, 97);
    expect(p.engine.sohPct, closeTo(94.1, 0.1), reason: 'the measured value stays visible');
    await p.close();
  });
}
