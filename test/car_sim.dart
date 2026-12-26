// A car with a phone in it, for tests: the real engine on a real database, fed with readings.
import 'dart:io';
import 'dart:math' as math;

import 'package:ecosafar_drive/bms/bms_service.dart';
import 'package:ecosafar_drive/bms/jk_protocol.dart';
import 'package:ecosafar_drive/data/config.dart';
import 'package:ecosafar_drive/data/db.dart';
import 'package:ecosafar_drive/logic/battery_book.dart';
import 'package:ecosafar_drive/logic/engine.dart';
import 'package:ecosafar_drive/sensors/gps_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void useTestDb() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  kInlineCompute = true;
}

class Phone {
  final Db db;
  final AppConfig cfg;
  late final GpsService gps = GpsService();
  late final BmsService bms = BmsService(cfg);
  late final Engine engine = Engine(db, cfg, gps, bms);
  Phone(this.db, this.cfg);

  /// Starts the app on the database file [path] (a second start = the app was closed and opened).
  static Future<Phone> start(String path) async {
    final db = Db();
    await db.open(path);
    final cfg = AppConfig(db);
    await cfg.load();
    final p = Phone(db, cfg);
    p.gps.onFix = p.engine.onFix;
    p.bms.state = LinkState.connected;
    await p.engine.load();
    return p;
  }

  static String tempPath() => '${Directory.systemTemp.createTempSync('eco').path}/car.db';

  /// Lets what is being written finish, then closes the file.
  Future<void> close() async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await db.db.close();
  }
}

/// The battery: [ah] really in it, and what its BMS makes of that.
class Pack {
  double real, cap, counted, rated;
  Pack({required this.real, this.cap = 286, double? counted, this.rated = 305}) : counted = counted ?? real;

  int? forceSoc;
  double top = 0;

  BmsData read(DateTime t, double amps, double seconds) {
    real = math.max(0, math.min(cap, real + amps * seconds / 3600));
    counted = math.max(0, math.min(rated, counted + amps * seconds / 3600));
    final soc = forceSoc ?? (counted / rated * 100).round();
    final v = 3.22 + 0.0011 * real / cap * 100 + amps * 0.00025;
    return BmsData(
      t: t, layout: JkLayout.s24, cells: [for (var k = 0; k < 24; k++) v + 0.0005 * (k % 5) + (k == 7 ? top : 0)],
      wireRes: const [], voltage: v * 24, current: amps, mosTemp: 34, balanceCurrent: 0,
      remainingAh: soc >= 100 ? rated : counted, nominalAh: rated, cycleAh: 9000, temps: const [28.0, 28.5],
      soc: soc, soh: 100, cycles: 31, balancing: 0, alarms: 0, runtimeS: 1000, wireWarnings: 0,
      chargeOn: true, dischargeOn: true, precharging: false, heating: false,
    );
  }
}
