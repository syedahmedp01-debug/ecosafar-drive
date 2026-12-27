import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../bms/bms_service.dart';
import '../bms/jk_protocol.dart';
import '../core/clock.dart';
import '../core/format.dart';
import '../core/mathx.dart';
import '../data/config.dart';
import '../data/db.dart';
import '../platform/native.dart';
import '../sensors/gps_service.dart';
import 'battery_analysis.dart';
import 'battery_book.dart';
import 'drive_detector.dart';
import 'track.dart';

part 'engine_status.dart';
part 'engine_health.dart';
part 'engine_memory.dart';

const kEngineVersion = 'v3.0';

class IrEvent {
  final DateTime t;
  final double rMilli, r25Milli, temp;
  final List<double> cellsMilli;
  final int? soc;
  IrEvent(this.t, this.rMilli, this.r25Milli, this.temp, this.cellsMilli, [this.soc]);
}

/// Tells the screens that a live value changed (at most twice a second). History, trips and modes
/// are told by the [Engine] itself, so a screen with charts is not built again for every reading.
class LiveTicker extends ChangeNotifier {
  int count = 0;
  void tick() {
    count++;
    notifyListeners();
  }
}

/// A charge that goes on (as far as known) while the phone is away from the car.
class AwayCharge {
  final DateTime since;
  final double soc, amps; // corrected % and A when last seen
  const AwayCharge(this.since, this.soc, this.amps);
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

class Summary {
  double km = 0, outWh = 0, inWh = 0, regenWh = 0, driveS = 0, chargeS = 0;

  /// Energy lost in the brakes (estimate), and the energy of the trips it was worked out for.
  double brakeWh = 0, brakeOfWh = 0;
  double? get brakePct => brakeOfWh > 500 ? brakeWh / brakeOfWh * 100 : null;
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
  double get litres => cfg.petrolKmL > 0 ? km / cfg.petrolKmL : 0;
  double get co2SavedKg => litres * kPetrolCo2 - gridKwh * kGridCo2;
}

enum VehicleMode { parked, on, driving, charging }

/// All the vehicle logic: trips, charging, energy, range, health and alerts.
class Engine extends ChangeNotifier {
  final Db db;
  final AppConfig cfg;
  final GpsService gps;
  final BmsService bms;
  Engine(this.db, this.cfg, this.gps, this.bms) : book = BatteryBook(db, cfg) {
    book
      ..cycles = (() => math.max(d?.cycles.toDouble() ?? 0, efc))
      ..bmsSoh = (() => d?.soh)
      ..nominalAh = (() => d?.nominalAh ?? 0)
      ..shownSoc = (() => d?.soc)
      ..charging = (() => charging);
    book.addListener(_onFigures);
  }

  /// The battery's true figures (capacity, corrected %, charging sessions, places …).
  final BatteryBook book;

  /// Live values changed (speed, power, cells …): at most twice a second.
  final LiveTicker live = LiveTicker();

  /// Stored rows are written (not in demo mode).
  bool get persist => bms.state != LinkState.demo;

  BmsData? d;
  DateTime? _lastT;
  DateTime _lastUi = DateTime.fromMillisecondsSinceEpoch(0);

  void _uiTick([bool force = false]) {
    final now = clockNow();
    if (!force && now.difference(_lastUi).inMilliseconds < 450) return;
    _lastUi = now;
    live.tick();
  }

  void figuresChanged() => _onFigures();

  void _onFigures() {
    _uiTick(true);
    notifyListeners();
  }

  // ---- ignition ----
  bool ignition = false;
  DateTime? ignitionSince;
  late final DriveDetector drive = DriveDetector(cfg.ignitionAmps);

  // ---- trip ----
  bool tripActive = false;
  int? tripId;
  Future<int>? _opening; // the trip's row is being written
  DateTime? tripStart;
  double tripAh = 0, tripWh = 0, tripRegenAh = 0, tripRegenWh = 0, tripMaxA = 0, tripMaxKw = 0, tripMaxSpd = 0;
  /// Energy that went out while the car stood (lights, fan, air conditioner …).
  double tripIdleWh = 0;
  int _jumps0 = 0;
  double tripMoveS = 0, tripMaxTemp = 0, _tripOdo0 = 0;
  int tripSoc0 = 0, tripHarsh = 0;
  double? tripLat0, tripLon0;
  DateTime? _lastHarsh;

  /// The trip so far (cleaned: a GPS jump is never in it).
  final List<TrackPoint> liveTrack = [];
  final Set<int> liveBreaks = {};
  Fix? _lastTrackFix;
  bool tripResumed = false;
  double _kmAtFrame = 0; // trip distance when the BMS was last heard

