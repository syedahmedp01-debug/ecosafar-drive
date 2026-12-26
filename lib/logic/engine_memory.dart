part of 'engine.dart';

/// What the engine remembers across restarts of the app: counters, the trip or charge that was
/// running, and why the phone had stopped the app.
extension EngineMemory on Engine {
  /// Counters, resistance history and speed bins as saved on the phone.
  Future<void> _loadState() async {
    totalOutAh = totalOutWh = totalInWh = totalRegenWh = odoKm = 0;
    lastFullAt = null;
    lowCellCount = [];
    recentUse.clear();
    final js = await db.get('engine');
    if (js != null) {
      final m = jsonDecode(js) as Map<String, dynamic>;
      double g(String k) => (m[k] as num?)?.toDouble() ?? 0;
      totalOutAh = g('outAh');
      totalOutWh = g('outWh');
      totalInWh = g('inWh');
      totalRegenWh = g('regenWh');
      odoKm = g('odo');
      final lf = (m['lastFullAt'] as num?)?.toInt();
      if (lf != null && lf > 0) lastFullAt = DateTime.fromMillisecondsSinceEpoch(lf);
      lowCellCount = ((m['lowCells'] as List?) ?? []).map((e) => (e as num).toInt()).toList();
      recentUse.addAll([for (final x in (m['use'] as List?) ?? const []) if (x is num) x.toDouble()]);
    }
    ir.clear();
    _cellIr = null;
    final rows = await db.query('ir', orderBy: 't DESC', limit: 3000);
    for (final r in rows.reversed) {
      final c = (r['cells'] as String?) ?? '';
      ir.add(IrEvent(
          DateTime.fromMillisecondsSinceEpoch(r['t'] as int),
          (r['r'] as num).toDouble(),
          (r['r25'] as num?)?.toDouble() ?? (r['r'] as num).toDouble(),
          (r['temp'] as num?)?.toDouble() ?? 25,
          c.isEmpty ? <double>[] : c.split(',').map(double.parse).toList(),
          (r['soc'] as num?)?.toInt()));
    }
    speedBins.clear();
    for (final r in await db.query('speedbins')) {
      speedBins[r['bin'] as int] = [(r['km'] as num).toDouble(), (r['wh'] as num).toDouble()];
    }
  }

  Future<void> load() async {
    whPerKm = cfg.defaultWhKm;
    await _loadState();
    await book.load();
    await _resume();
    await refresh();
    if (persist) {
      final boot = await Native.takeBootStart();
      await event('app_start', boot ? '$kEngineVersion · started by itself after the phone restarted' : kEngineVersion);
      if (boot) debugPrint('APP: started after phone restart');
      await _reportDowntime(boot);
    }
  }

  /// Slow work that nobody waits for: old days and old trips are checked with the new method.
  Future<void> catchUp() async {
    await book.catchUp();
    await checkOldTrips();
  }

  // ---------------------------------------------------------------- the running trip or charge

  /// Written every 15 s while something runs: if the phone closes the app, nothing is lost.
  Future<void> _saveRunning() async {
    _lastSaved = clockNow();
    final x = d;
    await db.set(
        'running',
        jsonEncode({
          't': clockNow().millisecondsSinceEpoch,
          if (x != null)
            'bms': {
              't': x.t.millisecondsSinceEpoch,
              'remain': x.remainingAh,
              'soc': x.soc,
              'v': x.voltage,
              'i': x.current,
            },
          if (tripActive && tripId != null)
            'trip': {
              'id': tripId,
              'start': tripStart!.millisecondsSinceEpoch,
              'km': tripKm,
              'ah': tripAh,
              'wh': tripWh,
              'rah': tripRegenAh,
              'rwh': tripRegenWh,
              'iwh': tripIdleWh,
              'maxA': tripMaxA,
              'maxKw': tripMaxKw,
              'maxSpd': tripMaxSpd,
              'moveS': tripMoveS,
              'maxT': tripMaxTemp,
              'harsh': tripHarsh,
              'soc0': tripSoc0,
              'lat0': tripLat0,
              'lon0': tripLon0,
            },
          if (charging && chgStart != null)
            'charge': {
              'start': chgStart!.millisecondsSinceEpoch,
              'ah': chgAh,
              'wh': chgWh,
              'maxA': chgMaxA,
              'maxT': chgMaxT,
              'v0': chgV0,
              'soc0': chgSoc0,
              'gapS': chgGapS,
            },
        }));
  }

