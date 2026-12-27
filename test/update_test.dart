// A customer's phone gets the update: everything version 2.8 recorded must still be there, and
// version 2.8 must still run on the database if somebody goes back.
import 'dart:convert';
import 'dart:math' as math;

import 'package:ecosafar_drive/logic/engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'car_sim.dart';

/// The tables exactly as version 2.8 made them.
const _v28 = [
  'CREATE TABLE kv(k TEXT PRIMARY KEY, v TEXT)',
  'CREATE TABLE samples(id INTEGER PRIMARY KEY AUTOINCREMENT, t INTEGER, v REAL, i REAL, soc INTEGER, cmin REAL, cmax REAL, temp REAL, mos REAL, spd REAL, lat REAL, lon REAL, up INTEGER DEFAULT 0)',
  'CREATE INDEX samples_t ON samples(t)',
  'CREATE TABLE gps(id INTEGER PRIMARY KEY AUTOINCREMENT, t INTEGER, lat REAL, lon REAL, spd REAL, acc REAL, hdg REAL, trip INTEGER, up INTEGER DEFAULT 0)',
  'CREATE INDEX gps_t ON gps(t)',
  'CREATE TABLE trips(id INTEGER PRIMARY KEY AUTOINCREMENT, start_t INTEGER, end_t INTEGER, km REAL, ah REAL, wh REAL, regen_wh REAL, soc_start INTEGER, soc_end INTEGER, max_a REAL, max_kw REAL, max_spd REAL, avg_spd REAL, move_s INTEGER, start_lat REAL, start_lon REAL, end_lat REAL, end_lon REAL, max_temp REAL, harsh INTEGER, score INTEGER, up INTEGER DEFAULT 0)',
  'CREATE TABLE charges(id INTEGER PRIMARY KEY AUTOINCREMENT, start_t INTEGER, end_t INTEGER, ah REAL, wh REAL, soc_start INTEGER, soc_end INTEGER, v_start REAL, v_end REAL, max_a REAL, max_temp REAL, full INTEGER, grid_wh REAL, cost REAL, up INTEGER DEFAULT 0)',
  'CREATE TABLE events(id INTEGER PRIMARY KEY AUTOINCREMENT, t INTEGER, type TEXT, detail TEXT, lat REAL, lon REAL, up INTEGER DEFAULT 0)',
  'CREATE INDEX events_t ON events(t)',
  'CREATE TABLE ir(t INTEGER, r REAL, r25 REAL, temp REAL, cells TEXT)',
  'CREATE TABLE capacity(t INTEGER, ah REAL, efc REAL, method TEXT)',
  'CREATE TABLE daily(day TEXT PRIMARY KEY, km REAL DEFAULT 0, out_wh REAL DEFAULT 0, in_wh REAL DEFAULT 0, regen_wh REAL DEFAULT 0, drive_s INTEGER DEFAULT 0, charge_s INTEGER DEFAULT 0, on_s INTEGER DEFAULT 0, max_spd REAL DEFAULT 0, max_delta REAL DEFAULT 0, trips INTEGER DEFAULT 0, dirty INTEGER DEFAULT 1)',
  'CREATE TABLE speedbins(bin INTEGER PRIMARY KEY, km REAL, wh REAL)',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(useTestDb);

  test('everything version 2.8 recorded is still there', () async {
    final path = Phone.tempPath(), now = DateTime.now();
    final old = await openDatabase(path, version: 1, onCreate: (d, _) async {
      for (final q in _v28) {
        await d.execute(q);
      }
    });
    await old.insert('kv', {'k': 'engine', 'v': jsonEncode({'outAh': 1500.0, 'outWh': 115000.0, 'inWh': 119000.0, 'regenWh': 900.0, 'odo': 912.5, 'use': [130.0, 128.0], 'lastFullAt': 0, 'lowCells': []})});
    final b = old.batch();
    var ah = 270.0;
    for (var day = 6; day >= 1; day--) {
      final start = DateTime(now.year, now.month, now.day - day, 9);
      // an hour of driving with a GPS point every 5 s, then 5 hours at the charger
      for (var s = 0; s < 3600; s += 10) {
        ah -= 60 * 10 / 3600;
        b.insert('samples', {'t': start.millisecondsSinceEpoch + s * 1000, 'v': 78.0, 'i': -60.0, 'soc': (ah / 3.05).round(), 'cmin': 3.24, 'cmax': 3.26, 'temp': 30.0, 'spd': 40.0, 'lat': 33.70 + s * 1e-4, 'lon': 73.05, 'up': day > 2 ? 1 : 0});
        b.insert('gps', {'t': start.millisecondsSinceEpoch + s * 1000, 'lat': 33.70 + s * 1e-4, 'lon': 73.05, 'spd': 40.0, 'acc': 6.0, 'trip': 7 - day, 'up': 1});
      }
      b.insert('trips', {'start_t': start.millisecondsSinceEpoch, 'end_t': start.millisecondsSinceEpoch + 3600000, 'km': 40.0, 'ah': 60.0, 'wh': 4680.0, 'regen_wh': 10.0, 'soc_start': 88, 'soc_end': 68, 'max_a': 120.0, 'max_kw': 9.0, 'max_spd': 44.0, 'avg_spd': 40.0, 'move_s': 3500, 'up': 1});
      final plug = start.add(const Duration(hours: 10));
      for (var m = 0; m < 90; m++) {
        ah = math.min(275, ah + 40 / 60);
        b.insert('samples', {'t': plug.millisecondsSinceEpoch + m * 60000, 'v': 80.0, 'i': 40.0, 'soc': (ah / 3.05).round(), 'cmin': 3.33, 'cmax': 3.35, 'temp': 31.0, 'spd': 0.0, 'lat': 33.70, 'lon': 73.05, 'up': 1});
      }
      b.insert('charges', {'start_t': plug.millisecondsSinceEpoch, 'end_t': plug.millisecondsSinceEpoch + 90 * 60000, 'ah': 60.0, 'wh': 4800.0, 'soc_start': 68, 'soc_end': 88, 'v_start': 79.0, 'v_end': 80.0, 'max_a': 40.0, 'max_temp': 31.0, 'full': 0, 'grid_wh': 5300.0, 'cost': 350.0, 'up': 1});
    }
    b.insert('ir', {'t': now.millisecondsSinceEpoch - 86400000, 'r': 14.0, 'r25': 13.0, 'temp': 30.0, 'cells': '0.5,0.6'});
    b.insert('speedbins', {'bin': 2, 'km': 100.0, 'wh': 12000.0});
    await b.commit(noResult: true);
    Future<int> n(DatabaseExecutor d, String t) async => (await d.rawQuery('SELECT COUNT(*) AS n FROM $t')).first['n'] as int;
    final before = {for (final t in ['samples', 'gps', 'trips', 'charges', 'ir']) t: await n(old, t)};
    await old.close();

    final p = await Phone.start(path);
    await p.engine.catchUp();
    for (final t in before.entries) {
      expect(await n(p.db.db, t.key), t.value, reason: t.key);
    }
    expect(p.engine.odoKm, 912.5);
    expect(p.engine.trips.length, 6);
    expect(p.engine.trips.first['km'], closeTo(40, 1));
    expect(p.engine.book.now!.sessions.length, 6, reason: 'the old charges as sessions');
    expect(p.engine.book.now!.days.length, greaterThanOrEqualTo(6));
    expect((await p.db.query('samples', where: 'up = 0')).length, 720, reason: 'what waits for upload');
    await p.close();

    // back to 2.8: the same version number, and its own statements still work
    final back = await openDatabase(path, version: 1);
    await back.insert('trips', {'start_t': 1, 'soc_start': 50, 'start_lat': 33.7, 'start_lon': 73.05, 'up': 0});
    await back.insert('ir', {'t': 1, 'r': 14.0, 'r25': 13.0, 'temp': 30.0, 'cells': ''});
    expect(await n(back, 'trips'), 7);
    await back.close();
  });
}
