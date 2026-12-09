import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'jk_protocol.dart';

/// Local SQLite storage. Everything stays on the phone.
class Db {
  late Database db;

  Future<void> open() async {
    final path = p.join(await getDatabasesPath(), 'ecosafar_drive.db');
    db = await openDatabase(path, version: 1, onCreate: (d, v) async {
      await d.execute('CREATE TABLE kv(k TEXT PRIMARY KEY, v TEXT)');
      await d.execute('CREATE TABLE samples(t INTEGER, v REAL, i REAL, soc INTEGER, cmin REAL, cmax REAL, temp REAL, mos REAL, spd REAL)');
      await d.execute('CREATE INDEX samples_t ON samples(t)');
      await d.execute('CREATE TABLE trips(id INTEGER PRIMARY KEY AUTOINCREMENT, start_t INTEGER, end_t INTEGER, km REAL, ah REAL, wh REAL, regen_wh REAL, soc_start INTEGER, soc_end INTEGER, max_a REAL)');
      await d.execute('CREATE TABLE charges(id INTEGER PRIMARY KEY AUTOINCREMENT, start_t INTEGER, end_t INTEGER, ah REAL, wh REAL, soc_start INTEGER, soc_end INTEGER, v_start REAL, v_end REAL, max_a REAL, max_temp REAL, full INTEGER)');
      await d.execute('CREATE TABLE ir(t INTEGER, r REAL, cells TEXT)');
      await d.execute('CREATE TABLE capacity(t INTEGER, ah REAL, efc REAL, method TEXT)');
      await d.execute('CREATE TABLE daily(day TEXT PRIMARY KEY, km REAL, out_wh REAL, in_wh REAL)');
    });
    final now = DateTime.now();
    await db.delete('samples', where: 't < ?', whereArgs: [now.subtract(const Duration(days: 30)).millisecondsSinceEpoch]);
    await db.delete('ir', where: 't < ?', whereArgs: [now.subtract(const Duration(days: 400)).millisecondsSinceEpoch]);
  }

  Future<List<Map<String, Object?>>> query(String table,
          {String? where, List<Object?>? whereArgs, String? orderBy, int? limit}) =>
      db.query(table, where: where, whereArgs: whereArgs, orderBy: orderBy, limit: limit);

  Future<int> insert(String table, Map<String, Object?> values) => db.insert(table, values);

  Future<String?> get(String k) async {
    final r = await db.query('kv', where: 'k = ?', whereArgs: [k]);
    return r.isEmpty ? null : r.first['v'] as String?;
  }

  Future<void> set(String k, String v) =>
      db.insert('kv', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> addDaily(String day, double km, double outWh, double inWh) async {
    final n = await db.rawUpdate(
        'UPDATE daily SET km = km + ?, out_wh = out_wh + ?, in_wh = in_wh + ? WHERE day = ?', [km, outWh, inWh, day]);
    if (n == 0) {
      await db.insert('daily', {'day': day, 'km': km, 'out_wh': outWh, 'in_wh': inWh});
    }
  }

  Future<void> wipe() async {
    for (final t in ['samples', 'trips', 'charges', 'ir', 'capacity', 'daily']) {
      await db.delete(t);
    }
    await db.delete('kv', where: 'k = ?', whereArgs: ['engine']);
  }
}

/// User settings (editable in the Settings tab).
class Settings {
  final Db db;
  double ratedAh = 305;
  double reservePct = 5; // capacity kept back from the range estimate
  double defaultKmPerAh = 0.70; // used until enough trips are logged
  double kwhPrice = 60; // Rs per kWh from the grid
  double petrolPrice = 265; // Rs per litre
  double petrolKmL = 14; // petrol Mehran km per litre
  double ratedCycles = 4500; // cell rating at your depth of discharge
  JkLayout layout = JkLayout.auto;
  String deviceId = '';

  Settings(this.db);

  Future<void> load() async {
    final s = await db.get('settings');
    if (s == null) return;
    final m = jsonDecode(s) as Map<String, dynamic>;
    double g(String k, double d) => (m[k] as num?)?.toDouble() ?? d;
    ratedAh = g('ratedAh', ratedAh);
    reservePct = g('reservePct', reservePct);
    defaultKmPerAh = g('defaultKmPerAh', defaultKmPerAh);
    kwhPrice = g('kwhPrice', kwhPrice);
    petrolPrice = g('petrolPrice', petrolPrice);
    petrolKmL = g('petrolKmL', petrolKmL);
    ratedCycles = g('ratedCycles', ratedCycles);
    layout = JkLayout.values[(m['layout'] as int?) ?? 0];
    deviceId = (m['deviceId'] as String?) ?? '';
  }

  Future<void> save() => db.set(
      'settings',
      jsonEncode({
        'ratedAh': ratedAh,
        'reservePct': reservePct,
        'defaultKmPerAh': defaultKmPerAh,
        'kwhPrice': kwhPrice,
        'petrolPrice': petrolPrice,
        'petrolKmL': petrolKmL,
        'ratedCycles': ratedCycles,
        'layout': layout.index,
        'deviceId': deviceId,
      }));
}
