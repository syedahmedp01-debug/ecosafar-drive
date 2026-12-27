import 'dart:async';

import 'package:flutter/foundation.dart';

import 'bms/bms_service.dart';
import 'cloud/cloud_car.dart';
import 'cloud/inbox.dart';
import 'cloud/links.dart';
import 'cloud/remote_commands.dart';
import 'cloud/uploader.dart';
import 'core/errors.dart';
import 'core/theme.dart';
import 'data/config.dart';
import 'data/db.dart';
import 'logic/engine.dart';
import 'platform/home_widget.dart';
import 'platform/native.dart';
import 'sensors/gps_service.dart';

/// Wires everything together. Runs at process start, with or without UI,
/// so logging continues when the app is closed (the Android side keeps the
/// process alive with a foreground service).
class AppState {
  static final AppState I = AppState._();
  AppState._();

  late Db db;
  late AppConfig cfg;
  late AdminGuard admin;
  late GpsService gps;
  late BmsService bms;
  late Engine engine;
  late Uploader uploader;
  late RemoteCommands remote;
  late CloudCar cloud;
  late Inbox inbox;
  late Links links;
  late final HomeWidget widget = HomeWidget(this);

  final ValueNotifier<bool> ready = ValueNotifier(false);
  final ValueNotifier<String?> startError = ValueNotifier(null);
  String phoneModel = '';
  bool _running = false;
  Future<void>? _initFuture;

  Future<void> init() => _initFuture ??= _safeInit();

  Future<void> _safeInit() async {
    try {
      await _init();
    } catch (e, s) {
      AppErrors.record(e, s);
      startError.value = e.toString();
      debugPrint('APP: start error $e');
    }
  }

  /// Used by the error screen.
  Future<void> retry() async {
    startError.value = null;
    _initFuture = null;
    await init();
  }

  Future<void> _init() async {
    db = Db();
    await db.open();
    cfg = AppConfig(db);
    await cfg.load();
    ThemeCtl.mode.value = cfg.themeMode;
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
    remote = RemoteCommands(db, bms, gps, engine);
    cloud = CloudCar(db)..addListener(_fromCloud);
    inbox = Inbox(db);
    links = Links(db, cfg, uploader);
    uploader
      ..remote = remote
      ..cloud = cloud
      ..inbox = inbox;
    await remote.load();
    await cloud.load();
    await inbox.load();
    await links.load();
    bms.stream.listen(engine.onBms);
    bms.events.listen(engine.onLinkEvent);
    bms.onDemoSpeed = gps.demoTick;
    gps.onFix = engine.onFix;
    AppErrors.sink = (m) => engine.event('app_error', m);
    phoneModel = await Native.deviceInfo();
    final crash = await Native.takeCrash();
    if (crash != null) {
      AppErrors.lastNativeCrash = crash;
      await engine.event('app_crash', crash.length > 900 ? crash.substring(0, 900) : crash);
    }
    ready.value = true;
    if (cfg.setupDone) await startRuntime();
  }

  bool get running => _running;

  /// Starts background logging: foreground service, BMS link, GPS, uploads.
  Future<void> startRuntime() async {
    if (_running) return;
    _running = true;
    debugPrint('APP: runtime started');
    try {
      await Native.startService('EcoSafar · ${cfg.displayName}', 'Starting…');
    } catch (e, s) {
      AppErrors.record(e, s);
    }
    await Native.setAutostart(true);
    engine.startTimers();
    await bms.init();
    Future.delayed(const Duration(seconds: 3), gps.start);
    uploader.start();
    widget.start();
    // old readings are worked through with the new method when the app has settled
    Future.delayed(const Duration(seconds: 12), engine.catchUp);
  }

  /// What EcoSafar's server knows about this car that this phone may not.
  void _fromCloud() {
    final before = (engine.ownerSoh, engine.cloudRealAh);
    engine
      ..ownerSoh = cloud.ownerSoh
      ..cloudRealAh = cloud.realAh;
    if (before != (engine.ownerSoh, engine.cloudRealAh)) engine.figuresChanged();
  }

  Future<void> startDemo() async {
    await engine.resetLive(demo: true);
    bms.startDemo(cfg.ratedAh, cfg.cellsSeries);
  }

  Future<void> stopDemo() async {
    bms.stopDemo(); // the engine resets itself on the 'demo_stopped' event
  }
}
