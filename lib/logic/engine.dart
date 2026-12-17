import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../bms/bms_service.dart';
import '../bms/jk_protocol.dart';
import '../core/format.dart';
import '../core/mathx.dart';
import '../data/config.dart';
import '../data/db.dart';
import '../platform/native.dart';
import '../sensors/gps_service.dart';
import 'drive_detector.dart';

class IrEvent {
  final DateTime t;
  final double rMilli, r25Milli, temp;
  final List<double> cellsMilli;
  IrEvent(this.t, this.rMilli, this.r25Milli, this.temp, this.cellsMilli);
}

class CurvePoint {
  final DateTime t;
  final double v, i;
  final int soc;
  CurvePoint(this.t, this.v, this.i, this.soc);
}

class AlertItem {
  final String key, title, body;
  final int level; // 0 info, 1 warning, 2 critical
  AlertItem(this.key, this.level, this.title, this.body);
}

class Tip {
  final int level;
  final String text;
  Tip(this.level, this.text);
}

class Summary {
  double km = 0, outWh = 0, inWh = 0, regenWh = 0, driveS = 0, chargeS = 0;
  int trips = 0, days = 0;
  final AppConfig cfg;
  Summary(this.cfg);
  double get kwh => outWh / 1000;
  double get gridKwh => kwh / cfg.chargerEff;
  double get cost => gridKwh * cfg.kwhPrice;
  double get petrolCost => cfg.petrolKmL > 0 ? km / cfg.petrolKmL * cfg.petrolPrice : 0;
  double get saved => petrolCost - cost;
  double get whPerKm => km > 0.5 ? outWh / km : double.nan;
  double get rsPerKm => km > 0.5 ? cost / km : double.nan;
  // ~2.31 kg CO2 per litre of petrol, ~0.45 kg per kWh from the Pakistan grid (estimates)
  double get co2SavedKg => (cfg.petrolKmL > 0 ? km / cfg.petrolKmL * 2.31 : 0) - gridKwh * 0.45;
}

enum VehicleMode { parked, on, driving, charging }

/// All the vehicle logic: trips, charging, energy, range, health and alerts.
class Engine extends ChangeNotifier {
  final Db db;
  final AppConfig cfg;
  final GpsService gps;
  final BmsService bms;
  Engine(this.db, this.cfg, this.gps, this.bms);

  bool get persist => bms.state != LinkState.demo;

  BmsData? d;
  DateTime? _lastT;
  DateTime _lastUi = DateTime.fromMillisecondsSinceEpoch(0);

  // ---- ignition ----
  bool ignition = false;
  DateTime? ignitionSince;
  late final DriveDetector drive = DriveDetector(cfg.ignitionAmps);

  // ---- trip ----
  bool tripActive = false;
  int? tripId;
  DateTime? tripStart;
  double tripAh = 0, tripWh = 0, tripRegenAh = 0, tripRegenWh = 0, tripMaxA = 0, tripMaxKw = 0, tripMaxSpd = 0;
  double tripMoveS = 0, tripMaxTemp = 0, _tripOdo0 = 0;
  int tripSoc0 = 0, tripHarsh = 0;
  double? tripLat0, tripLon0;
  DateTime? _lastHarsh;
  final List<List<double>> liveTrack = [];
  Fix? _lastTrackFix;

  // ---- charging ----
  bool charging = false, chgFromLow = false, chgFull = false;
  bool _chgCapDone = false;
  DateTime? chgStart;
  double chgAh = 0, chgWh = 0, chgMaxA = 0, chgMaxT = 0, chgV0 = 0;
  int chgSoc0 = 0;
  double _chgOn = 0, _chgOff = 0, _pendAh = 0, _pendWh = 0;
  /// Seconds of this charge with no data that the BMS counter could not fill in.
  double _chgGapS = 0;
  final List<CurvePoint> chgCurve = [];

  // ---- persisted counters ----
  double totalOutAh = 0, totalOutWh = 0, totalInWh = 0, totalRegenWh = 0, odoKm = 0;
  bool fullAnchor = false, _deepCapDone = false;
  double netAhSinceFull = 0;
  DateTime? lowAnchorAt, lastFullAt;
  List<int> lowCellCount = [];

  // ---- daily accumulators (flushed every minute) ----
  double _dOut = 0, _dIn = 0, _dRegen = 0, _dDrive = 0, _dCharge = 0, _dOn = 0, _dMaxSpd = 0, _dMaxDelta = 0;
  int _dTrips = 0;
  double _lastOdo = 0;
  DateTime? _lastFlush, _lastSample, _lastNotif, _lastLowCell;
  String _lastNotifText = '';

  // ---- speed bins (window based) ----
  double _wKm0 = -1, _wWh = 0, _wS = 0;
  final Map<int, List<double>> speedBins = {}; // bin -> [km, wh]

  // ---- caches for the screens ----
  List<Map<String, Object?>> trips = [], charges = [], daily = [], capPts = [], recentEvents = [];

  // ---- demo ledger: what a demo run "recorded", kept in memory only ----
  final List<Map<String, Object?>> _demoTrips = [], _demoCharges = [];
  final Map<int, List<List<double>>> demoTracks = {};
  final Map<String, double> _demoDay = {};
  double _demoOdo = 0;
  int _demoIds = 0;

  /// Odometer including what has not been saved yet (and demo kilometres in demo mode).
  double get odoNowKm => odoKm + _demoOdo + math.max(0, gps.odoKm - _lastOdo);
  final List<IrEvent> ir = [];
  double whPerKm = 110, loggedKm = 0;
  bool whKmMeasured = false;
  final List<AlertItem> active = [];
  final Map<String, DateTime> _cooldown = {};
  int _lastAlarms = 0;
  Timer? _timer;

  static const binLabels = ['0–20', '20–40', '40–60', '60–80', '80+'];

  VehicleMode get mode {
    if (charging) return VehicleMode.charging;
    if (tripActive) return VehicleMode.driving;
    if (ignition) return VehicleMode.on;
    return VehicleMode.parked;
  }

  /// The car's BMS is switched on and off with the car, so no data from the BMS = the car is off.
  /// (While driving, a short Bluetooth gap keeps the trip going: see the car-off rule in _tick.)
  bool get carOff =>
      bms.state != LinkState.demo && !bms.streaming && !tripActive && !charging && !ignition;

  /// "Car off", "Car on" (BMS on, standing), "Driving" or "Charging".
  String get modeLabel => carOff ? 'Car off' : const ['Car on', 'Car on', 'Driving', 'Charging'][mode.index];

  // ======================= load =======================

  /// Counters, resistance history and speed bins as saved on the phone.
  Future<void> _loadState() async {
    totalOutAh = totalOutWh = totalInWh = totalRegenWh = odoKm = netAhSinceFull = 0;
    fullAnchor = false;
    _deepCapDone = false;
    lastFullAt = null;
    lowCellCount = [];
    final js = await db.get('engine');
    if (js != null) {
      final m = jsonDecode(js) as Map<String, dynamic>;
      double g(String k) => (m[k] as num?)?.toDouble() ?? 0;
      totalOutAh = g('outAh');
      totalOutWh = g('outWh');
      totalInWh = g('inWh');
      totalRegenWh = g('regenWh');
      odoKm = g('odo');
      netAhSinceFull = g('netAhSinceFull');
      fullAnchor = m['fullAnchor'] == true;
      _deepCapDone = m['deepCapDone'] == true;
      final lf = (m['lastFullAt'] as num?)?.toInt();
      if (lf != null && lf > 0) lastFullAt = DateTime.fromMillisecondsSinceEpoch(lf);
      lowCellCount = ((m['lowCells'] as List?) ?? []).map((e) => (e as num).toInt()).toList();
    }
    ir.clear();
    final rows = await db.query('ir', orderBy: 't DESC', limit: 3000);
    for (final r in rows.reversed) {
      final c = (r['cells'] as String?) ?? '';
      ir.add(IrEvent(DateTime.fromMillisecondsSinceEpoch(r['t'] as int), (r['r'] as num).toDouble(),
          (r['r25'] as num?)?.toDouble() ?? (r['r'] as num).toDouble(), (r['temp'] as num?)?.toDouble() ?? 25,
          c.isEmpty ? <double>[] : c.split(',').map(double.parse).toList()));
    }
    speedBins.clear();
    for (final r in await db.query('speedbins')) {
      speedBins[r['bin'] as int] = [(r['km'] as num).toDouble(), (r['wh'] as num).toDouble()];
    }
  }

