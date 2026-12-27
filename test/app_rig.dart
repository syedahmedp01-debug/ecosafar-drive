// The whole app on a test database, with its real fonts, for tests that open every screen.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:ecosafar_drive/app_state.dart';
import 'package:ecosafar_drive/bms/bms_service.dart';
import 'package:ecosafar_drive/cloud/cloud_car.dart';
import 'package:ecosafar_drive/cloud/inbox.dart';
import 'package:ecosafar_drive/cloud/links.dart';
import 'package:ecosafar_drive/cloud/remote_commands.dart';
import 'package:ecosafar_drive/cloud/uploader.dart';
import 'package:ecosafar_drive/core/clock.dart';
import 'package:ecosafar_drive/data/config.dart';
import 'package:ecosafar_drive/data/db.dart';
import 'package:ecosafar_drive/logic/engine.dart';
import 'package:ecosafar_drive/sensors/gps_service.dart';
import 'package:ecosafar_drive/ui/drive/route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

import 'car_sim.dart';

final _blank = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class BlankTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) => MemoryImage(_blank);
}

/// The app's fonts and icons, so that texts have their true widths.
Future<void> loadFonts([String dir = 'assets/fonts']) async {
  Future<ByteData> file(String p) async => ByteData.sublistView(File(p).readAsBytesSync());
  final b = FontLoader('Barlow');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    b.addFont(file('$dir/Barlow-$w.ttf'));
  }
  await b.load();
  await (FontLoader('DMSerif')..addFont(file('assets/fonts/DMSerifDisplay-Regular.ttf'))).load();
  final sdk = Platform.environment['FLUTTER_ROOT'];
  final icons = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (sdk != null && icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(file(icons.path))).load();
}

/// Answers the calls to Android with nothing special.
void quietNative() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('ecosafar/native'), (c) async => null);
}

/// Puts the app together on the database [path], without starting Bluetooth, GPS or uploads.
Future<AppState> openApp(String path) async {
  mapSource ??= BlankTiles.new;
  final a = AppState.I;
  a.db = Db();
  await a.db.open(path);
  a.cfg = AppConfig(a.db);
  await a.cfg.load();
  a.cfg.setupDone = true;
  a.admin = AdminGuard(a.cfg);
  a.gps = GpsService();
  a.bms = BmsService(a.cfg);
  a.engine = Engine(a.db, a.cfg, a.gps, a.bms);
  await a.engine.load();
  a.uploader = Uploader(a.db, a.cfg, a.engine);
  a.remote = RemoteCommands(a.db, a.bms, a.gps, a.engine);
  a.cloud = CloudCar(a.db);
  a.inbox = Inbox(a.db);
  a.links = Links(a.db, a.cfg, a.uploader);
  a.uploader
    ..remote = a.remote
    ..cloud = a.cloud
    ..inbox = a.inbox;
  await a.cloud.load();
  await a.inbox.load();
  await a.links.load();
  a.bms.stream.listen(a.engine.onBms);
  a.bms.events.listen(a.engine.onLinkEvent);
  a.bms.onDemoSpeed = a.gps.demoTick;
  a.gps.onFix = a.engine.onFix;
  await a.engine.book.run();
  a.ready.value = true;
  return a;
}

/// Lives [days] days with the car: a drive in the morning and one in the evening, a charge at night.
/// One night the phone is without the car for 40 minutes. Everything goes through the real engine.
Future<void> liveWithCar(AppState a, {int days = 9}) async {
  final real = clockNow, now = DateTime.now(), rnd = math.Random(3);
  final pack = Pack(real: 270);
  var t = DateTime(now.year, now.month, now.day - days, 8);
  clockNow = () => t;
  a.bms.state = LinkState.connected;

  void read(double amps, int seconds) {
    t = t.add(Duration(seconds: seconds));
    final x = pack.read(t, amps, seconds.toDouble());
    a.bms
      ..last = x
      ..lastFrameAt = t;
    a.engine.onBms(x);
  }

  Future<void> drive(int minutes, double way) async {
    var lat = 33.70 + (way > 0 ? 0 : 0.09), v = 0.0;
    for (var i = 0; i < minutes * 30; i++) {
      final stop = i % 150 > 135, last = v;
      v = stop ? math.max(0, v - 9) : math.min(38 + 26 * math.sin(i / 70), v + 5);
      lat += way * v / 3.6 * 2 / 111320;
      a.gps.feed({'t': t.millisecondsSinceEpoch, 'lat': lat, 'lon': 73.05 + rnd.nextDouble() * 1e-5, 'spd': v / 3.6, 'acc': 5.0, 'hdg': 0.0, 'prov': 'gps'});
      read(v < 1 ? -4 : (v < last ? 6 : -(18 + v * 1.1 + rnd.nextDouble() * 30)), 2);
      if (i % 200 == 0) await Future<void>.delayed(Duration.zero);
    }
    for (var i = 0; i < 90; i++) {
      read(-1.1, 5);
    }
    a.engine.tickNow();
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }

  for (var d = 0; d < days; d++) {
    t = DateTime(now.year, now.month, now.day - days + d, 8, 10);
    await drive(32 + d, 1);
    t = DateTime(t.year, t.month, t.day, 18, 30);
    await drive(38, -1);
    // at the charger, until the battery is full (some nights only for a while)
    t = DateTime(t.year, t.month, t.day, 21);
    var min = 0;
    while (pack.real < pack.cap - 1 && min < (d % 3 == 1 ? 120 : 540)) {
      read(pack.real > pack.cap * 0.96 ? 14 : 42, 60);
      if (d == 4 && min == 50) read(42, 2400);
      min++;
      if (min % 60 == 0) await Future<void>.delayed(Duration.zero);
    }
    if (pack.real >= pack.cap - 1) {
      pack
        ..counted = pack.rated
        ..real = pack.cap;
    }
    for (var i = 0; i < 40; i++) {
      read(0, 30);
    }
    a.engine.tickNow();
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  clockNow = real;
  await Future<void>.delayed(const Duration(milliseconds: 100));
  await a.engine.book.catchUp();
  await a.engine.book.run();
  await a.engine.refresh();
}