  /// Energy used per half kilometre, newest last: (Wh/km, kW average, trip id). The last 50 km.
  final List<double> recentUse = [];
  double _useWh = 0, _useKm0 = -1;

  // ---- charging ----
  bool charging = false, chgFull = false;

  /// The phone went away from the car during a charge.
  AwayCharge? away;
  DateTime? chgStart;
  double chgAh = 0, chgWh = 0, chgMaxA = 0, chgMaxT = 0, chgV0 = 0;
  int chgSoc0 = 0;
  double _chgOn = 0, _chgOff = 0, _pendAh = 0, _pendWh = 0;

  /// Seconds of this charge without data (the BMS counter filled in the energy).
  double chgGapS = 0;
  final List<CurvePoint> chgCurve = [];

  // ---- persisted counters ----
  double totalOutAh = 0, totalOutWh = 0, totalInWh = 0, totalRegenWh = 0, odoKm = 0;
  DateTime? lastFullAt;
  List<int> lowCellCount = [];

  // ---- daily accumulators (flushed every minute) ----
  double _dOut = 0, _dIn = 0, _dRegen = 0, _dDrive = 0, _dCharge = 0, _dOn = 0, _dMaxSpd = 0, _dMaxDelta = 0;
  int _dTrips = 0;
  final _rest = RestSpread();
  double? _restMv;
  double _lastOdo = 0;
  DateTime? _lastFlush, _lastSample, _lastNotif, _lastLowCell;
  String _lastNotifText = '';

  // ---- speed bins (window based) ----
  double _wKm0 = -1, _wWh = 0, _wS = 0;
  final Map<int, List<double>> speedBins = {}; // bin -> [km, wh]

  /// The running trip's share of [speedBins]: counted when the trip proves to be a real one.
  final Map<int, List<double>> _tripBins = {};

  // ---- caches for the screens ----
  List<Map<String, Object?>> trips = [], charges = [], daily = [], recentEvents = [];

  // ---- demo ledger: what a demo run "recorded", kept in memory only ----
  final List<Map<String, Object?>> _demoTrips = [], _demoCharges = [];
  final Map<int, List<TrackPoint>> demoTracks = {};
  final List<Smp> demoSamples = [];
  final Map<String, double> _demoDay = {};
  double _demoOdo = 0;
  int _demoIds = 0;

  /// Odometer including what has not been saved yet (and demo kilometres in demo mode).
  double get odoNowKm => odoKm + _demoOdo + _openKm;
  final List<IrEvent> ir = [];
  List<double>? _cellIr;

  /// From EcoSafar's server (see CloudCar): a health value corrected by EcoSafar, and the capacity
  /// measured by the car's other phones.
  ({double value, double? measured, String reason})? ownerSoh;
  int? cloudRealAh;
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

  /// The corrected percentage: what the BMS shows, minus charge that never went in. Null without data.
  double? get soc => d == null ? null : book.real(d!.soc);

  /// The BMS shows clearly more than the battery holds (one cell reached the top first).
  bool get socCorrected => d != null && d!.soc - soc! >= 2;

  // ======================= load =======================
  // (loading, resuming after a restart, downtime report and phone check: engine_memory.dart)

  Map<String, dynamic>? _left; // what was running when the app was last closed

  // ---- phone health: settings that let this phone stop the app, reported to EcoSafar ----
  String phoneIssues = '';
  DateTime? _lastPhoneCheck;

  Future<void> refresh() async {
    trips = List.of(await db.query('trips', where: 'end_t IS NOT NULL', orderBy: 'start_t DESC', limit: 500));
    charges = List.of(await db.query('charges', orderBy: 'start_t DESC', limit: 200));
    daily = List.of(await db.query('daily', orderBy: 'day DESC', limit: 400));
    recentEvents = List.of(await db.query('events', orderBy: 't DESC', limit: 60));
    if (_demoTrips.isNotEmpty) trips = [..._demoTrips, ...trips];
    if (_demoCharges.isNotEmpty) charges = [..._demoCharges, ...charges];
    if (_demoDay.isNotEmpty) {
      final key = dayKey(clockNow());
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
    demoSamples.clear();
    _demoDay.clear();
    _demoOdo = 0;
  }

  void _calcConsumption() {
    loggedKm = 0;
    var known = 0.0;
    final e = Ewma(200);
    for (final t in trips.reversed) {
      final km = kmOf(t), wh = (t['wh'] as num).toDouble();
      loggedKm += km;
      if (km >= 1 && wh > 0) {
        e.add(wh / km, km);
        known += km;
      }
    }
    whKmMeasured = known >= 10;
    // on the first kilometres the usual figure for such a car stands in for what is missing to 10 km
    final own = math.min(1.0, known / 10);
    whPerKm = clampD((e.value ?? 0) * own + cfg.defaultWhKm * (1 - own), 40, 400);
  }

  /// The distance of a trip that can be believed: none when the battery shows that the car did not
  /// drive, and the cleaned one when GPS jumps made it clearly too long.
  static double kmOf(Map<String, Object?> t) {
    if (t['ghost'] == 1) return 0;
    return ((t['km'] as num?) ?? 0).toDouble();
  }

  void startTimers() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
  }

