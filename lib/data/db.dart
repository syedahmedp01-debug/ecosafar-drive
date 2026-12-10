import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/format.dart';

/// Local SQLite store. Everything is kept on the phone first; rows with up = 0
/// are still waiting to be uploaded.
class Db {
  late Database db;

  Future<void> open() async {
    final path = p.join(await getDatabasesPath(), 'ecosafar_v2.db');
    db = await openDatabase(path, version: 1, onCreate: (d, v) async {
      const s = [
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
      for (final q in s) {
        await d.execute(q);
      }
    });
    await prune();
  }

  /// Keeps the phone storage small: uploaded detail rows older than 60 days go.
  Future<void> prune() async {
    final old = DateTime.now().subtract(const Duration(days: 60)).millisecondsSinceEpoch;
    final veryOld = DateTime.now().subtract(const Duration(days: 365)).millisecondsSinceEpoch;
    await db.delete('samples', where: 't < ? AND up = 1', whereArgs: [old]);
    await db.delete('gps', where: 't < ? AND up = 1', whereArgs: [old]);
    await db.delete('samples', where: 't < ?', whereArgs: [veryOld]);
    await db.delete('gps', where: 't < ?', whereArgs: [veryOld]);
    await db.delete('ir', where: 't < ?', whereArgs: [veryOld]);
  }

  Future<String?> get(String k) async {
    final r = await db.query('kv', where: 'k = ?', whereArgs: [k]);
    return r.isEmpty ? null : r.first['v'] as String?;
  }

  Future<void> set(String k, String v) =>
      db.insert('kv', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<List<Map<String, Object?>>> query(String table,
          {String? where, List<Object?>? whereArgs, String? orderBy, int? limit, List<String>? columns}) =>
      db.query(table, columns: columns, where: where, whereArgs: whereArgs, orderBy: orderBy, limit: limit);

  Future<int> insert(String table, Map<String, Object?> values) => db.insert(table, values);

  Future<int> update(String table, Map<String, Object?> values, String where, List<Object?> args) =>
      db.update(table, values, where: where, whereArgs: args);

  Future<int> count(String table, [String where = 'up = 0']) async {
    final r = await db.rawQuery('SELECT COUNT(*) AS n FROM $table WHERE $where');
    return (r.first['n'] as int?) ?? 0;
  }

  /// Adds today's running totals to the daily row.
  Future<void> addDaily(DateTime t,
      {double km = 0,
      double outWh = 0,
      double inWh = 0,
      double regenWh = 0,
      int driveS = 0,
      int chargeS = 0,
      int onS = 0,
      double maxSpd = 0,
      double maxDelta = 0,
      int trips = 0}) async {
    final day = dayKey(t);
    final n = await db.rawUpdate(
        'UPDATE daily SET km = km + ?, out_wh = out_wh + ?, in_wh = in_wh + ?, regen_wh = regen_wh + ?, '
        'drive_s = drive_s + ?, charge_s = charge_s + ?, on_s = on_s + ?, max_spd = MAX(max_spd, ?), '
        'max_delta = MAX(max_delta, ?), trips = trips + ?, dirty = 1 WHERE day = ?',
        [km, outWh, inWh, regenWh, driveS, chargeS, onS, maxSpd, maxDelta, trips, day]);
    if (n == 0) {
      await db.insert('daily', {
        'day': day,
        'km': km,
        'out_wh': outWh,
        'in_wh': inWh,
        'regen_wh': regenWh,
        'drive_s': driveS,
        'charge_s': chargeS,
        'on_s': onS,
        'max_spd': maxSpd,
        'max_delta': maxDelta,
        'trips': trips,
        'dirty': 1,
      });
    }
  }

  Future<void> addSpeedBin(int bin, double km, double wh) async {
    final n = await db.rawUpdate('UPDATE speedbins SET km = km + ?, wh = wh + ? WHERE bin = ?', [km, wh, bin]);
    if (n == 0) await db.insert('speedbins', {'bin': bin, 'km': km, 'wh': wh});
  }

  Future<void> wipe() async {
    for (final t in ['samples', 'gps', 'trips', 'charges', 'events', 'ir', 'capacity', 'daily', 'speedbins']) {
      await db.delete(t);
    }
    await db.delete('kv', where: 'k = ?', whereArgs: ['engine']);
  }
}
