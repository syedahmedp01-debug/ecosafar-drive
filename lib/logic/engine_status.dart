part of 'engine.dart';

num? _r(double? v, [int dp = 1]) => (v == null || !v.isFinite) ? null : double.parse(v.toStringAsFixed(dp));

/// What the notification shows and what goes to EcoSafar with every upload.
extension EngineStatus on Engine {
  void _updateNotification() {
    final x = d;
    final pct = x == null ? '--%' : '${soc!.round()}%';
    String text;
    var percent = -1;
    switch (mode) {
      case VehicleMode.charging:
        final eta = etaMin;
        if (x != null) percent = soc!.round().clamp(0, 100);
        text = 'Charging · $pct${eta == null ? '' : ' · ${dur(Duration(minutes: eta.round()))} to full'}';
        break;
      case VehicleMode.driving:
        final w = tripWhKm, st = drive.stoppedForS;
        text = st != null
            ? 'Driving · stopped ${f0(st / 60)} min · ${f1(tripKm)} km · $pct'
            : 'Driving · ${f1(tripKm)} km${w == null ? '' : ' · ${f0(w)} Wh/km'} · $pct';
        break;
      default:
        final far = awaySoc;
        text = far != null
            ? 'Charging, phone away · about ${f0(far)}% by now'
            : x == null
            ? (bms.state == LinkState.connected ? 'Connected to the car' : 'Car off · connects when the car is switched on')
            : '$pct · about ${f0(rangeKm)} km range · $modeLabel';
    }
    if (text == _lastNotifText) return;
    _lastNotifText = text;
    // the demo shows its charging too, clearly marked: the owner uses it to explain the app
    Native.updateService(persist ? 'EcoSafar · ${cfg.displayName}' : 'EcoSafar demo, not a real car', text, percent: percent);
  }

  void _wakeLock() {
    final on = bms.state == LinkState.connected && (tripActive || charging || ignition);
    if (persist) Native.setWakeLock(on || tripActive);
  }

  /// Snapshot sent with every upload (one row per vehicle in the fleet sheet).
  Map<String, Object?> statusJson() {
    final x = d;
    final f = gps.last;
    final today = summarize(1);
    return {
      't': clockNow().millisecondsSinceEpoch,
      'mode': modeLabel,
      'bms': bms.streaming ? 'live' : (bms.state == LinkState.connected ? 'connected' : 'offline'),
      'soc': x?.soc, // as the BMS shows it; the server corrects it by itself
      'soc_real': _r(soc, 0),
      'speed': _r(gps.nowKmh, 0),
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
      if (gps.jumps > 0) 'gps_jumps': gps.jumps,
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
        'expected': _r(book.now?.health.expected),
        'method': 2, // 2 = counted from an honest 100 % (v3), not from a voltage dip
      },
    };
  }
}