  // ======================= events =======================

  Future<void> event(String type, [String detail = '']) async {
    final f = gps.hasFix ? gps.last : null;
    final row = <String, Object?>{
      't': clockNow().millisecondsSinceEpoch,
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
      unawaited(resetLive().then((_) => _updateNotification()));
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
      if (!(tripActive && tripResumed)) _lastOdo = gps.odoKm;
      _afterRestart(x); // what happened while the app was closed
      _afterFrame(x);
      _uiTick(true);
      return;
    }
    final rawDt = t.difference(_lastT!).inMilliseconds / 1000.0;
    _lastT = t;
    if (rawDt <= 0) return;
    // Some phones (Xiaomi/Redmi, Oppo...) deliver Bluetooth data in bursts with the screen off,
    // so frames can be 20-60 s apart. Gaps up to 3 min still count as elapsed time (capped at
    // 60 s per step for the state machines), and the energy across any gap comes from the BMS's
    // own Ah counter.
    final gap = rawDt > 20;
    if (rawDt > 600 && persist) _wasAsleep(p, x);
    final dt = rawDt <= 180 ? math.min(rawDt, 60.0) : 0.0;

    final iAvg = (x.current + p.current) / 2, vAvg = (x.voltage + p.voltage) / 2;
    var ah = iAvg * rawDt / 3600, wh = iAvg * vAvg * rawDt / 3600; // + into the pack, - out
    if (gap) {
      final bridged = _bridgeAh(p.remainingAh, x, rawDt, math.max(p.current, x.current));
      if (bridged != null) {
        ah = bridged;
        wh = bridged * vAvg;
      } else if (rawDt > 180) {
        ah = wh = 0.0;
      }
      _gapKm(rawDt, bridged == null ? null : -bridged * vAvg);
      if (charging) chgGapS += rawDt;
      if (rawDt > 600 && !charging && ah > 0) {
        // the phone was away and the battery is fuller now: a charge that nobody saw
        _count(ah, wh);
        _unseenCharge(p.soc, p.voltage, x, ah, wh, rawDt);
        ah = wh = 0;
      }
    }
    away = null;
    _count(ah, wh);
    if (!gap) _detectIr(p, x, dt);
    _stands(x, rawDt);
    _stateStep(dt, x.current, t);
    _charging(x, dt, ah, wh);
    _tripEnergy(p, x, dt, ah, wh);
    _speedWindow(dt, wh);
    _restMv = _rest.add(t.millisecondsSinceEpoch, x.current, x.soc, x.deltaMv);
    _dMaxDelta = math.max(_dMaxDelta, _restMv ?? 0);
    _lowCell(x, t);
    _sample(x, t, jumped: (x.soc - p.soc).abs() >= 2);
    if (_lastFlush == null || t.difference(_lastFlush!).inSeconds >= 60) {
      _lastFlush = t;
      unawaited(_flush(t));
    }
    _afterFrame(x);
    _uiTick();
  }

  /// Android froze the app or the phone was away for more than 10 minutes: the trip ended where its
  /// readings stopped, and so did a charge when the charger is no longer connected.
  void _wasAsleep(BmsData last, BmsData x) {
    if (tripActive) unawaited(endTrip(at: last.t, atKm: _kmAtFrame));
    if (ignition) _setIgnition(false, last.t);
    drive.reset();
    if (charging && x.current < 0.3) unawaited(_endCharge(last));
  }

  void _afterFrame(BmsData x) {
    _alerts(x);
    book.cellReading(x, cellIrMilli);
    _odoAtFrame = gps.odoKm;
    if (tripActive) _kmAtFrame = tripKm;
    if (persist && (tripActive || charging)) {
      final now = clockNow();
      if (_lastSaved == null || now.difference(_lastSaved!).inSeconds >= 15) unawaited(_saveRunning());
    }
  }

  DateTime? _lastSaved;

  /// The phone's kilometre counter at the last reading of the BMS. Only the way up to there surely
  /// belongs to the car; what comes after it waits for the next reading (see [_gapKm]).
  double _odoAtFrame = 0;
  double get _openKm => math.max(0, _odoAtFrame - _lastOdo);

