import 'package:wakelock_plus/wakelock_plus.dart';
import 'bms_service.dart';
import 'db.dart';
import 'engine.dart';
import 'gps_service.dart';

/// Wires the services together. One instance for the whole app.
class AppState {
  static final AppState I = AppState._();
  AppState._();

  late Db db;
  late Settings settings;
  late GpsService gps;
  late BmsService bms;
  late Engine engine;

  Future<void> init() async {
    db = Db();
    await db.open();
    settings = Settings(db);
    await settings.load();
    gps = GpsService();
    bms = BmsService(settings.layout)
      ..savedId = settings.deviceId.isEmpty ? null : settings.deviceId
      ..demoRatedAh = settings.ratedAh
      ..onDemoSpeed = gps.demoTick
      ..onSaveDevice = (id) {
        settings.deviceId = id;
        settings.save();
      };
    engine = Engine(db, settings, gps);
    await engine.load();
    bms.stream.listen(engine.onData);
    bms.addListener(() {
      if (bms.state == LinkState.connected) {
        gps.start();
        WakelockPlus.enable();
      } else if (bms.state == LinkState.demo) {
        WakelockPlus.enable();
      } else if (bms.state == LinkState.disconnected) {
        WakelockPlus.disable();
      }
    });
  }
}