  Future<void> load() async {
    whPerKm = cfg.defaultWhKm;
    await _loadState();
    await refresh();
    if (charges.isNotEmpty) {
      final c = charges.first;
      final pts = await db.query('samples',
          where: 't >= ? AND t <= ?', whereArgs: [c['start_t'], c['end_t']], orderBy: 't ASC', limit: 3000);
      chgCurve.addAll(pts.map((p) => CurvePoint(DateTime.fromMillisecondsSinceEpoch(p['t'] as int),
          (p['v'] as num).toDouble(), (p['i'] as num).toDouble(), (p['soc'] as int?) ?? 0)));
    }
    // A trip left open because the app was killed: close it from its GPS points.
    final open = await db.query('trips', where: 'end_t IS NULL');
    for (final t in open) {
      final pts = await db.query('gps', where: 'trip = ?', whereArgs: [t['id']], orderBy: 't');
      if (pts.length < 2) {
        await db.db.delete('trips', where: 'id = ?', whereArgs: [t['id']]);
        continue;
      }
      var km = 0.0, maxSpd = 0.0;
      for (var i = 1; i < pts.length; i++) {
        km += haversineM((pts[i - 1]['lat'] as num).toDouble(), (pts[i - 1]['lon'] as num).toDouble(),
                (pts[i]['lat'] as num).toDouble(), (pts[i]['lon'] as num).toDouble()) /
            1000;
        maxSpd = math.max(maxSpd, ((pts[i]['spd'] as num?) ?? 0).toDouble());
      }
      final endT = pts.last['t'] as int;
      final hours = math.max(1, endT - (t['start_t'] as int)) / 3600000;
      await db.update(
          'trips',
          {
            'end_t': endT,
            'km': km,
            'ah': 0,
            'wh': 0,
            'regen_wh': 0,
            'soc_end': t['soc_start'],
            'max_spd': maxSpd,
            'avg_spd': km / hours,
            'end_lat': pts.last['lat'],
            'end_lon': pts.last['lon'],
            'up': 0,
          },
          'id = ?',
          [t['id']]);
    }
    if (open.isNotEmpty) await refresh();
    if (persist) {
      final boot = await Native.takeBootStart();
      await event('app_start', boot ? 'v2.7 · started by itself after the phone restarted' : 'v2.7');
      if (boot) debugPrint('APP: started after phone restart');
      await _reportDowntime(boot);
    }
  }

  // ---- when the phone stopped the app: for how long, and Android's own reason ----
  static String exitReason(int r, String desc) {
    final what = switch (r) {
      10 => 'stopped by the user or a cleaner app (swiped away / Force stop)',
      11 => 'stopped by the user (task manager)',
      2 => 'closed by the phone (battery saver / app killer)',
      3 => 'closed by the phone (low memory)',
      9 => 'closed by the phone for using too much battery',
      13 => 'closed by the phone',
      14 => 'frozen by the phone',
      4 || 5 => 'the app crashed',
      6 => 'the app stopped responding',
      8 => 'a permission was changed',
      15 || 16 => 'the app was updated or switched off',
      1 => 'the app stopped itself',
      _ => 'unknown reason',
    };
    return desc.isEmpty ? what : '$what ("$desc")';
  }