  /// Kilometres without a word from the BMS belong to the car only if its battery gave the energy
  /// for them ([outWh], null = not known). Otherwise the phone was in a bus or in another car.
  void _gapKm(double seconds, double? outWh) {
    final km = gps.odoKm - _odoAtFrame;
    if (km < 0.3 || (seconds <= 180 && (tripActive || ignition))) return;
    if (outWh == null ? seconds <= 480 : outWh >= km * 35) return;
    _lastOdo += km;
    _tripOdo0 += km;
    if (_wKm0 >= 0) _wKm0 += km;
    if (_useKm0 >= 0) _useKm0 += km;
    gps.quietFromHere();
    debugPrint('ENGINE: ${km.toStringAsFixed(1)} km without the car not counted');
  }

  void _count(double ah, double wh) {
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
  }

  /// Ah into (+) or out of (-) the pack across a data gap, from the BMS's own coulomb counter
  /// (remaining Ah before and after). Null if the BMS does not report it or the step is not
  /// believable for the time that passed: at most 200 A out, and into the pack only what the
  /// charger can give (so a false jump to 100 % is not counted as charge).
  double? _bridgeAh(double before, BmsData x, double seconds, double amps) {
    if (before <= 1 || x.remainingAh <= 1) return null;
    final dAh = x.remainingAh - before;
    if (dAh < 0) return -dAh > math.min(cfg.ratedAh * 1.1, 200 * seconds / 3600 + 0.5) ? null : dAh;
    final top = math.max(amps > 1 ? amps * 1.2 : 0.0, _usualChargeA * 1.2);
    return math.min(dAh, top * seconds / 3600 + 0.5);
  }

  /// The charger's usual current, from past charges.
  double get _usualChargeA {
    final a = [for (final c in charges.take(12)) if (((c['max_a'] as num?) ?? 0) > 3) (c['max_a'] as num).toDouble()];
    return a.isEmpty ? 40 : median(a);
  }

  /// The battery is fuller than when it was last seen: a charge while the phone was away or off.
  void _unseenCharge(int soc0, double v0, BmsData x, double ah, double wh, double seconds) {
    if (x.soc - soc0 < 2 || ah < 3) return;
    final amps = x.current > 1 ? math.max(x.current, 3.0) : _usualChargeA;
    final len = math.min(seconds, ah / amps * 3600);
    if (x.current > 1) {
      // still charging: this charge began while the phone was away
      _chgOn = len;
      _pendAh = ah;
      _pendWh = wh;
      _startCharge(x, soc0: soc0, v0: v0, gapS: len);
      return;
    }
    final end = x.t, start = end.subtract(Duration(seconds: len.round()));
    unawaited(_storeCharge(start, end, ah, wh, soc0, x.soc, v0, x.voltage, amps, x.battTemp ?? 0, est: true, gapS: len));
    event('charge_unseen', 'About ${f0(ah)} Ah went in while the phone was away or off, SOC $soc0% → ${x.soc}%');
  }

  double _quietS = 0;

  /// No battery current for half a minute: the car stands, whatever the GPS says (if it rolled
  /// downhill, the way counts when the current is back, see [GpsService.carStands]).
  void _stands(BmsData x, double dt) {
    final quiet = x.current.abs() < 3;
    if (quiet && _quietS == 0) gps.quietFromHere();
    _quietS = quiet ? _quietS + dt : 0;
    gps.carStands = !x.demo && _quietS >= 30;
  }

  @visibleForTesting
  void tickNow() => _tick();