  /// After a restart of the app: go on with the trip or charge that was running, or close it with
  /// the figures it had.
  Future<void> _resume() async {
    Map<String, dynamic>? run;
    try {
      final s = await db.get('running');
      if (s != null) run = jsonDecode(s) as Map<String, dynamic>;
    } catch (_) {}
    _left = run;
    final now = clockNow().millisecondsSinceEpoch;
    final at = (run?['t'] as num?)?.toInt() ?? 0;
    final ageS = (now - at) / 1000;
    final trip = run?['trip'] as Map?;
    double g(Map m, String k) => (m[k] as num?)?.toDouble() ?? 0;
    for (final t in await db.query('trips', where: 'end_t IS NULL')) {
      if (trip != null && trip['id'] == t['id'] && ageS >= 0 && ageS < 600) {
        final pts = await trackOf(t);
        tripActive = true;
        tripResumed = true;
        tripId = t['id'] as int;
        tripStart = DateTime.fromMillisecondsSinceEpoch((trip['start'] as num).toInt());
        tripAh = g(trip, 'ah');
        tripWh = g(trip, 'wh');
        tripRegenAh = g(trip, 'rah');
        tripRegenWh = g(trip, 'rwh');
        tripIdleWh = g(trip, 'iwh');
        tripMaxA = g(trip, 'maxA');
        tripMaxKw = g(trip, 'maxKw');
        tripMaxSpd = g(trip, 'maxSpd');
        tripMoveS = g(trip, 'moveS');
        tripMaxTemp = g(trip, 'maxT');
        tripHarsh = g(trip, 'harsh').toInt();
        tripSoc0 = g(trip, 'soc0').toInt();
        tripLat0 = (trip['lat0'] as num?)?.toDouble();
        tripLon0 = (trip['lon0'] as num?)?.toDouble();
        final c = cleanTrack(pts);
        liveTrack.addAll(c.points);
        liveBreaks.addAll(c.breaks);
        _tripOdo0 = gps.odoKm - g(trip, 'km');
        ignition = true;
        ignitionSince = tripStart;
        drive.resume();
        if (pts.isNotEmpty && now - pts.last.t < 300000) gps.seed(pts.last);
        await event('trip_resumed', 'The app was closed for ${dur(Duration(seconds: ageS.round()))} during the trip');
        debugPrint('ENGINE: trip resumed after ${ageS.round()} s');
      } else {
        await _closeLeftTrip(t, trip != null && trip['id'] == t['id'] ? trip : null, run?['bms'] as Map?, at);
      }
    }
    final c = run?['charge'] as Map?;
    if (c != null) {
      if (ageS >= 0 && ageS < 4 * 3600) {
        // goes on if the charger is still connected when the BMS answers (see _afterRestart)
        charging = true;
        chgStart = DateTime.fromMillisecondsSinceEpoch((c['start'] as num).toInt());
        chgAh = g(c, 'ah');
        chgWh = g(c, 'wh');
        chgMaxA = g(c, 'maxA');
        chgMaxT = g(c, 'maxT');
        chgV0 = g(c, 'v0');
        chgSoc0 = g(c, 'soc0').toInt();
        chgGapS = g(c, 'gapS') + ageS;
        for (final s in await samplesBetween(chgStart!.millisecondsSinceEpoch, now)) {
          chgCurve.add(CurvePoint(DateTime.fromMillisecondsSinceEpoch(s.t), s.v, s.a, s.soc));
        }
        debugPrint('ENGINE: charge resumed after ${ageS.round()} s');
      } else {
        final b = (run?['bms'] as Map?) ?? const {};
        await _storeCharge(DateTime.fromMillisecondsSinceEpoch((c['start'] as num).toInt()),
            DateTime.fromMillisecondsSinceEpoch(at), g(c, 'ah'), g(c, 'wh'), g(c, 'soc0').toInt(), g(b, 'soc').toInt(), g(c, 'v0'),
            g(b, 'v'), g(c, 'maxA'), g(c, 'maxT'),
            gapS: g(c, 'gapS'));
      }
    }
    if (!charging && charges.isEmpty) {
      // the last charge's curve, for the Charging page
      final last = await db.query('charges', orderBy: 'start_t DESC', limit: 1);
      if (last.isNotEmpty) {
        for (final s in await samplesBetween(last.first['start_t'] as int, last.first['end_t'] as int)) {
          chgCurve.add(CurvePoint(DateTime.fromMillisecondsSinceEpoch(s.t), s.v, s.a, s.soc));
        }
      }
    }
  }