  Future<void> _reportDowntime(bool boot) async {
    final d = await Native.downtime();
    final from = (d['aliveAt'] as num?)?.toInt() ?? 0;
    if (from <= 0) return;
    final now = (d['now'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
    final bootAt = (d['bootAt'] as num?)?.toInt() ?? 0;
    final gapMin = (now - from) / 60000;
    if (gapMin < 5) return;
    // the first exit after the app was last seen alive is the one that stopped it
    final exits = ((d['exits'] as List?) ?? const [])
        .whereType<Map>()
        .where((e) => ((e['t'] as num?) ?? 0) >= from - 120000)
        .toList()
      ..sort((x, y) => ((x['t'] as num?) ?? 0).compareTo((y['t'] as num?) ?? 0));
    final first = exits.isEmpty ? null : exits.first;
    final exitAt = ((first?['t'] as num?) ?? 0).toInt();
    String why;
    if (bootAt > from && (first == null || exitAt > bootAt - 60000)) {
      why = 'the phone was switched off or restarted (off about ${_mins((bootAt - from) / 60000)})';
    } else if (first != null) {
      why = exitReason((first['reason'] as num?)?.toInt() ?? 0, '${first['desc'] ?? ''}');
      if (bootAt > from) why = '$why, later the phone was restarted';
    } else {
      why = 'closed by the phone (no reason given by this phone)';
    }
    final rev = '${d['revivedBy'] ?? ''}'.split('|');
    final self = boot ? 'phone restart' : 'app opened';
    final back = rev.first.isEmpty
        ? self
        : (rev.length > 1 && rev[1] == 'ok' ? rev.first : '$self (Android blocked the automatic restart: ${rev.first})');
    final f = DateTime.fromMillisecondsSinceEpoch(from), t = DateTime.fromMillisecondsSinceEpoch(now);
    final detail = 'Not recording for ${_mins(gapMin)} (${hm(f)}–${hm(t)}): $why. Back by: $back';
    debugPrint('APP: $detail');
    await event('app_stopped', detail);
  }

  static String _mins(double m) =>
      m < 90 ? '${m.round()} min' : (m < 2880 ? '${(m / 60).toStringAsFixed(1)} h' : '${(m / 1440).round()} days');

  // ---- phone health: settings that let this phone stop the app, reported to EcoSafar ----
  String phoneIssues = '';
  DateTime? _lastPhoneCheck;

  static const oemBrands = ['xiaomi', 'redmi', 'poco', 'oppo', 'realme', 'oneplus', 'vivo', 'iqoo', 'infinix', 'tecno',
    'itel', 'huawei', 'honor', 'samsung'];

  Future<void> _checkPhone() async {
    final h = await Native.health();
    if (h.isEmpty) return;
    final brand = '${h['brand'] ?? ''}'.toLowerCase();
    final list = <String>[
      if (h['location'] != true) 'Location permission off',
      if (h['location'] == true && h['backgroundLocation'] != true) 'Location not "Allow all the time"',
      if (h['locationOn'] == false) 'Phone location switched off',
      if (h['bluetoothPermission'] != true) 'Bluetooth permission off',
      if (h['bluetoothOn'] == false) 'Bluetooth switched off',
      if (h['notifications'] != true) 'Notifications off',
      if (h['unrestricted'] != true) 'Battery not "Unrestricted"',
      if (h['bgRestricted'] == true) 'Battery set to "Restricted" for EcoSafar',
      if (h['bucket'] == 45) 'Android restricted the app as rarely used',
      if (h['powerSave'] == true) 'Battery saver on',
      if (oemBrands.contains(brand) && !cfg.oemDone) '${h['brand']} background settings not done',
    ];
    phoneIssues = list.join('; ');
    final report = '${phoneIssues.isEmpty ? 'All phone settings OK' : phoneIssues} · ${h['brand']} ${h['model']} '
        '(Android sdk ${h['sdk']})';
    if (report != cfg.phoneReport) {
      cfg.phoneReport = report;
      await cfg.save();
      debugPrint('APP: phone check: $report');
      await event('phone_setup', report);
    }
  }

  Future<void> refresh() async {
    trips = List.of(await db.query('trips', where: 'end_t IS NOT NULL', orderBy: 'start_t DESC', limit: 500));
    charges = List.of(await db.query('charges', orderBy: 'start_t DESC', limit: 200));
    daily = List.of(await db.query('daily', orderBy: 'day DESC', limit: 400));
    capPts = List.of(await db.query('capacity', orderBy: 't ASC'));
    recentEvents = List.of(await db.query('events', orderBy: 't DESC', limit: 60));
    if (_demoTrips.isNotEmpty) trips = [..._demoTrips, ...trips];
    if (_demoCharges.isNotEmpty) charges = [..._demoCharges, ...charges];
    if (_demoDay.isNotEmpty) {
      final key = dayKey(DateTime.now());
      final i = daily.indexWhere((r) => r['day'] == key);
      final row = i >= 0 ? Map<String, Object?>.of(daily[i]) : <String, Object?>{'day': key};
      for (final e in _demoDay.entries) {
        final cur = (row[e.key] as num?)?.toDouble() ?? 0;
        row[e.key] = e.key.startsWith('max_') ? math.max(cur, e.value) : cur + e.value;
      }
      for (final k in ['km', 'out_wh', 'in_wh', 'regen_wh', 'drive_s', 'charge_s', 'on_s', 'trips', 'max_spd', 'max_delta']) {
        row[k] ??= 0;
      }
      if (i >= 0) {
        daily[i] = row;
      } else {
        daily.insert(0, row);
      }
    }
    _calcConsumption();
    notifyListeners();
  }

  void _clearDemoLedger() {
    _demoTrips.clear();
    _demoCharges.clear();
    demoTracks.clear();
    _demoDay.clear();
    _demoOdo = 0;
  }

  void _calcConsumption() {
    loggedKm = 0;
    final e = Ewma(200);
    for (final t in trips.reversed) {
      final km = (t['km'] as num).toDouble(), wh = (t['wh'] as num).toDouble();
      loggedKm += km;
      if (km >= 1 && wh > 0) e.add(wh / km, km);
    }
    if (loggedKm >= 10 && e.value != null) {
      whPerKm = clampD(e.value!, 40, 400);
      whKmMeasured = true;
    } else {
      whPerKm = cfg.defaultWhKm;
      whKmMeasured = false;
    }
  }

  void startTimers() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
  }

  // ======================= events =======================

  Future<void> event(String type, [String detail = '']) async {
    final f = gps.hasFix ? gps.last : null;
    final row = <String, Object?>{
      't': DateTime.now().millisecondsSinceEpoch,
      'type': type,
      'detail': detail,
      'lat': f?.lat,
      'lon': f?.lon,
    };
    recentEvents.insert(0, row);
    if (recentEvents.length > 60) recentEvents.removeLast();
    if (persist) await db.insert('events', row);
  }

  void onLinkEvent(String e) {
    if (e == 'demo_stopped') {
      unawaited(resetLive());
      return;
    }
    if (!persist) return;
    // the BMS goes off with the car: not a problem (the car-off rule records it after 2 minutes)
    if (e == 'bms_disconnected') return;
    if (e.startsWith('setting:') || e.startsWith('switch:')) {
      event('bms_setting', e);
    } else {
      event(e);
    }
  }

  // ======================= live data =======================

  void onBms(BmsData x) {
    final p = d;
    d = x;
    final t = x.t;
    if (p == null || _lastT == null) {
      _lastT = t;
      _lastFlush ??= t;
      _lastOdo = gps.odoKm;
      notifyListeners();
      return;
    }
    final rawDt = t.difference(_lastT!).inMilliseconds / 1000.0;
    _lastT = t;
    if (rawDt <= 0) return;
    // Some phones (Xiaomi/Redmi, Oppo...) deliver Bluetooth data in bursts with the screen off,
    // so frames can be 20-60 s apart. Throwing those gaps away used to stop trips and charging
    // from ever starting and lost the charged Ah (which then showed a low battery health).
    // Now: gaps up to 3 min still count as elapsed time (capped at 60 s per step for the
    // state machines), and the energy across any gap comes from the BMS's own Ah counter.
    final gap = rawDt > 20;
    final dt = rawDt <= 180 ? math.min(rawDt, 60.0) : 0.0;

    final iAvg = (x.current + p.current) / 2, vAvg = (x.voltage + p.voltage) / 2;
    var ah = iAvg * rawDt / 3600, wh = iAvg * vAvg * rawDt / 3600; // + into the pack, - out
    if (gap) {
      final bridged = _bridgeAh(p, x, rawDt);
      if (bridged != null) {
        ah = bridged;
        wh = bridged * vAvg;
      } else {
        if (rawDt > 180) ah = wh = 0.0;
        if (charging || _chgOn > 0) _chgGapS += rawDt;
      }
    }
    if (ah < 0) {
      totalOutAh -= ah;
      totalOutWh -= wh;
      _dOut -= wh;
    } else {
      totalInWh += wh;
      _dIn += wh;
      if (tripActive) {
        totalRegenWh += wh;
        _dRegen += wh;
      }
    }
    if (!gap) _detectIr(p, x, dt);
    _stateStep(dt, x.current, t);
    _charging(x, dt, ah, wh);
    _tripEnergy(p, x, dt, ah, wh);
    _speedWindow(dt, wh);
    _anchors(x, ah);
    _alerts(x);
    if (x.current.abs() < 5 && x.soc > 15 && x.soc < 92) _dMaxDelta = math.max(_dMaxDelta, x.deltaMv);
    _lowCell(x, t);
    _sample(x, t);
    if (_lastFlush == null || t.difference(_lastFlush!).inSeconds >= 60) {
      _lastFlush = t;
      unawaited(_flush(t));
    }
    final now = DateTime.now();
    if (now.difference(_lastUi).inMilliseconds > 450) {
      _lastUi = now;
      notifyListeners();
    }
  }

  /// Ah into (+) or out of (-) the pack across a data gap, from the BMS's own coulomb counter
  /// (remaining Ah before and after). Null if the BMS does not report it or the step is not
  /// believable for the time that passed.
  double? _bridgeAh(BmsData p, BmsData x, double seconds) {
    if (p.remainingAh <= 1 || x.remainingAh <= 1) return null;
    final dAh = x.remainingAh - p.remainingAh;
    // no more than 200 A for the whole gap, and never more than the pack holds
    final limit = math.min(cfg.ratedAh * 1.1, 200 * seconds / 3600 + 0.5);
    if (dAh.abs() > limit) return null;
    return dAh;
  }

  DateTime _tickLast = DateTime.now();
  DateTime? _lastWake;
  void _tick() {
    final now = DateTime.now();
    if (_lastWake == null || now.difference(_lastWake!).inMinutes >= 5) {
      _lastWake = now;
      _wakeLock();
    }
    final dt = now.difference(_tickLast).inMilliseconds / 1000.0;
    _tickLast = now;
    if (!bms.streaming && dt > 0 && dt < 30 && bms.state != LinkState.demo) {
      _carOffRule(now);
      // GPS only (no BMS data): a running trip may go on through a short Bluetooth gap,
      // but GPS never starts one (the car is off without its BMS)
      if (tripActive || ignition) _stateStep(dt, null, now);
      if (_lastFlush == null || now.difference(_lastFlush!).inSeconds >= 60) {
        _lastFlush = now;
        unawaited(_flush(now));
      }
      notifyListeners();
    }
    if (_lastNotif == null || now.difference(_lastNotif!).inSeconds >= 20) {
      _lastNotif = now;
      _updateNotification();
    }
    if (_lastGpsCheck == null || now.difference(_lastGpsCheck!).inSeconds >= 60) {
      _lastGpsCheck = now;
      unawaited(_checkGps(now));
    }
    if (_lastPhoneCheck == null || now.difference(_lastPhoneCheck!).inMinutes >= 5) {
      _lastPhoneCheck = now;
      unawaited(_checkPhone());
    }
  }

  /// No data from the BMS for 2 minutes = the car was switched off: the trip ends where the data
  /// stopped and the car is off. (Charging: after 10 minutes, a charge runs for hours.)
  void _carOffRule(DateTime now) {
    final last = bms.lastFrameAt;
    final goneS = last == null ? 1 << 30 : now.difference(last).inSeconds;
    final hadTrip = tripActive;
    if (goneS >= 120 && (tripActive || ignition)) {
      if (tripActive) unawaited(endTrip(at: last));
      if (ignition) _setIgnition(false, last ?? now);
      drive.reset();
      event('car_off', hadTrip ? 'BMS off, trip ended' : 'BMS off');
      debugPrint('ENGINE: car off (no BMS data for ${goneS ~/ 60} min)');
    }
    if (goneS >= 600 && charging && d != null) {
      unawaited(_endCharge(d!));
      debugPrint('ENGINE: charging ended (no BMS data for 10 min)');
    }
  }

  // ---- location health: find out why there is no location, report it, try again ----
  DateTime? _lastGpsCheck, _gpsReportAt;
  String? gpsProblem;
  String? _gpsReported;

  Future<void> _checkGps(DateTime now) async {
    if (bms.state == LinkState.demo) return;
    final f = gps.last;
    final ageS = f == null ? 1 << 30 : now.difference(f.t).inSeconds;
    final d = await gps.diagnose();
    // a known cause is reported at once; "no signal" only while the car is being used
    var why = GpsService.problemOf(d);
    final inUse = tripActive || ignition;
    if (why == null && inUse && ageS > 180) {
      why = 'No GPS position for ${ageS > 86400 ? 'a long time' : '${(ageS / 60).round()} min'} while the car is on '
          '(phone in a bag, under metal or indoors?)';
    }
    if (why == null) {
      if (gpsProblem != null) debugPrint('GPS: problem cleared');
      gpsProblem = null;
      return;
    }
    gpsProblem = why;
    debugPrint('GPS: problem: $why');
    unawaited(gps.start()); // try again at once
    final repeat = _gpsReportAt == null || now.difference(_gpsReportAt!).inMinutes >= 30;
    if (why != _gpsReported || repeat) {
      _gpsReported = why;
      _gpsReportAt = now;
      // tell the driver too: one tap on the alert opens the app, which restarts location
      if (GpsService.problemOf(d) != null) {
        unawaited(Native.alert(4101, 'EcoSafar: location stopped', '$why. Tap to fix.'));
      }
      final facts = [
        'permission ${d['background'] == true ? 'all the time' : (d['fine'] == true ? 'while using' : 'none')}',
        'GPS ${d['gpsOn'] == true ? 'on' : 'off'}',
        'last fix ${d['gpsAgeS'] == -1 ? 'never' : '${d['gpsAgeS']} s ago'}',
        if (d['powerSave'] == true) 'battery saver on',
        if (d['unrestricted'] != true) 'battery not unrestricted',
        '${d['brand'] ?? ''}',
      ].join(', ');
      await event('gps_problem', '$why · $facts');
    }
  }

  void onFix(Fix f) {
    if (!tripActive) return;
    final l = _lastTrackFix;
    final dtS = l == null ? 999 : f.t.difference(l.t).inSeconds;
    final dist = l == null ? 999.0 : haversineM(l.lat, l.lon, f.lat, f.lon);
    final turn = l == null ? 0.0 : ((f.heading - l.heading + 540) % 360 - 180).abs();
    final due = l == null || dtS >= 30 || (dtS >= 4 && dist >= 25) || (dist >= 10 && turn > 35);
    if (!due || f.accuracy > 40) return;
    _lastTrackFix = f;
    liveTrack.add([f.lat, f.lon]);
    if (liveTrack.length > 5000) liveTrack.removeAt(0);
    if (persist) {
      db.insert('gps', {
        't': f.t.millisecondsSinceEpoch,
        'lat': f.lat,
        'lon': f.lon,
        'spd': f.speedKmh,
        'acc': f.accuracy,
        'hdg': f.heading,
        'trip': tripId,
      });
    }
  }

  // ---- car on/off and trips (rules in drive_detector.dart) ----
  void _stateStep(double dt, double? current, DateTime t) {
    // without a recent GPS fix the last speed is old news: treat it as unknown (0)
    var spd = gps.hasFix ? gps.speedKmh : 0.0;
    // GPS alone (no BMS data) may keep a running trip going, but it may not switch the car on or
    // start a trip unless this phone was with the car (BMS) in the last 10 minutes. So the other
    // phones of a family, or a phone riding in another vehicle, never record trips for this car.
    if (current == null && !tripActive && !ignition && !_withCarRecently(t)) spd = 0;
    drive
      ..ignitionAmps = cfg.ignitionAmps
      ..ignition = ignition
      ..trip = tripActive;
    if (ignition) _dOn += dt;
    if (tripActive) {
      _dDrive += dt;
      if (spd > 3) tripMoveS += dt;
      tripMaxSpd = math.max(tripMaxSpd, spd);
      _dMaxSpd = math.max(_dMaxSpd, spd);
    }
    for (final c in drive.step(dt, spd, current, t, charging: charging)) {
      switch (c) {
        case DriveChange.ignitionOn:
          _setIgnition(true, t);
        case DriveChange.ignitionOff:
          _setIgnition(false, t);
        case DriveChange.tripStart:
          startTrip();
        case DriveChange.tripEnd:
          endTrip(at: drive.stoppedAt);
      }
    }
  }

  bool _withCarRecently(DateTime t) {
    final f = bms.lastFrameAt;
    return f != null && t.difference(f).inMinutes < 10;
  }

  void _setIgnition(bool on, DateTime t) {
    ignition = on;
    if (on) {
      ignitionSince = t;
      event('ignition_on', d == null ? '' : 'SOC ${d!.soc}%');
    } else {
      final s = ignitionSince == null ? '' : 'on for ${dur(t.difference(ignitionSince!))}';
      ignitionSince = null;
      event('ignition_off', s);
    }
    _wakeLock();
    notifyListeners();
  }

  Future<void> startTrip() async {
    if (tripActive) return;
    tripActive = true;
    tripStart = d?.t ?? DateTime.now();
    if (bms.state != LinkState.demo && d != null && DateTime.now().difference(d!.t).inSeconds > 30) {
      tripStart = DateTime.now();
    }
    tripAh = tripWh = tripRegenAh = tripRegenWh = tripMaxA = tripMaxKw = tripMaxSpd = 0;
    tripMoveS = 0;
    tripMaxTemp = d?.battTemp ?? 0;
    tripHarsh = 0;
    tripSoc0 = d?.soc ?? 0;
    _tripOdo0 = gps.odoKm;
    final f = gps.last;
    tripLat0 = f?.lat;
    tripLon0 = f?.lon;
    liveTrack.clear();
    _lastTrackFix = null;
    if (persist) {
      tripId = await db.insert('trips', {
        'start_t': tripStart!.millisecondsSinceEpoch,
        'soc_start': tripSoc0,
        'start_lat': tripLat0,
        'start_lon': tripLon0,
        'up': 0,
      });
    }
    if (f != null) onFix(f);
    event('trip_start', 'SOC $tripSoc0%');
    _wakeLock();
    notifyListeners();
  }

  double get tripKm => math.max(0, gps.odoKm - _tripOdo0);
  double get tripNetWh => tripWh - tripRegenWh;
  double? get tripWhKm => tripKm > 0.2 ? tripNetWh / tripKm : null;
  double? get tripKmAh => (tripAh - tripRegenAh) > 0.05 && tripKm > 0.2 ? tripKm / (tripAh - tripRegenAh) : null;
  Duration get tripDuration => tripStart == null ? Duration.zero : (d?.t ?? DateTime.now()).difference(tripStart!);

  /// Ends the trip. [at] = when the car stopped (the trip keeps running for a while at a stop,
  /// so the waiting time is not added to the trip).
  Future<void> endTrip({DateTime? at}) async {
    if (!tripActive) return;
    tripActive = false;
    var end = bms.state == LinkState.demo ? (d?.t ?? DateTime.now()) : DateTime.now();
    if (at != null && tripStart != null && at.isBefore(end) && at.isAfter(tripStart!)) {
      final waitS = end.difference(at).inMilliseconds / 1000;
      _dDrive = math.max(0, _dDrive - waitS);
      end = at;
    }
    drive.tripSaved();
    final km = tripKm;
    final id = tripId;
    tripId = null;
    final f = gps.last;
    if (km < 0.3 && tripAh < 0.5) {
      if (id != null) {
        await db.db.delete('trips', where: 'id = ?', whereArgs: [id]);
        await db.db.delete('gps', where: 'trip = ? AND up = 0', whereArgs: [id]);
      }
    } else {
      final secs = math.max(1, end.difference(tripStart!).inSeconds);
      final avg = tripMoveS > 30 ? km / (tripMoveS / 3600) : km / (secs / 3600);
      final whKm = km > 0.2 ? tripNetWh / km : 0.0;
      final score = _score(whKm, km);
      _dTrips++;
      if (id != null) {
        await db.update(
            'trips',
            {
              'end_t': end.millisecondsSinceEpoch,
              'km': km,
              'ah': tripAh - tripRegenAh,
              'wh': tripNetWh,
              'regen_wh': tripRegenWh,
              'soc_end': d?.soc ?? tripSoc0,
              'max_a': tripMaxA,
              'max_kw': tripMaxKw,
              'max_spd': tripMaxSpd,
              'avg_spd': avg,
              'move_s': tripMoveS.round(),
              'end_lat': f?.lat,
              'end_lon': f?.lon,
              'max_temp': tripMaxTemp,
              'harsh': tripHarsh,
              'score': score,
              'up': 0,
            },
            'id = ?',
            [id]);
      }
      if (!persist) {
        final did = -(++_demoIds);
        _demoTrips.insert(0, {
          'id': did,
          'start_t': tripStart!.millisecondsSinceEpoch,
          'end_t': end.millisecondsSinceEpoch,
          'km': km,
          'ah': tripAh - tripRegenAh,
          'wh': tripNetWh,
          'regen_wh': tripRegenWh,
          'soc_start': tripSoc0,
          'soc_end': d?.soc ?? tripSoc0,
          'max_a': tripMaxA,
          'max_kw': tripMaxKw,
          'max_spd': tripMaxSpd,
          'avg_spd': avg,
          'move_s': tripMoveS.round(),
          'start_lat': tripLat0,
          'start_lon': tripLon0,
          'end_lat': f?.lat,
          'end_lon': f?.lon,
          'max_temp': tripMaxTemp,
          'harsh': tripHarsh,
          'score': score,
          'up': 1,
        });
        demoTracks[did] = [for (final p in liveTrack) List.of(p)];
      }
      event('trip_end', '${f1(km)} km, ${whKm > 0 ? '${f0(whKm)} Wh/km' : ''}');
    }
    await refresh();
    _wakeLock();
  }

  int? _score(double whKm, double km) {
    if (km < 2 || whKm <= 0) return null;
    final hist = trips
        .where((t) => (t['km'] as num).toDouble() >= 2 && (t['wh'] as num).toDouble() > 0)
        .map((t) => (t['wh'] as num).toDouble() / (t['km'] as num).toDouble())
        .toList();
    if (hist.length < 3) return null;
    final best = percentile(hist, 15);
    return (100 * best / whKm).clamp(0, 100).round();
  }

  void _tripEnergy(BmsData p, BmsData x, double dt, double ah, double wh) {
    if (!tripActive) return;
    if (ah < 0) {
      tripAh -= ah;
      tripWh -= wh;
    } else {
      tripRegenAh += ah;
      tripRegenWh += wh;
    }
    tripMaxA = math.max(tripMaxA, -x.current);
    tripMaxKw = math.max(tripMaxKw, -x.powerKw);
    final bt = x.battTemp;
    if (bt != null) tripMaxTemp = math.max(tripMaxTemp, bt);
    // hard acceleration: current rising by more than 80 A per second to above 120 A
    if (dt > 0 && dt < 3 && (p.current - x.current) / dt > 80 && -x.current > 120) {
      final now = x.t;
      if (_lastHarsh == null || now.difference(_lastHarsh!).inSeconds > 8) {
        _lastHarsh = now;
        tripHarsh++;
      }
    }
  }

  void _speedWindow(double dt, double wh) {
    if (!tripActive) {
      _wKm0 = -1;
      return;
    }
    if (_wKm0 < 0) {
      _wKm0 = gps.odoKm;
      _wWh = 0;
      _wS = 0;
    }
    _wWh -= wh; // net energy out of the pack
    _wS += dt;
    if (_wS >= 20) {
      final km = gps.odoKm - _wKm0;
      if (km > 0.03 && _wWh > -50) {
        final spd = km / (_wS / 3600);
        final bin = math.min(4, spd ~/ 20);
        final b = speedBins.putIfAbsent(bin, () => [0, 0]);
        b[0] += km;
        b[1] += _wWh;
        if (persist) db.addSpeedBin(bin, km, _wWh);
      }
      _wKm0 = gps.odoKm;
      _wWh = 0;
      _wS = 0;
    }
  }

  // ---- charging sessions ----
  void _charging(BmsData x, double dt, double ah, double wh) {
    if (!charging) {
      if (x.current > 1.0 && gps.speedKmh < 3) {
        _chgOn += dt;
        _pendAh += math.max(0, ah);
        _pendWh += math.max(0, wh);
        // Regen while braking also pushes current into the battery, but only for seconds.
        // During a trip a charger must show steady current for 45 s (3 min without GPS).
        final need = tripActive ? (gps.hasFix ? 45 : 180) : 20;
        if (_chgOn >= need) _startCharge(x);
      } else {
        _chgOn = _pendAh = _pendWh = 0;
      }
      return;
    }
    if (ah > 0) {
      chgAh += ah;
      chgWh += wh;
    }
    _dCharge += dt;
    chgMaxA = math.max(chgMaxA, x.current);
    final bt = x.battTemp;
    if (bt != null) chgMaxT = math.max(chgMaxT, bt);
    if (x.current < 0.3) {
      _chgOff += dt;
      if (_chgOff >= 60) _endCharge(x);
    } else {
      _chgOff = 0;
    }
  }

  void _startCharge(BmsData x) {
    if (tripActive) endTrip(at: drive.stoppedAt);
    charging = true;
    chgStart = x.t.subtract(Duration(seconds: _chgOn.round()));
    chgAh = _pendAh;
    chgWh = _pendWh;
    chgMaxA = x.current;
    chgMaxT = x.battTemp ?? 0;
    chgV0 = x.voltage;
    chgSoc0 = x.soc;
    chgFull = false;
    _chgCapDone = false;
    _chgGapS = 0;
    chgFromLow = lowAnchorAt != null && x.t.difference(lowAnchorAt!).inMinutes < 120;
    chgCurve.clear();
    _chgOn = _pendAh = _pendWh = 0;
    event('charge_start', 'SOC ${x.soc}%');
    _wakeLock();
  }

  Future<void> _endCharge(BmsData x) async {
    charging = false;
    _chgOff = 0;
    final grid = chgWh / cfg.chargerEff;
    if (persist) {
      await db.insert('charges', {
        'start_t': chgStart!.millisecondsSinceEpoch,
        'end_t': x.t.millisecondsSinceEpoch,
        'ah': chgAh,
        'wh': chgWh,
        'soc_start': chgSoc0,
        'soc_end': x.soc,
        'v_start': chgV0,
        'v_end': x.voltage,
        'max_a': chgMaxA,
        'max_temp': chgMaxT,
        'full': chgFull ? 1 : 0,
        'grid_wh': grid,
        'cost': grid / 1000 * cfg.kwhPrice,
      });
    }
    if (!persist) {
      _demoCharges.insert(0, {
        'id': -(++_demoIds),
        'start_t': chgStart!.millisecondsSinceEpoch,
        'end_t': x.t.millisecondsSinceEpoch,
        'ah': chgAh,
        'wh': chgWh,
        'soc_start': chgSoc0,
        'soc_end': x.soc,
        'v_start': chgV0,
        'v_end': x.voltage,
        'max_a': chgMaxA,
        'max_temp': chgMaxT,
        'full': chgFull ? 1 : 0,
        'grid_wh': grid,
        'cost': grid / 1000 * cfg.kwhPrice,
        'up': 1,
      });
    }
    event('charge_end', '${f1(chgAh)} Ah, SOC $chgSoc0% → ${x.soc}%');
    if (chgFull) _raise(AlertItem('chgdone', 0, 'Charging complete', 'Battery is full (${x.soc}%). You can unplug.'));
    await refresh();
    _wakeLock();
  }

  double get effCapacity => capacityAh ?? cfg.ratedAh;

  /// Voltage, current and charge level of one past charging session, from the saved samples.
  Future<List<CurvePoint>> sessionCurve(int startMs, int endMs) async {
    final pts = await db.query('samples',
        where: 't >= ? AND t <= ?', whereArgs: [startMs, endMs], orderBy: 't ASC', limit: 5000);
    return [
      for (final p in pts)
        CurvePoint(DateTime.fromMillisecondsSinceEpoch(p['t'] as int), ((p['v'] as num?) ?? 0).toDouble(),
            ((p['i'] as num?) ?? 0).toDouble(), (p['soc'] as num?)?.toInt() ?? 0)
    ];
  }

  double get remainingAh {
    final x = d;
    if (x == null) return 0;
    return x.remainingAh > 1 ? x.remainingAh : x.soc / 100 * effCapacity;
  }

  double get toFullAh => d == null ? 0 : math.max(0, effCapacity - remainingAh);
  double get expectedTotalAh => chgAh + toFullAh;

  /// Constant-current to ~95 %, then a taper that averages ~35 % of the charge current.
  double? get etaMin {
    final x = d;
    if (x == null || x.current < 0.5) return null;
    final cap = effCapacity;
    final soc = x.soc.toDouble();
    final iCc = math.max(x.current, chgMaxA * 0.9);
    var minutes = 0.0;
    if (soc < 95) minutes += (95 - soc) / 100 * cap / iCc * 60;
    minutes += (100 - math.max(soc, 95)) / 100 * cap / math.max(1.0, iCc * 0.35) * 60;
    return minutes;
  }

  // ---- capacity anchors (coulomb counting between full and nearly empty) ----
  void _anchors(BmsData x, double ah) {
    final full = x.soc >= 100 || (charging && x.maxCell >= 3.44 && x.current < 0.05 * cfg.ratedAh);
    if (full) {
      if (charging) {
        chgFull = true;
        // only a charge recorded without holes measures the capacity
        if (chgFromLow && !_chgCapDone && chgAh > 0.5 * cfg.ratedAh && _chgGapS < 300) {
          _addCapacity(chgAh * 0.995 / 0.93, 'Charge from ~7% to full');
          _chgCapDone = true;
        }
      }
      fullAnchor = true;
      netAhSinceFull = 0;
      _deepCapDone = false;
      lastFullAt = x.t;
      return;
    }
    if (fullAnchor) netAhSinceFull -= ah;
    final light = x.current.abs() < 0.05 * cfg.ratedAh;
    if (light && x.minCell <= 3.00 && x.minCell > 2.5) {
      lowAnchorAt = x.t;
      if (fullAnchor && !_deepCapDone && netAhSinceFull > 0.5 * cfg.ratedAh) {
        _addCapacity(netAhSinceFull / 0.93, 'Discharge from full to ~7%');
        _deepCapDone = true;
        fullAnchor = false;
      }
    }
  }

  Future<void> _addCapacity(double ah, String method) async {
    if (!persist) return;
    await db.insert('capacity', {'t': DateTime.now().millisecondsSinceEpoch, 'ah': ah, 'efc': efc, 'method': method});
    event('capacity', '${f1(ah)} Ah ($method)');
    await refresh();
  }

  /// Capacity measurements that make sense for this pack. Older app versions lost the Ah
  /// counted during data gaps on some phones and saved far too low capacities (a healthy
  /// 305 Ah pack showing about 50 %); a LiFePO4 pack in use does not drop below 60 %.
  List<Map<String, Object?>> get validCapPts => [
        for (final r in capPts)
          if ((r['ah'] as num).toDouble() >= cfg.ratedAh * 0.6 && (r['ah'] as num).toDouble() <= cfg.ratedAh * 1.15) r
      ];

  double? get capacityAh {
    final v = validCapPts;
    if (v.isEmpty) return null;
    return median(v.reversed.take(3).map((r) => (r['ah'] as num).toDouble()));
  }

  double? get sohPct => capacityAh == null ? null : clampD(capacityAh! / cfg.ratedAh * 100, 0, 110);

  // ---- internal resistance from load steps, normalised to 25 °C ----
  void _detectIr(BmsData p, BmsData x, double dt) {
    if (dt > (x.demo ? 10 : 2.5)) return;
    final dI = x.current - p.current;
    if (dI.abs() < 30 || x.soc < 10 || x.soc > 95) return;
    final r = (x.voltage - p.voltage) / dI;
    if (r <= 0.002 || r > 0.3) return;
    final temp = clampD(x.battTemp ?? 25, 0, 45);
    // LiFePO4 resistance rises roughly 1.5 % per °C below 25 °C.
    final r25 = r / (1 + 0.015 * (25 - temp));
    final cells = <double>[];
    if (x.cells.length == p.cells.length) {
      for (var k = 0; k < x.cells.length; k++) {
        cells.add(clampD((x.cells[k] - p.cells[k]) / dI * 1000, 0, 20));
      }
    }
    final e = IrEvent(x.t, r * 1000, r25 * 1000, temp, cells);
    ir.add(e);
    if (ir.length > 3000) ir.removeAt(0);
    if (persist) {
      db.insert('ir', {
        't': x.t.millisecondsSinceEpoch,
        'r': e.rMilli,
        'r25': e.r25Milli,
        'temp': temp,
        'cells': cells.map((c) => c.toStringAsFixed(3)).join(','),
      });
    }
  }

  /// A cell's resistance is a problem only when it is clearly above the others AND high in
  /// absolute terms. The JK reading includes the busbar and balance wire, so a few tenths of
  /// a milliohm between cells is normal; below 3 mΩ nothing is flagged.
  static const double cellIrAlertMilli = 3.0;
  static bool isWeakCellIr(double r, double median) => median > 0 && r > median * 1.3 && r >= cellIrAlertMilli;

  double? get packIrMilli => ir.isEmpty ? null : median(ir.reversed.take(30).map((e) => e.r25Milli));

  List<double> get cellIrMilli {
    final rec = ir.reversed.where((e) => e.cellsMilli.isNotEmpty).take(40).toList();
    if (rec.isEmpty) return [];
    final n = rec.first.cellsMilli.length;
    final same = rec.where((e) => e.cellsMilli.length == n).toList();
    return List<double>.generate(n, (k) => median(same.map((e) => e.cellsMilli[k])));
  }

  List<MapEntry<DateTime, double>> get irDaily {
    final m = <String, List<double>>{};
    for (final e in ir) {
      (m[dayKey(e.t)] ??= []).add(e.r25Milli);
    }
    final out = m.entries.map((en) => MapEntry(dayFromKey(en.key), median(en.value))).toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return out;
  }

  void _lowCell(BmsData x, DateTime t) {
    if (x.soc > 30 || x.current > -5) return;
    if (_lastLowCell != null && t.difference(_lastLowCell!).inSeconds < 60) return;
    _lastLowCell = t;
    if (lowCellCount.length != x.cells.length) lowCellCount = List.filled(x.cells.length, 0);
    lowCellCount[x.minIdx]++;
  }

  int? get weakestCell {
    if (lowCellCount.isEmpty) return null;
    final total = lowCellCount.reduce((a, b) => a + b);
    if (total < 20) return null;
    var best = 0;
    for (var i = 1; i < lowCellCount.length; i++) {
      if (lowCellCount[i] > lowCellCount[best]) best = i;
    }
    return lowCellCount[best] / total > 0.4 ? best : null;
  }

  double get weakestShare {
    final w = weakestCell;
    if (w == null) return 0;
    return lowCellCount[w] / lowCellCount.reduce((a, b) => a + b);
  }

  // ---- range ----
  double get usableAh => math.max(0, remainingAh - cfg.reservePct / 100 * effCapacity);
  double get usableWh => usableAh * cfg.nominalPackV;
  double get rangeKm => whPerKm > 0 ? usableWh / whPerKm : 0;
  double get fullRangeKm => whPerKm > 0 ? effCapacity * (1 - cfg.reservePct / 100) * cfg.nominalPackV / whPerKm : 0;
  double get kmPerAh => whPerKm > 0 ? cfg.nominalPackV / whPerKm : 0;

  double? binWhKm(int bin) {
    final b = speedBins[bin];
    if (b == null || b[0] < 3) return null;
    return clampD(b[1] / b[0], 30, 500);
  }

  double? rangeAtBin(int bin) {
    final w = binWhKm(bin);
    return w == null ? null : usableWh / w;
  }

  /// Minutes left at the current power draw.
  double? get minutesLeftNow {
    final x = d;
    if (x == null || x.powerKw > -0.3) return null;
    return usableWh / 1000 / (-x.powerKw) * 60;
  }

  String get rangeBasis => whKmMeasured
      ? 'From your last ${f0(math.min(loggedKm, 1000))} km'
      : 'Estimate. Learns your driving after 10 km';

  // ---- life ----
  double get efc => totalOutAh / effCapacity;

  ({double cycles, String basis}) get cyclesLeft {
    final used = math.max(efc, (d?.cycles ?? 0).toDouble());
    final caps = validCapPts;
    if (caps.length >= 3) {
      final xs = caps.map((r) => (r['efc'] as num).toDouble()).toList();
      final ys = caps.map((r) => (r['ah'] as num).toDouble() / cfg.ratedAh).toList();
      if (xs.last - xs.first >= 20) {
        final fit = linearFit(xs, ys);
        if (fit != null && fit.b < 0) {
          final soh = (sohPct ?? 100) / 100;
          return (
            cycles: math.max(0.0, (soh - 0.8) / -fit.b),
            basis: 'Measured fade ${f2(-fit.b * 1e4)}% per 100 cycles'
          );
        }
        return (cycles: math.max(0.0, cfg.ratedCycles - used), basis: 'No measurable fade yet, using cell rating');
      }
    }
    return (cycles: math.max(0.0, cfg.ratedCycles - used), basis: 'Cell rating (${f0(cfg.ratedCycles)}) minus cycles used');
  }

  /// Average full cycles per day over the last 30 days of data.
  double get cyclesPerDay {
    final rows = daily.take(30).toList();
    if (rows.isEmpty) return 0;
    final wh = rows.fold<double>(0, (a, r) => a + (r['out_wh'] as num).toDouble());
    return wh / 1000 / cfg.ratedKwh / rows.length;
  }

  // ---- summaries ----
  Summary summarize(int days) {
    final s = Summary(cfg);
    final cut = dayKey(DateTime.now().subtract(Duration(days: days - 1)));
    for (final r in daily) {
      if (days > 0 && (r['day'] as String).compareTo(cut) < 0) continue;
      s.km += (r['km'] as num).toDouble();
      s.outWh += (r['out_wh'] as num).toDouble();
      s.inWh += (r['in_wh'] as num).toDouble();
      s.regenWh += (r['regen_wh'] as num).toDouble();
      s.driveS += (r['drive_s'] as num).toDouble();
      s.chargeS += (r['charge_s'] as num).toDouble();
      s.trips += (r['trips'] as num).toInt();
      s.days++;
    }
    // add what has not been flushed yet (it belongs to today)
    s.km += math.max(0, gps.odoKm - _lastOdo);
    s.outWh += _dOut;
    s.inWh += _dIn;
    return s;
  }

  double? get paybackMonths {
    if (cfg.conversionCost <= 0) return null;
    final s = summarize(30);
    if (s.days < 3 || s.saved <= 0) return null;
    final perMonth = s.saved / s.days * 30;
    return cfg.conversionCost / perMonth;
  }

  // ---- tips ----
  List<Tip> get tips {
    final out = <Tip>[];
    final x = d;
    if (x != null && x.noTempSensor && !x.demo) {
      out.add(Tip(2, 'No battery temperature sensor is reading. The BMS cannot protect the pack from heat or cold until it is fixed.'));
    }
    if (x != null && x.hasFault) out.add(Tip(2, 'BMS protection active: ${x.alarmNames.join(', ')}.'));
    final cIr = cellIrMilli;
    if (cIr.length > 3) {
      final m = median(cIr);
      for (var i = 0; i < cIr.length; i++) {
        if (isWeakCellIr(cIr[i], m)) {
          out.add(Tip(1, 'Cell ${i + 1} resistance is ${f0((cIr[i] / m - 1) * 100)}% above the others. Check its busbar bolts first.'));
        }
      }
    }
    final w = weakestCell;
    if (w != null) {
      out.add(Tip(1, 'Cell ${w + 1} is the lowest cell ${f0(weakestShare * 100)}% of the time when the battery is low. Watch it.'));
    }
    if (x != null && x.deltaMv > cfg.deltaAlertMv && x.current.abs() < 5 && x.soc > 15 && x.soc < 92) {
      out.add(Tip(1, 'Cells differ by ${f0(x.deltaMv)} mV. Charge to full and leave the charger on 1–2 hours so the balancer can work.'));
    }
    if (capacityAh == null) {
      out.add(Tip(0, 'To measure real capacity: drive down to about 10% once, then charge to full without stopping.'));
    }
    if (lastFullAt == null || DateTime.now().difference(lastFullAt!).inDays > 14) {
      out.add(Tip(0, 'Charge to 100% at least every two weeks so the SOC reading stays accurate.'));
    }
    final hot = charges.take(10).where((c) => ((c['max_temp'] as num?)?.toDouble() ?? 0) > 45).length;
    if (hot >= 2) out.add(Tip(1, 'Recent charging sessions got above 45 °C. Lower the charge current or improve airflow.'));
    final hiI = charges.take(10).where((c) => ((c['max_a'] as num?)?.toDouble() ?? 0) > 0.5 * cfg.ratedAh).length;
    if (hiI >= 2) out.add(Tip(1, 'Charging above 0.5C (${f0(0.5 * cfg.ratedAh)} A) shortens battery life. 0.3C is ideal.'));
    if (out.isEmpty) out.add(Tip(0, 'Everything looks healthy. Keep charging regularly and avoid parking at 0%.'));
    return out;
  }

  // ---- alerts ----
  void _raise(AlertItem a, {Duration cool = const Duration(minutes: 30)}) {
    active.removeWhere((e) => e.key == a.key);
    active.add(a);
    active.sort((p, q) => q.level.compareTo(p.level)); // most serious first
    final last = _cooldown[a.key];
    final now = DateTime.now();
    if (last != null && now.difference(last) < cool) return;
    _cooldown[a.key] = now;
    if (!persist) return;
    Native.alert(a.key.hashCode & 0x7fffffff, a.title, a.body);
    event('alert', '${a.title}: ${a.body}');
  }

  void _clear(String key) => active.removeWhere((e) => e.key == key);

  void _alerts(BmsData x) {
    if (x.current > 0.5 || x.soc > cfg.lowSocAlert + 3) {
      // charging, or charged again: low-battery warnings no longer apply
      _clear('soclow');
      _clear('soc10');
    } else if (x.current < 0 && x.soc <= 10) {
      _clear('soclow');
      _raise(AlertItem('soc10', 2, 'Battery critically low', '${x.soc}% left, about ${f0(rangeKm)} km. Charge now.'),
          cool: const Duration(minutes: 10));
    } else if (x.current < 0 && x.soc <= cfg.lowSocAlert) {
      _clear('soc10');
      _raise(AlertItem('soclow', 1, 'Battery low', '${x.soc}% left, about ${f0(rangeKm)} km.'));
    }
    if (x.current < -2 || x.soc < 95) _clear('chgdone'); // driving again: "charging complete" is old news
    final bt = x.battTemp;
    if (bt != null && bt >= cfg.highTempAlert) {
      _raise(AlertItem('hot', 2, 'Battery hot', '${f0(bt)} °C. Reduce load or stop charging.'), cool: const Duration(minutes: 10));
    } else if (bt != null && bt < cfg.highTempAlert - 3) {
      _clear('hot');
    }
    if (x.mosTemp >= 75) {
      _raise(AlertItem('moshot', 1, 'BMS hot', 'MOSFET temperature ${f0(x.mosTemp)} °C.'));
    } else if (x.mosTemp < 70) {
      _clear('moshot');
    }
    if (x.deltaMv >= cfg.deltaAlertMv && x.current.abs() < 5 && x.soc > 15 && x.soc < 92) {
      _raise(AlertItem('delta', 1, 'Cell imbalance', 'Cells differ by ${f0(x.deltaMv)} mV (cell ${x.minIdx + 1} lowest).'),
          cool: const Duration(hours: 6));
    } else if (x.deltaMv < cfg.deltaAlertMv * 0.7) {
      _clear('delta');
    }
    final faults = x.alarms & ~(1 << 3);
    if (faults != _lastAlarms) {
      final newBits = faults & ~_lastAlarms;
      _lastAlarms = faults;
      final names = [
        for (var b = 0; b < 32; b++)
          if ((newBits >> b) & 1 == 1 && kJkAlarms[b].isNotEmpty && !kInfoAlarmBits.contains(b)) kJkAlarms[b]
      ];
      if (names.isNotEmpty) {
        _raise(AlertItem('bms', 2, 'BMS protection', names.join(', ')), cool: const Duration(minutes: 5));
      }
      if (!x.hasFault) _clear('bms');
    }
    if (x.noTempSensor && !x.demo) {
      _raise(AlertItem('notemp', 1, 'Temperature sensor', 'No battery temperature sensor is reading.'),
          cool: const Duration(hours: 24));
    } else {
      _clear('notemp');
    }
  }

  // ---- sampling, flushing, notification ----
  void _sample(BmsData x, DateTime t) {
    final busy = tripActive || charging || ignition;
    final every = busy ? 10 : 300;
    if (_lastSample != null && t.difference(_lastSample!).inSeconds < every) return;
    _lastSample = t;
    final f = gps.hasFix ? gps.last : null;
    if (charging) chgCurve.add(CurvePoint(t, x.voltage, x.current, x.soc));
    if (!persist) return;
    db.insert('samples', {
      't': t.millisecondsSinceEpoch,
      'v': x.voltage,
      'i': x.current,
      'soc': x.soc,
      'cmin': x.minCell,
      'cmax': x.maxCell,
      'temp': x.battTemp,
      'mos': x.mosTemp,
      'spd': gps.speedKmh,
      'lat': f?.lat,
      'lon': f?.lon,
    });
  }

  Future<void> _flush(DateTime t) async {
    final km = math.max(0.0, gps.odoKm - _lastOdo);
    _lastOdo = gps.odoKm;
    if (persist) odoKm += km;
    final vals = (_dOut, _dIn, _dRegen, _dDrive, _dCharge, _dOn, _dMaxSpd, _dMaxDelta, _dTrips);
    _dOut = _dIn = _dRegen = _dDrive = _dCharge = _dOn = _dMaxSpd = _dMaxDelta = 0;
    _dTrips = 0;
    if (!persist) {
      _demoOdo += km;
      void add(String k, double v) => _demoDay[k] = (_demoDay[k] ?? 0) + v;
      add('km', km);
      add('out_wh', vals.$1);
      add('in_wh', vals.$2);
      add('regen_wh', vals.$3);
      add('drive_s', vals.$4);
      add('charge_s', vals.$5);
      add('on_s', vals.$6);
      add('trips', vals.$9.toDouble());
      _demoDay['max_spd'] = math.max(_demoDay['max_spd'] ?? 0, vals.$7);
      _demoDay['max_delta'] = math.max(_demoDay['max_delta'] ?? 0, vals.$8);
      await refresh();
      return;
    }
    await db.addDaily(t,
        km: km,
        outWh: vals.$1,
        inWh: vals.$2,
        regenWh: vals.$3,
        driveS: vals.$4.round(),
        chargeS: vals.$5.round(),
        onS: vals.$6.round(),
        maxSpd: vals.$7,
        maxDelta: vals.$8,
        trips: vals.$9);
    await db.set(
        'engine',
        jsonEncode({
          'outAh': totalOutAh,
          'outWh': totalOutWh,
          'inWh': totalInWh,
          'regenWh': totalRegenWh,
          'odo': odoKm,
          'netAhSinceFull': netAhSinceFull,
          'fullAnchor': fullAnchor,
          'deepCapDone': _deepCapDone,
          'lastFullAt': lastFullAt?.millisecondsSinceEpoch ?? 0,
          'lowCells': lowCellCount,
        }));
    daily = List.of(await db.query('daily', orderBy: 'day DESC', limit: 400));
  }

  void _updateNotification() {
    final x = d;
    String text;
    switch (mode) {
      case VehicleMode.charging:
        final eta = etaMin;
        text = 'Charging · ${x?.soc ?? 0}%${eta == null ? '' : ' · ${dur(Duration(minutes: eta.round()))} to full'}';
        break;
      case VehicleMode.driving:
        final w = tripWhKm, st = drive.stoppedForS;
        text = st != null
            ? 'Driving · stopped ${f0(st / 60)} min · ${f1(tripKm)} km · ${x?.soc ?? '--'}%'
            : 'Driving · ${f1(tripKm)} km${w == null ? '' : ' · ${f0(w)} Wh/km'} · ${x?.soc ?? '--'}%';
        break;
      default:
        text = x == null
            ? (bms.state == LinkState.connected ? 'Connected to the car' : 'Car off · connects when the car is switched on')
            : '${x.soc}% · about ${f0(rangeKm)} km range · $modeLabel';
    }
    if (text == _lastNotifText) return;
    _lastNotifText = text;
    if (persist) Native.updateService('EcoSafar · ${cfg.displayName}', text);
  }

  void _wakeLock() {
    final on = bms.state == LinkState.connected && (tripActive || charging || ignition);
    if (persist) Native.setWakeLock(on || tripActive);
  }

  /// Snapshot sent with every upload (one row per vehicle in the fleet sheet).
  static num? _r(double? v, [int dp = 1]) => (v == null || !v.isFinite) ? null : double.parse(v.toStringAsFixed(dp));

  Map<String, Object?> statusJson() {
    final x = d;
    final f = gps.last;
    final today = summarize(1);
    return {
      't': DateTime.now().millisecondsSinceEpoch,
      'mode': modeLabel,
      'bms': bms.streaming ? 'live' : (bms.state == LinkState.connected ? 'connected' : 'offline'),
      'soc': x?.soc,
      'range_km': x == null ? null : _r(rangeKm),
      'voltage': _r(x?.voltage, 2),
      'current': _r(x?.current, 1),
      'cell_min': _r(x?.minCell, 3),
      'cell_max': _r(x?.maxCell, 3),
      'delta_mv': x == null ? null : _r(x.deltaMv, 0),
      'batt_temp': _r(x?.battTemp),
      'mos_temp': _r(x?.mosTemp),
      'alarms': x == null ? '' : x.alarmNames.join('; '),
      'cycles': x?.cycles,
      'soh': _r(sohPct),
      'capacity_ah': _r(capacityAh),
      'ir_mohm': _r(packIrMilli),
      'odo_km': _r(odoNowKm),
      'today_km': _r(today.km),
      'wh_km': _r(whPerKm, 0),
      'km_ah': _r(kmPerAh, 2),
      'energy_kwh': _r(totalOutWh / 1000),
      'lat': f?.lat,
      'lon': f?.lon,
      'gps_t': f?.t.millisecondsSinceEpoch,
      'gps_src': f == null ? null : gps.source,
      'gps_acc': _r(f?.accuracy, 0),
      'gps_problem': gpsProblem,
      'phone': phoneIssues,
      'ignition': ignition,
      'bms_t': bms.lastFrameAt?.millisecondsSinceEpoch,
      'battery': batterySnapshot(),
    };
  }

  /// Everything about the pack for EcoSafar Admin (and for this car's other phones): cells,
  /// temperatures, switches, alarms, the BMS's own figures and settings, and the app's health
  /// measurements. Null without live data from a real BMS.
  Map<String, Object?>? batterySnapshot() {
    final x = d;
    if (x == null || x.demo || bms.state == LinkState.demo) return null;
    final info = bms.info, st = bms.settings;
    final life = cyclesLeft;
    return {
      't': x.t.millisecondsSinceEpoch,
      'cells': [for (final v in x.cells) _r(v, 3)],
      'res': [for (final v in x.wireRes) _r(v, 3)],
      'temps': [for (final v in x.temps) _r(v, 1)],
      'mos': _r(x.mosTemp, 1),
      'v': _r(x.voltage, 2),
      'i': _r(x.current, 1),
      'soc': x.soc,
      'soh': x.soh,
      'cycles': x.cycles,
      'cycle_ah': _r(x.cycleAh, 0),
      'remain_ah': _r(x.remainingAh, 1),
      'nominal_ah': _r(x.nominalAh, 0),
      'chg': x.chargeOn,
      'dsg': x.dischargeOn,
      'bal': x.balancing,
      'bal_a': _r(x.balanceCurrent, 2),
      'heat': x.heating,
      'prechg': x.precharging,
      'alarm_bits': x.alarms,
      'alarms': x.alarmNames,
      'wire_warn': x.wireWarnings,
      'runtime_s': x.runtimeS,
      'layout': x.layout.name,
      if (info != null)
        'info': {
          'model': info.model,
          'hw': info.hardware,
          'sw': info.software,
          'serial': info.serial,
          'name': info.name,
          'power_on': info.powerOnCount,
        },
      if (st != null) 'settings': {for (final e in st.values.entries) e.key: _r(e.value, 3)},
      if (st != null) 'switches': st.switches,
      if (st != null) 'cells_set': st.cellCount,
      if (st != null) 'set_t': st.t.millisecondsSinceEpoch,
      'health': {
        'soh': _r(sohPct),
        'capacity_ah': _r(capacityAh),
        'rated_ah': _r(cfg.ratedAh, 0),
        'ir_mohm': _r(packIrMilli),
        'cell_ir': [for (final v in cellIrMilli) _r(v, 2)],
        'efc': _r(efc),
        'cycles_left': _r(life.cycles, 0),
        'out_kwh': _r(totalOutWh / 1000),
      },
    };
  }

  /// Clears live trip/charge state (used when demo mode starts or stops).
  Future<void> resetLive() async {
    _clearDemoLedger();
    tripActive = false;
    tripId = null;
    charging = false;
    ignition = false;
    drive.reset();
    d = null;
    _lastT = null;
    liveTrack.clear();
    chgCurve.clear();
    active.clear();
    _dOut = _dIn = _dRegen = _dDrive = _dCharge = _dOn = _dMaxSpd = _dMaxDelta = 0;
    _lastOdo = gps.odoKm;
    _lastAlarms = 0;
    await _loadState();
    await refresh();
  }

  Future<void> wipe() async {
    await db.wipe();
    ir.clear();
    chgCurve.clear();
    speedBins.clear();
    lowCellCount = [];
    totalOutAh = totalOutWh = totalInWh = totalRegenWh = netAhSinceFull = odoKm = 0;
    fullAnchor = false;
    lastFullAt = null;
    await refresh();
  }
}
