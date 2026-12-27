import 'dart:math' as math;

import '../../app_state.dart';
import '../../bms/bms_service.dart';
import '../../core/format.dart';
import '../../logic/engine.dart';
import 'scene.dart';

/// The car as it is known right now: from its own BMS on this phone, or, when this phone is not
/// with the car, as the phone that is with it reported it.
class CarNow {
  final CarState state;
  final bool fromCloud, live, demo;
  final double? soc; // corrected
  final int? shown; // what the BMS shows
  final double speed, kw;
  final double? range, fullRange, volts, amps, temp, spread, lat, lon;
  final DateTime? seen, placeAt;
  final List<double> cells;
  final int? low; // index of the lowest cell
  final String label, note;
  const CarNow(this.state,
      {required this.label,
      required this.note,
      this.fromCloud = false,
      this.live = false,
      this.demo = false,
      this.soc,
      this.shown,
      this.speed = 0,
      this.kw = 0,
      this.range,
      this.fullRange,
      this.volts,
      this.amps,
      this.temp,
      this.spread,
      this.lat,
      this.lon,
      this.seen,
      this.placeAt,
      this.cells = const [],
      this.low});

  bool get corrected => soc != null && shown != null && shown! - soc! >= 2;

  static CarNow read() {
    final a = AppState.I, e = a.engine, c = a.cloud;
    return c.hasCar && ((e.carOff && c.liveElsewhere) || e.d == null) ? _cloud(a) : _own(a, e);
  }

  static CarNow _own(AppState a, Engine e) {
    final d = e.d, demo = a.bms.state == LinkState.demo, live = a.bms.streaming || demo;
    final state = e.carOff
        ? CarState.off
        : switch (e.mode) {
            VehicleMode.charging => CarState.charging,
            VehicleMode.driving => CarState.driving,
            _ => CarState.on,
          };
    final last = a.bms.lastFrameAt ?? d?.t;
    final away = e.away != null && e.awaySoc != null;
    String label, note;
    if (a.cfg.bmsId.isEmpty && !demo) {
      label = 'No battery paired';
      note = 'EcoSafar pairs it once: More, then EcoSafar admin.';
    } else if (away) {
      label = 'Charging without this phone';
      note = 'About ${f0(e.awaySoc!)}% by now, worked out from ${f0(e.away!.amps)} A when you left ${ago(e.away!.since)}.';
    } else {
      switch (state) {
        case CarState.off:
          label = 'Car off';
          note = last == null ? 'Connects by itself when you switch the car on.' : 'Switched off ${ago(last)}. Connects by itself.';
        case CarState.charging:
          final eta = e.etaMin;
          label = 'Charging';
          note = eta == null || eta < 1 ? 'Topping up the last percent.' : 'Full around ${hm(e.carTime.add(Duration(minutes: eta.round())))}.';
        case CarState.driving:
          label = e.tripResumed ? 'Driving, trip resumed' : 'Driving';
          note = '${f1(e.tripKm)} km on this trip.';
        case CarState.on:
          label = 'Ready to drive';
          note = e.rangeBasis;
      }
      if (!live && state != CarState.off) {
        label = 'Reconnecting';
        note = 'Bluetooth lost ${ago(last)}. Nothing is lost: the BMS keeps counting.';
      }
    }
    return CarNow(state,
        label: label,
        note: note,
        live: live,
        demo: demo,
        soc: away ? e.awaySoc : e.soc,
        shown: d?.soc,
        speed: state == CarState.off || !a.gps.hasFix ? 0 : a.gps.speedKmh,
        kw: !live || d == null ? 0 : d.powerKw,
        range: d == null ? null : e.rangeKm,
        fullRange: d == null ? null : e.fullRangeKm,
        volts: d?.voltage,
        amps: live ? d?.current : null,
        temp: d?.battTemp,
        spread: d?.deltaMv,
        lat: a.gps.last?.lat,
        lon: a.gps.last?.lon,
        placeAt: a.gps.last?.t,
        seen: last,
        cells: d?.cells ?? const [],
        low: d?.minIdx);
  }

  static CarNow _cloud(AppState a) {
    final c = a.cloud, s = c.status!, live = c.liveElsewhere;
    double? n(String k) => s[k] is num ? (s[k] as num).toDouble() : null;
    final m = '${s['mode'] ?? ''}';
    final state = !live ? CarState.off : (m == 'Driving' ? CarState.driving : (m == 'Charging' ? CarState.charging : CarState.on));
    final v = n('voltage'), i = n('current'), t = n('gps_t'), d = c.batteryData;
    final shown = n('soc')?.round();
    final real = n('soc_real') ?? n('soc');
    return CarNow(state,
        fromCloud: true,
        live: live,
        label: live ? switch (state) { CarState.driving => 'Driving', CarState.charging => 'Charging', _ => 'Car on' } : 'Car off',
        note: live
            ? 'Live from ${c.via.isEmpty ? 'the car\'s phone' : c.via}, ${ago(c.seen)}.'
            : 'Last report ${ago(c.seen)}${c.fromOtherPhone ? ' from ${c.via}' : ''}.',
        soc: real == null ? null : math.min(100, math.max(0, real)),
        shown: shown,
        speed: live ? (n('spd') ?? 0) : 0,
        kw: live && v != null && i != null ? v * i / 1000 : 0,
        range: n('range_km'),
        volts: v,
        amps: i,
        temp: n('batt_temp'),
        spread: n('delta_mv'),
        lat: (n('lat') ?? 0) == 0 ? null : n('lat'),
        lon: (n('lon') ?? 0) == 0 ? null : n('lon'),
        placeAt: t == null ? null : DateTime.fromMillisecondsSinceEpoch(t.toInt()),
        seen: c.seen,
        cells: d?.cells ?? const [],
        low: d?.minIdx);
  }
}
