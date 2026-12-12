import 'package:ecosafar_drive/logic/drive_detector.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feeds the detector 1-second steps, like the app does with BMS frames.
class Sim {
  final d = DriveDetector(2.0);
  DateTime t = DateTime(2026, 12, 11, 9, 0, 0);
  final log = <String>[];

  void run(int seconds, double kmh, double? amps, {bool charging = false}) {
    for (var i = 0; i < seconds; i++) {
      t = t.add(const Duration(seconds: 1));
      for (final c in d.step(1, kmh, amps, t, charging: charging)) {
        log.add('${c.name}@${t.difference(DateTime(2026, 12, 11, 9)).inSeconds}');
      }
    }
  }

  int get trips => log.where((e) => e.startsWith('tripStart')).length;
  int get ends => log.where((e) => e.startsWith('tripEnd')).length;
}

void main() {
  test('a normal drive starts a trip', () {
    final s = Sim()..run(60, 40, -60);
    expect(s.d.trip, isTrue);
    expect(s.trips, 1);
  });

  test('braking with regen (current into the battery) does not end the trip', () {
    final s = Sim()
      ..run(120, 45, -70)
      ..run(8, 3, 35) // hard regen while slowing, GPS already shows ~0
      ..run(6, 0, 12) // still some regen at walking pace
      ..run(5, 1, 2) // regen tail: small current in
      ..run(60, 35, -55); // drive on
    expect(s.d.trip, isTrue, reason: s.log.join(' '));
    expect(s.ends, 0, reason: s.log.join(' '));
  });

  test('regen with no GPS at all (tunnel) does not end the trip', () {
    final s = Sim()
      ..run(60, 40, -60)
      ..run(40, 0, 25) // GPS lost, long regen downhill
      ..run(30, 0, -40);
    expect(s.ends, 0, reason: s.log.join(' '));
  });

  test('a 5-minute red light keeps the trip and the car on', () {
    final s = Sim()
      ..run(180, 40, -60)
      ..run(300, 0, -0.6) // waiting at the signal: controller/DC-DC idle draw
      ..run(120, 40, -60);
    expect(s.trips, 1, reason: s.log.join(' '));
    expect(s.ends, 0, reason: s.log.join(' '));
    expect(s.log.any((e) => e.startsWith('ignitionOff')), isFalse, reason: s.log.join(' '));
  });

  test('a red light with zero current (BMS reads 0 A) also keeps the trip', () {
    final s = Sim()
      ..run(120, 40, -60)
      ..run(420, 0, 0)
      ..run(60, 40, -60);
    expect(s.ends, 0, reason: s.log.join(' '));
  });

  test('parking: the trip ends after 10 minutes, dated when the car stopped', () {
    final s = Sim()..run(300, 40, -60);
    final stopped = s.t;
    s.run(700, 0, 0);
    expect(s.ends, 1, reason: s.log.join(' '));
    expect(s.d.trip, isFalse);
    expect(s.d.stoppedAt!.difference(stopped).inSeconds.abs(), lessThanOrEqualTo(1));
  });

  test('plugging in a charger ends the trip at once, dated when the car stopped', () {
    final s = Sim()
      ..run(300, 40, -60)
      ..run(120, 0, 0);
    final stoppedNear = s.t.subtract(const Duration(seconds: 120));
    s.run(5, 0, 30, charging: true);
    expect(s.ends, 1);
    expect(s.d.stoppedAt!.difference(stoppedNear).inSeconds.abs(), lessThanOrEqualTo(1));
    expect(s.d.ignition, isFalse);
  });

  test('car on but not driving switches off after 90 s', () {
    final s = Sim()
      ..run(20, 0, -6) // AC / lights on, standing
      ..run(100, 0, -0.2);
    expect(s.log.where((e) => e.startsWith('ignitionOn')).length, 1);
    expect(s.log.where((e) => e.startsWith('ignitionOff')).length, 1);
    expect(s.trips, 0);
  });

  test('a parked car whose phone GPS drifts (7 km/h, no current) is not driving', () {
    final s = Sim()
      ..run(600, 7, -0.1)
      ..run(600, 9, 0.0);
    expect(s.trips, 0, reason: s.log.join(' '));
    expect(s.log.any((e) => e.startsWith('ignitionOn')), isFalse, reason: s.log.join(' '));
  });

  test('slow driving in traffic (8 km/h, current flowing) is a trip', () {
    final s = Sim()..run(60, 8, -12);
    expect(s.trips, 1, reason: s.log.join(' '));
  });

  test('a short stop under 10 minutes continues the same trip', () {
    final s = Sim()
      ..run(300, 40, -60)
      ..run(540, 0, 0) // 9 minutes at a shop
      ..run(300, 40, -60);
    expect(s.trips, 1);
    expect(s.ends, 0);
    expect(s.d.stoppedAt, isNull);
  });
}