  DateTime _tickLast = clockNow();
  DateTime? _lastWake, _lastFigures;
  void _tick() {
    final now = clockNow();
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
      _uiTick();
    }
    // GPS fast while the car is on (or it is not known), slow while it is off or charging
    unawaited(gps.setActive(tripActive || ignition || (bms.streaming && !charging)));
    if (_lastFigures == null || now.difference(_lastFigures!).inSeconds >= (!persist ? 15 : charging ? 180 : 900)) {
      _lastFigures = now;
      if (bms.streaming || !persist) unawaited(book.run());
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
  /// stopped and the car is off. If the GPS shows that the car still drives, only Bluetooth is
  /// lost: the trip goes on for up to 8 minutes (the BMS counter fills in the energy after that).
  /// Charging: after 10 minutes the phone is away; the charge itself goes on (see [away]).
  void _carOffRule(DateTime now) {
    final last = bms.lastFrameAt;
    final goneS = last == null ? 1 << 30 : now.difference(last).inSeconds;
    final hadTrip = tripActive;
    final rolling = tripActive && gps.hasFix && gps.speedKmh > 12;
    if (rolling) _rolledAt = now;
    final rolledS = _rolledAt == null ? 1 << 30 : now.difference(_rolledAt!).inSeconds;
    if (goneS >= 120 && (tripActive || ignition) && (rolledS >= 90 || goneS >= 480)) {
      if (tripActive) unawaited(endTrip(at: last, atKm: _kmAtFrame));
      if (ignition) _setIgnition(false, last ?? now);
      drive.reset();
      event('car_off', hadTrip ? 'BMS off, trip ended' : 'BMS off');
      debugPrint('ENGINE: car off (no BMS data for ${goneS ~/ 60} min)');
    }
    if (goneS >= 600 && charging && d != null) {
      away = AwayCharge(last ?? now, soc ?? 0, math.max(d!.current, 0));
      unawaited(_endCharge(d!));
      debugPrint('ENGINE: phone away from the charging car (no BMS data for 10 min)');
    }
  }

  DateTime? _rolledAt;

  // ---- location health: find out why there is no location, report it, try again ----
  DateTime? _lastGpsCheck, _gpsReportAt, _gpsWanted;
  String? gpsProblem;
  String? _gpsReported;

  Future<void> _checkGps(DateTime now) async {
    if (bms.state == LinkState.demo) return;
    final f = gps.last;
    final ageS = f == null ? 1 << 30 : now.difference(f.t).inSeconds;
    final d = await gps.diagnose();
    // a known cause is reported at once; "no signal" only while the car is being used
    var why = GpsService.problemOf(d);
    // (and only after it had 3 minutes to find the satellites)
    if (!tripActive && !ignition) {
      _gpsWanted = null;
    } else {
      _gpsWanted ??= now;
    }
    if (why == null && _gpsWanted != null && ageS > 180 && now.difference(_gpsWanted!).inSeconds > 180) {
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

  /// A believable position (GPS jumps never get here, see [GpsService]).
  void onFix(Fix f) {
    if (!tripActive) return;
    final l = _lastTrackFix;
    final dtS = l == null ? 999 : f.t.difference(l.t).inSeconds;
    final dist = l == null ? 999.0 : haversineM(l.lat, l.lon, f.lat, f.lon);
    final turn = l == null ? 0.0 : ((f.heading - l.heading + 540) % 360 - 180).abs();
    final braked = l != null && (l.speedKmh - f.speedKmh) > 12; // the end of a braking is kept too
    final due = l == null || dtS >= 30 || (dtS >= 4 && dist >= 25) || (dist >= 10 && turn > 35) || (dtS >= 2 && braked);
    if (!due || f.accuracy > 40) return;
    _lastTrackFix = f;
    final p = TrackPoint(f.t.millisecondsSinceEpoch, f.lat, f.lon, f.speedKmh, f.accuracy);
    if (liveTrack.isNotEmpty && !reachable(liveTrack.last, p)) liveBreaks.add(liveTrack.length);
    liveTrack.add(p);
    if (liveTrack.length > 6000) {
      liveTrack.removeRange(0, 1000);
      final moved = [for (final i in liveBreaks) if (i > 1000) i - 1000];
      liveBreaks
        ..clear()
        ..addAll(moved);
    }
    if (persist) {
      db.insert('gps', {
        't': p.t,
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
    var spd = gps.nowKmh;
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
    tripStart = d?.t ?? clockNow();
    if (bms.state != LinkState.demo && d != null && clockNow().difference(d!.t).inSeconds > 30) {
      tripStart = clockNow();
    }
    tripIdleWh = 0;
    _tripBins.clear();
    _jumps0 = gps.jumps;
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
    liveBreaks.clear();
    _lastTrackFix = null;
    tripResumed = false;
    _kmAtFrame = 0;
    if (persist) {
      final mine = _opening = db.insert('trips', {
        'start_t': tripStart!.millisecondsSinceEpoch,
        'soc_start': tripSoc0,
        'start_lat': tripLat0,
        'start_lon': tripLon0,
        'up': 0,
      });
      final id = await mine;
      if (!identical(_opening, mine)) return; // it ended already
      _opening = null;
      tripId = id;
    }
    if (f != null && clockNow().difference(f.t).inSeconds < 60) onFix(f);
    event('trip_start', 'SOC $tripSoc0%');
    _wakeLock();
    if (persist) unawaited(_saveRunning());
    notifyListeners();
  }

  double get tripKm => math.max(0, gps.odoKm - _tripOdo0);
  double get tripNetWh => tripWh - tripRegenWh;
  double? get tripWhKm => tripKm > 0.2 ? tripNetWh / tripKm : null;
  double? get tripKmAh => (tripAh - tripRegenAh) > 0.05 && tripKm > 0.2 ? tripKm / (tripAh - tripRegenAh) : null;
  Duration get tripDuration => tripStart == null ? Duration.zero : (d?.t ?? clockNow()).difference(tripStart!);

  /// Ends the trip. [at] = when the car stopped (the trip keeps running for a while at a stop,
  /// so the waiting time is not added to the trip). [atKm] = the distance at that moment.
  Future<void> endTrip({DateTime? at, double? atKm}) async {
    if (!tripActive) return;
    var end = bms.state == LinkState.demo ? (d?.t ?? clockNow()) : clockNow();
    if (at != null && tripStart != null && at.isBefore(end) && at.isAfter(tripStart!)) {
      final waitS = end.difference(at).inMilliseconds / 1000;
      _dDrive = math.max(0, _dDrive - waitS);
      end = at;
    }
    final km = atKm != null && atKm > 0 ? math.min(atKm, tripKm) : tripKm;
    tripActive = false;
    drive.tripSaved();
    final open = tripId, opening = _opening;
    tripId = null;
    _opening = null;
    Future<int?> row0() async => open ?? await opening;
    if (persist) unawaited(_saveRunning());
    final f = gps.last;
    if (km < 0.3 && tripAh < 0.5) {
      final id = await row0();
      if (id != null) {
        await db.delete('trips', 'id = ?', [id]);
        await db.delete('gps', 'trip = ? AND up = 0', [id]);
      }
    } else {
      final secs = math.max(1, end.difference(tripStart!).inSeconds);
      final avg = tripMoveS > 30 ? km / (tripMoveS / 3600) : km / (secs / 3600);
      final whKm = km > 0.2 ? tripNetWh / km : 0.0;
      final track = List.of(liveTrack);
      final clean = CleanTrack(track, Set.of(liveBreaks), 0);
      final st = trackStats(clean);
      _dTrips++;
      if (!isGhost(km, tripNetWh)) {
        for (final x in _tripBins.entries) {
          final b = speedBins.putIfAbsent(x.key, () => [0, 0]);
          b[0] += x.value[0];
          b[1] += x.value[1];
          if (persist) unawaited(db.addSpeedBin(x.key, x.value[0], x.value[1]));
        }
      }
      _tripBins.clear();
      final row = <String, Object?>{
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
        'score': _score(whKm, km),
        'brake_wh': st.brakeWh,
        'air_wh': st.airWh,
        'idle_wh': tripIdleWh,
        'hard': st.hardBrakes.round(),
        'dropped': math.max(0, gps.jumps - _jumps0),
        'ghost': isGhost(km, tripNetWh) ? 1 : 0,
        'clean': kTripCheck,
        'resumed': tripResumed ? 1 : 0,
      };
      final id = await row0();
      if (id != null) await db.update('trips', {...row, 'up': 0}, 'id = ?', [id]);
      if (!persist) {
        final did = -(++_demoIds);
        _demoTrips.insert(0, {
          'id': did,
          'start_t': tripStart!.millisecondsSinceEpoch,
          'soc_start': tripSoc0,
          'start_lat': tripLat0,
          'start_lon': tripLon0,
          ...row,
          'up': 1,
        });
        demoTracks[did] = track;
      }
      event('trip_end', '${f1(km)} km, ${whKm > 0 ? '${f0(whKm)} Wh/km' : ''}');
    }
    await refresh();
    _wakeLock();
  }

  int? _score(double whKm, double km) {
    if (km < 2 || whKm <= 0) return null;
    final hist = trips
        .where((t) => kmOf(t) >= 2 && (t['wh'] as num).toDouble() > 0)
        .map((t) => (t['wh'] as num).toDouble() / kmOf(t))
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
      if (dt < 60 && gps.nowKmh < 3) tripIdleWh -= wh;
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
      _wKm0 = _useKm0 = -1;
      return;
    }
    if (_wKm0 < 0) {
      _wKm0 = gps.odoKm;
      _wWh = 0;
      _wS = 0;
    }
    if (_useKm0 < 0) {
      _useKm0 = gps.odoKm;
      _useWh = 0;
    }
    _useWh -= wh;
    if (gps.odoKm - _useKm0 >= 0.5) {
      recentUse.add(_useWh / (gps.odoKm - _useKm0));
      if (recentUse.length > 100) recentUse.removeAt(0);
      _useKm0 = gps.odoKm;
      _useWh = 0;
    }
    _wWh -= wh; // net energy out of the pack
    _wS += dt;
    if (_wS >= 20) {
      final km = gps.odoKm - _wKm0;
      if (km > 0.03 && _wWh > -50) {
        final spd = km / (_wS / 3600);
        final bin = math.min(4, spd ~/ 20);
        final b = _tripBins.putIfAbsent(bin, () => [0, 0]);
        b[0] += km;
        b[1] += _wWh;
      }
      _wKm0 = gps.odoKm;
      _wWh = 0;
      _wS = 0;
    }
  }

  // ---- charging sessions ----
  void _charging(BmsData x, double dt, double ah, double wh) {
    if (!charging) {
      if (x.current > 1.0 && gps.nowKmh < 3) {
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

  void _startCharge(BmsData x, {int? soc0, double? v0, double gapS = 0}) {
    if (tripActive) endTrip(at: drive.stoppedAt);
    charging = true;
    chgStart = x.t.subtract(Duration(seconds: _chgOn.round()));
    chgAh = _pendAh;
    chgWh = _pendWh;
    chgMaxA = x.current;
    chgMaxT = x.battTemp ?? 0;
    chgV0 = v0 ?? x.voltage;
    chgSoc0 = soc0 ?? x.soc;
    chgFull = false;
    chgGapS = gapS;
    chgCurve.clear();
    _chgOn = _pendAh = _pendWh = 0;
    event('charge_start', 'SOC $chgSoc0%${gapS > 60 ? ', now ${x.soc}% (began while the phone was away)' : ''}');
    _wakeLock();
    if (persist) unawaited(_saveRunning());
    notifyListeners();
  }

  Future<void> _endCharge(BmsData x) async {
    charging = false;
    _chgOff = 0;
    if (persist) unawaited(_saveRunning());
    // is this 100 % real, or did one cell reach the top first?
    await book.run();
    final real = book.real(x.soc);
    chgFull = x.soc >= 99 && real >= 97;
    if (chgFull) lastFullAt = x.t;
    await _storeCharge(chgStart!, x.t, chgAh, chgWh, chgSoc0, x.soc, chgV0, x.voltage, chgMaxA, chgMaxT,
        full: chgFull, gapS: chgGapS, socReal: real.round());
    event('charge_end', '${f1(chgAh)} Ah, SOC $chgSoc0% → ${x.soc}%${x.soc - real >= 3 ? ' (counted: ${f0(real)}%)' : ''}');
    if (chgFull) {
      _raise(AlertItem('chgdone', 0, 'Charging complete', 'Battery is full. About ${f0(rangeKm)} km. You can unplug.'));
    } else if (x.soc >= 99 && real < 97) {
      _raise(AlertItem('chgdone', 0, 'Charged to about ${f0(real)}%',
          'The BMS shows ${x.soc}%, but one cell reached the top before the others. About ${f0(rangeKm)} km.'));
    }
    await refresh();
    _wakeLock();
  }

  Future<void> _storeCharge(DateTime start, DateTime end, double ah, double wh, int soc0, int soc1, double v0, double v1,
      double maxA, double maxT,
      {bool full = false, bool est = false, double gapS = 0, int? socReal}) async {
    final grid = wh / cfg.chargerEff;
    final row = <String, Object?>{
      'start_t': start.millisecondsSinceEpoch,
      'end_t': end.millisecondsSinceEpoch,
      'ah': ah,
      'wh': wh,
      'soc_start': soc0,
      'soc_end': soc1,
      'v_start': v0,
      'v_end': v1,
      'max_a': maxA,
      'max_temp': maxT,
      'full': full ? 1 : 0,
      'grid_wh': grid,
      'cost': grid / 1000 * cfg.kwhPrice,
      'est': est ? 1 : 0,
      'gap_s': gapS.round(),
      'soc_real': socReal,
    };
    if (persist) {
      await db.insert('charges', row);
      if (est) await refresh();
    } else {
      _demoCharges.insert(0, {'id': -(++_demoIds), ...row, 'up': 1});
    }
  }

  // ---- alerts ----
  void _raise(AlertItem a, {Duration cool = const Duration(minutes: 30)}) {
    active.removeWhere((e) => e.key == a.key);
    active.add(a);
    active.sort((p, q) => q.level.compareTo(p.level)); // most serious first
    _alertsChanged = true;
    final last = _cooldown[a.key];
    final now = clockNow();
    if (last != null && now.difference(last) < cool) return;
    _cooldown[a.key] = now;
    if (!persist) return;
    Native.alert(a.key.hashCode & 0x7fffffff, a.title, a.body);
    event('alert', '${a.title}: ${a.body}');
  }

  void _clear(String key) {
    final n = active.length;
    active.removeWhere((e) => e.key == key);
    if (active.length != n) _alertsChanged = true;
  }

  bool _alertsChanged = false;

  void _alerts(BmsData x) {
    _checkAlerts(x);
    if (_alertsChanged) {
      _alertsChanged = false;
      live.tick();
    }
  }

  void _checkAlerts(BmsData x) {
    final soc = book.real(x.soc).round();
    if (x.current > 0.5 || soc > cfg.lowSocAlert + 3) {
      // charging, or charged again: low-battery warnings no longer apply
      _clear('soclow');
      _clear('soc10');
    } else if (x.current < 0 && soc <= 10) {
      _clear('soclow');
      _raise(AlertItem('soc10', 2, 'Battery critically low', '$soc% left, about ${f0(rangeKm)} km. Charge now.'),
          cool: const Duration(minutes: 10));
    } else if (x.current < 0 && soc <= cfg.lowSocAlert) {
      _clear('soc10');
      _raise(AlertItem('soclow', 1, 'Battery low', '$soc% left, about ${f0(rangeKm)} km.'));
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
    final rest = _restMv;
    if (rest != null && rest >= cfg.deltaAlertMv) {
      _raise(AlertItem('delta', 1, 'Cell imbalance', 'At rest the cells differ by ${f0(rest)} mV (cell ${x.minIdx + 1} lowest).'),
          cool: const Duration(hours: 6));
    } else if (rest != null && rest < cfg.deltaAlertMv * 0.7) {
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
  void _sample(BmsData x, DateTime t, {bool jumped = false}) {
    final busy = tripActive || charging || ignition;
    final every = busy ? 10 : 300;
    if (!jumped && _lastSample != null && t.difference(_lastSample!).inSeconds < every) return;
    _lastSample = t;
    final f = gps.hasFix ? gps.last : null;
    if (charging) chgCurve.add(CurvePoint(t, x.voltage, x.current, x.soc));
    final s = Smp(t.millisecondsSinceEpoch, x.voltage, x.current, x.soc, x.minCell, x.maxCell,
        temp: x.battTemp, spd: gps.nowKmh, lat: f?.lat, lon: f?.lon);
    book.add(s);
    if (!persist) {
      demoSamples.add(s);
      if (demoSamples.length > 20000) demoSamples.removeRange(0, 5000);
      return;
    }
    db.insert('samples', {
      't': s.t,
      'v': x.voltage,
      'i': x.current,
      'soc': x.soc,
      'cmin': x.minCell,
      'cmax': x.maxCell,
      'temp': x.battTemp,
      'mos': x.mosTemp,
      'spd': gps.nowKmh,
      'lat': f?.lat,
      'lon': f?.lon,
    });
  }

  Future<void> _flush(DateTime t) async {
    final km = _openKm;
    _lastOdo += km;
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
          'use': [for (final x in recentUse) _r(x, 0)],
          'lastFullAt': lastFullAt?.millisecondsSinceEpoch ?? 0,
          'lowCells': lowCellCount,
        }));
    // only today's row changed: no need to read the other days again
    final row = await db.query('daily', where: 'day = ?', whereArgs: [dayKey(t)]);
    if (row.isNotEmpty) {
      if (daily.isNotEmpty && daily.first['day'] == row.first['day']) {
        daily[0] = row.first;
      } else {
        daily.insert(0, row.first);
      }
    }
  }

  /// Clears live trip/charge state (used when demo mode starts or stops).
  Future<void> resetLive({bool demo = false}) async {
    _clearDemoLedger();
    tripActive = false;
    tripId = null;
    charging = false;
    ignition = false;
    drive.reset();
    d = null;
    _lastT = null;
    liveTrack.clear();
    liveBreaks.clear();
    chgCurve.clear();
    recentUse.clear();
    active.clear();
    away = null;
    _left = null;
    _quietS = 0;
    gps.carStands = false;
    book
      ..memoryOnly = demo
      ..clear();
    _dOut = _dIn = _dRegen = _dDrive = _dCharge = _dOn = _dMaxSpd = _dMaxDelta = 0;
    _lastOdo = gps.odoKm;
    _lastAlarms = 0;
    await _loadState();
    if (!demo) {
      await book.load();
      unawaited(book.run());
    }
    await refresh();
  }

  Future<void> wipe() async {
    await db.wipe();
    book.clear();
    recentUse.clear();
    ir.clear();
    chgCurve.clear();
    speedBins.clear();
    lowCellCount = [];
    totalOutAh = totalOutWh = totalInWh = totalRegenWh = odoKm = 0;
    lastFullAt = null;
    await refresh();
  }
}
