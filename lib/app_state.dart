import 'dart:async';

import 'package:flutter/foundation.dart';

import 'bms/bms_service.dart';
import 'cloud/uploader.dart';
import 'data/config.dart';
import 'data/db.dart';
import 'logic/engine.dart';
import 'platform/native.dart';
import 'sensors/gps_service.dart';

/// Wires everything together. Runs at process start, with or without UI,
/// so logging continues when the app is closed (the Android side keeps the
/// process alive with a foreground service).
class AppState {
  static final AppState I = AppState._();
  AppState._();

  late final Db db;
  late final AppConfig cfg;
  late final AdminGuard admin;
  late final GpsService gps;
  late final BmsService bms;
  late final Engine engine;
  late final Uploader uploader;

  final ValueNotifier<bool> ready = ValueNotifier(false);
  bool _running = false;
  Future<void>? _initFuture;

  Future<void> init() => _initFuture ??= _init();

  Future<void> _init() async {
    db = Db();
    await db.open();
    cfg = AppConfig(db);
    await cfg.load();
    if (cfg.deviceId.isEmpty) {
      cfg.deviceId = AppConfig.newId();
      await cfg.save();
    }
    admin = AdminGuard(cfg);
    gps = GpsService();
    bms = BmsService(cfg);
    engine = Engine(db, cfg, gps, bms);
    await engine.load();
    uploader = Uploader(db, cfg, engine);
    bms.stream.listen(engine.onBms);
    bms.events.listen(engine.onLinkEvent);
    bms.onDemoSpeed = gps.demoTick;
    gps.onFix = engine.onFix;
    ready.value = true;
    if (cfg.setupDone) await startRuntime();
  }

  bool get running => _running;

  /// Starts background logging: foreground service, BMS link, GPS, uploads.
  Future<void> startRuntime() async {
    if (_running) return;
    _running = true;
    await Native.startService('EcoSafar · ${cfg.displayName}', 'Starting…');
    await Native.setAutostart(true);
    engine.startTimers();
    await bms.init();
    Future.delayed(const Duration(seconds: 3), gps.start);
    uploader.start();
  }

  Future<void> startDemo() async {
    await engine.resetLive();
    bms.startDemo(cfg.ratedAh, cfg.cellsSeries);
  }

  Future<void> stopDemo() async {
    bms.stopDemo();
    await engine.resetLive();
  }
}