  /// A trip that was open when the phone closed the app a while ago: it gets the figures saved
  /// last, or at least its distance from the GPS points.
  Future<void> _closeLeftTrip(Map<String, Object?> t, Map? run, Map? lastBms, int at) async {
    final pts = await trackOf(t);
    if (run == null && pts.length < 2) {
      await db.delete('trips', 'id = ?', [t['id']]);
      return;
    }
    final c = cleanTrack(pts), st = trackStats(c);
    double g(String k) => (run?[k] as num?)?.toDouble() ?? 0;
    final km = run != null && g('km') > 0 ? g('km') : st.km;
    final end = run != null ? at : pts.last.t;
    final hours = math.max(1, end - (t['start_t'] as int)) / 3600000;
    final wh = g('wh') - g('rwh');
    await db.update(
        'trips',
        {
          'end_t': end,
          'km': km,
          'ah': g('ah') - g('rah'),
          'wh': wh,
          'regen_wh': g('rwh'),
          'soc_end': (lastBms?['soc'] as num?)?.toInt() ?? t['soc_start'],
          'max_a': g('maxA'),
          'max_kw': g('maxKw'),
          'max_spd': math.max(st.maxSpd, g('maxSpd')),
          'avg_spd': g('moveS') > 30 ? km / (g('moveS') / 3600) : km / hours,
          'move_s': g('moveS').round(),
          'end_lat': pts.isEmpty ? t['start_lat'] : pts.last.lat,
          'end_lon': pts.isEmpty ? t['start_lon'] : pts.last.lon,
          'max_temp': g('maxT'),
          'harsh': g('harsh').round(),
          'brake_wh': st.brakeWh,
          'air_wh': st.airWh,
          if (run != null) 'idle_wh': g('iwh'),
          'hard': st.hardBrakes.round(),
          'dropped': c.jumps,
          'ghost': run != null && isGhost(km, wh) ? 1 : 0,
          'clean': kTripCheck,
          'up': 0,
        },
        'id = ?',
        [t['id']]);
  }

  /// The first reading after a start: the BMS's own counter tells what happened meanwhile.
  void _afterRestart(BmsData x) {
    final b = _left?['bms'] as Map?;
    _left = null;
    if (b == null) return;
    double g(String k) => (b[k] as num?)?.toDouble() ?? 0;
    final secs = (x.t.millisecondsSinceEpoch - g('t')) / 1000;
    if (secs < 5 || secs > 14 * 86400) return;
    final ah = _bridgeAh(g('remain'), x, secs, charging ? math.max(g('i'), x.current) : x.current);
    if (ah == null || ah.abs() < 0.05) return;
    final v = (x.voltage + g('v')) / 2, wh = ah * v;
    _count(ah, wh);
    if (ah < 0) {
      if (tripActive) {
        tripAh -= ah;
        tripWh -= wh;
      } else if (ah < -3) {
        event('use_unseen', 'About ${f0(-ah)} Ah were used while the app was not running');
      }
    } else if (charging) {
      chgAh += ah;
      chgWh += wh;
    } else {
      _unseenCharge(g('soc').toInt(), g('v'), x, ah, wh, secs);
    }
  }

  // ---------------------------------------------------------------- old trips

  /// Energy used while the car stood during a trip, from the stored readings. Adds the kilometres and
  /// energy at each speed to [bins] (minutes of driving, like the live version).
  Future<double?> _standingWh(int from, int to, Map<int, List<double>>? bins) async {
    final rows = await db.query('samples', columns: ['t', 'v', 'i', 'spd'], where: 't >= ? AND t <= ?', whereArgs: [from, to], orderBy: 't', limit: 6000);
    if (rows.length < 5) return null;
    var wh = 0.0, wS = 0.0, wKm = 0.0, wWh = 0.0;
    for (var k = 1; k < rows.length; k++) {
      final a = rows[k - 1], b = rows[k];
      final dt = ((b['t'] as num) - (a['t'] as num)) / 1000;
      if (dt <= 0 || dt > 60) {
        wS = wKm = wWh = 0;
        continue;
      }
      final v0 = ((a['spd'] as num?) ?? 0).toDouble(), v1 = ((b['spd'] as num?) ?? 0).toDouble();
      final e = ((a['v'] as num) * (a['i'] as num) + (b['v'] as num) * (b['i'] as num)) / 2 * dt / 3600;
      if (v0 < 3 && v1 < 3 && e < 0) wh -= e;
      wS += dt;
      wKm += (v0 + v1) / 2 * dt / 3600;
      wWh -= e;
      if (wS >= 60) {
        if (bins != null && wKm > 0.03 && wWh > -50) {
          final x = bins.putIfAbsent(math.min(4, wKm / (wS / 3600) ~/ 20), () => [0, 0]);
          x[0] += wKm;
          x[1] += wWh;
        }
        wS = wKm = wWh = 0;
      }
    }
    return wh;
  }

  /// Trips recorded by older versions: GPS jumps and false kilometres are found and marked. The
  /// recorded points stay as they are.
  Future<void> checkOldTrips() async {
    if (!persist) return;
    final rows = await db.query('trips',
        where: 'end_t IS NOT NULL AND (clean IS NULL OR clean < ?)', whereArgs: [kTripCheck], orderBy: 'start_t DESC', limit: 600);
    var n = 0;
    // use by speed is worked out again once: older versions also counted what a lost GPS made up
    final bins = await db.get('bins') == '3' ? null : <int, List<double>>{};
    for (final t in rows) {
      if (!persist) return;
      final km = ((t['km'] as num?) ?? 0).toDouble(), wh = ((t['wh'] as num?) ?? 0).toDouble();
      final pts = await trackOf(t);
      final values = <String, Object?>{'clean': kTripCheck, 'ghost': wh > 0 && isGhost(km, wh) ? 1 : 0};
      if (pts.length >= 2) {
        final c = await cleanTrackOf(t), st = trackStats(c);
        values.addAll({'brake_wh': st.brakeWh, 'air_wh': st.airWh, 'hard': st.hardBrakes.round(), 'dropped': c.jumps});
        // clearly too long because of jumps: the cleaned distance counts
        final seen = (pts.last.t - pts.first.t) / math.max(1, (t['end_t'] as int) - (t['start_t'] as int));
        if (st.dropped > 0 && seen > 0.8 && km - st.km > math.max(1, km * 0.1)) values['km'] = st.km;
        final top = ((t['max_spd'] as num?) ?? 0).toDouble();
        if (st.maxSpd > 0 && top > st.maxSpd * 1.4) values['max_spd'] = st.maxSpd;
      }
      if (t['idle_wh'] == null || bins != null) {
        final x = await _standingWh(t['start_t'] as int, t['end_t'] as int, values['ghost'] == 1 ? null : bins);
        if (x != null) values['idle_wh'] = x;
      }
      await db.update('trips', values, 'id = ?', [t['id']]);
      n++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (bins != null) {
      if (bins.values.fold<double>(0, (a, b) => a + b[0]) >= 20) {
        await db.db.delete('speedbins');
        speedBins
          ..clear()
          ..addAll(bins);
        for (final x in bins.entries) {
          await db.addSpeedBin(x.key, x.value[0], x.value[1]);
        }
      }
      await db.set('bins', '3');
    }
    if (n > 0) {
      debugPrint('ENGINE: $n old trips checked');
      await refresh();
    }
  }

  // ---------------------------------------------------------------- when the phone stopped the app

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
    final now = (d['now'] as num?)?.toInt() ?? clockNow().millisecondsSinceEpoch;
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
    final issues = list.join('; ');
    if (issues != phoneIssues) {
      phoneIssues = issues;
      _uiTick(true);
    }
    final report = '${phoneIssues.isEmpty ? 'All phone settings OK' : phoneIssues} · ${h['brand']} ${h['model']} '
        '(Android sdk ${h['sdk']})';
    if (report != cfg.phoneReport) {
      cfg.phoneReport = report;
      await cfg.save();
      debugPrint('APP: phone check: $report');
      await event('phone_setup', report);
    }
  }
}
