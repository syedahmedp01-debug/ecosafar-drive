import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../analysis.dart';
import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../fleet.dart';
import '../store.dart';
import '../ui/widgets/charts.dart';
import '../ui/widgets/kit.dart';
import '../widgets/car_bits.dart';
import '../widgets/maps.dart';
import '../widgets/sections.dart';
import 'battery_panel.dart';
import 'charging_panel.dart';
import 'control_panel.dart';
import 'copy_panel.dart';
import 'health_panel.dart';
import 'insights_panel.dart';
import 'route.dart';
import 'soc_panel.dart';

/// Everything about one car. Opens at once with the last known data, then keeps itself up to date:
/// the full report every 45 seconds, the live values every 5 seconds.
class VehiclePage extends StatefulWidget {
  final String id;
  const VehiclePage(this.id, {super.key});
  @override
  State<VehiclePage> createState() => _VehiclePageState();
}

class _VehiclePageState extends State<VehiclePage> with WidgetsBindingObserver {
  Map<String, dynamic>? data;
  String? err;
  List<Map<String, dynamic>>? cmds;
  final busy = ValueNotifier<bool>(false);
  final live = ValueNotifier<LivePos?>(null);
  final _jumps = JumpFilter();
  final layout = Layout.of('car');
  Timer? _slow, _fast;
  bool _liveBusy = false;
  int _loads = 0;

  /// When each phone was last asked to send its data (all car pages together).
  static final Map<String, DateTime> _nudged = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Store.read('car:${widget.id}').then((m) {
      if (m != null && data == null && mounted) setState(() => data = m);
    });
    _load().then((_) => _nudge());
    _timers();
  }

  void _timers() {
    _slow?.cancel();
    _fast?.cancel();
    _slow = Timer.periodic(const Duration(seconds: 45), (_) => _load(quiet: true));
    _fast = Timer.periodic(const Duration(seconds: 5), (_) => _live());
    _live();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _load(quiet: true);
      _timers();
    } else if (s == AppLifecycleState.paused) {
      _slow?.cancel();
      _fast?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _slow?.cancel();
    _fast?.cancel();
    busy.dispose();
    live.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (quiet && busy.value) return;
    final mine = ++_loads;
    busy.value = true;
    try {
      final d = await Api.I.vehicle(widget.id);
      debugPrint('ADMIN: vehicle ${widget.id} trips=${(d['trips'] as List?)?.length} days=${(d['daily'] as List?)?.length}');
      if (!mounted || mine != _loads) return;
      setState(() {
        data = d;
        cmds = null;
        err = null;
      });
    } catch (e) {
      if (mounted && mine == _loads) setState(() => err = '$e');
    } finally {
      if (mounted && mine == _loads) busy.value = false;
    }
  }

  /// Old data: asks the car's phones to send everything now, at most once in 10 minutes each.
  Future<void> _nudge() async {
    final c = car;
    if (!mounted || c == null || _version < 6) return;
    if (c.seen != null && DateTime.now().difference(c.seen!).inMinutes < 5) return;
    for (final p in _list('phones')) {
      final id = '${p['id']}', seen = asTime(p['seen']);
      if (p['status'] != 'active' || seen == null || DateTime.now().difference(seen).inDays >= 3) continue;
      if (_nudged[id] != null && DateTime.now().difference(_nudged[id]!).inMinutes < 10) continue;
      _nudged[id] = DateTime.now();
      try {
        await Api.I.command(widget.id, 'refresh', value: true, target: id);
      } catch (e) {
        debugPrint('ADMIN: refresh request failed $e');
      }
    }
  }

  Future<void> _live() async {
    if (_liveBusy || (data != null && _version < 6)) return;
    _liveBusy = true;
    try {
      final l = (await Api.I.live(vehicle: widget.id)).where((x) => normVid(x.vehicle) == normVid(widget.id));
      if (!mounted) return;
      var p = l.firstOrNull;
      if (p != null && p.hasLocation && !_jumps.accept(p.lat!, p.lon!, p.t ?? 0)) p = p.at(live.value?.lat, live.value?.lon);
      live.value = p != null && p.fresh ? p : null;
    } catch (_) {
      if (mounted && live.value?.fresh == false) live.value = null; // the full report shows connection errors
    } finally {
      _liveBusy = false;
    }
  }

  int get _version => n(data?['version'])?.toInt() ?? 4;

  Car? get car {
    final v = asMap(data?['vehicle']);
    return v == null ? Fleet.I.car(widget.id) : Car.from(v);
  }

  List<Map<String, dynamic>> _list(String k) => asMaps(data?[k]);

  @override
  Widget build(BuildContext context) {
    final c = car;
    final sections = c == null || data == null ? const <Section>[] : _sections(c);
    return Scaffold(
      appBar: AppBar(title: Text(widget.id), actions: [
        ValueListenableBuilder(
          valueListenable: busy,
          builder: (context, b, _) => b
              ? const Padding(
                  padding: EdgeInsets.all(15), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
              : IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
        ),
        IconButton(
          onPressed: sections.isEmpty ? null : () => customise(context, layout, sections),
          icon: const Icon(Icons.dashboard_customize_outlined),
          tooltip: 'Arrange sections',
        ),
      ]),
      body: SectionList(
        layout: layout,
        sections: sections,
        onRefresh: _load,
        header: [
          if (err != null) Panel(child: Hint(data == null ? err! : '$err Showing the last known data.', color: C.warn, icon: Icons.cloud_off_outlined)),
          if (c != null) _Hero(c, live),
          if (data == null && err == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (data != null && _version < 7)
            const Panel(accent: C.warn, child: NeedServer('Real capacity, charging curves, corrections and AI')),
        ],
      ),
    );
  }

  List<Section> _sections(Car c) {
    final a = asMap(data?['analysis']) ?? asMap(asMap(data?['vehicle'])?['analysis']);
    final found = checks(c, analysis: a, fleet: Fleet.I.cars);
    final todo = found.where((f) => f.level != Level.good).length;
    final joined = asMaps(a?['sessions']);
    final sessions = [...(joined.isEmpty ? _list('charges') : joined)]
      ..sort((x, y) => (n(y['start']) ?? 0).compareTo(n(x['start']) ?? 0));
    final commands = cmds ?? _list('commands');
    final trips = _list('trips'), events = _list('events');
    void onCmds(List<Map<String, dynamic>> l) => setState(() => cmds = l);
    final pair = copyPair(c, Fleet.I.cars);
    return [
      if (pair != null)
        Section('copy', 'Same battery in two entries', Icons.merge_type,
            (_) => CopyPanel(key: ValueKey('${pair.from.id}>${pair.to.id}'), from: pair.from, to: pair.to, onDone: _load)),
      Section('insights', 'Insights', Icons.auto_awesome_outlined,
          (_) => InsightsPanel(vehicle: widget.id, version: _version, findings: found),
          trailing: todo == 0 ? const Pill('OK', color: C.green) : Pill('$todo', color: found.first.level == Level.act ? C.danger : C.warn)),
      Section('location', 'Route today', Icons.route,
          (_) => _TodayMap(c, live, reports: '${asMap(data?['vehicle'])?['seen']}', version: _version),
          trailing: Text(c.gpsAt == null ? '' : ago(c.gpsAt), style: tSmall)),
      Section('charging', 'Charging', Icons.ev_station_outlined,
          (_) => ChargingPanel(vehicle: widget.id, version: _version, sessions: sessions),
          trailing: Text('${sessions.length}', style: tSmall)),
      Section('capacity', 'Battery health', Icons.battery_charging_full_outlined,
          (_) => HealthPanel(car: c, analysis: a, history: _list('cal_history'), version: _version, onChanged: _load),
          trailing: c.cal.isEmpty ? null : const Pill('adjusted', color: C.blue)),
      Section('soc', 'Cells by battery %', Icons.stacked_line_chart, (_) => SocMapPanel(vehicle: widget.id, version: _version), open: false),
      Section('energy', 'Energy, brakes and CO₂', Icons.eco_outlined, (_) => _Energy(c, asMap(a?['energy']), _list('daily'))),
      Section('daily', 'Daily use', Icons.bar_chart, (_) => _Daily(withoutFalseKm(_list('daily'), trips), dailyPercent(asMaps(a?['soc_daily']), _list('daily'), _packKwh(c)))),
      Section('trips', 'Trips', Icons.directions_car_outlined, (_) => _trips(trips), trailing: Text('${trips.length}', style: tSmall)),
      Section('places', 'Charging places', Icons.place_outlined, (_) => PlacesPanel(asMaps(a?['places']), _version), open: false),
      Section('report', 'Last report', Icons.speed_outlined, (_) => _report(c), open: false),
      Section('cells', 'Cells and BMS', Icons.grid_view_outlined, (_) => BatteryPanel(c.pack), open: false, bare: true),
      Section(
          'control',
          'Car control',
          Icons.power_settings_new,
          (_) => CarControlBox(vehicle: widget.id, version: _version, battery: c.pack, commands: commands, onChanged: onCmds),
          open: false),
      Section(
          'settings',
          'BMS switches and settings',
          Icons.tune,
          (_) => RemotePanel(vehicle: widget.id, battery: c.pack, commands: commands, version: _version, onChanged: onCmds),
          open: false,
          bare: true),
      Section(
          'phones',
          'Phones and app logs',
          Icons.phone_android,
          (_) => PhonesControl(
              vehicle: widget.id, version: _version, phones: _list('phones'), logs: _list('logs'), onCommands: onCmds, onReload: _load),
          open: false,
          bare: true),
      Section('messages', 'Messages to the customer', Icons.chat_outlined,
          (_) => MessagesBox(vehicle: widget.id, version: _version, messages: _list('messages')),
          open: false),
      Section(
          'history',
          'History',
          Icons.history,
          (_) => events.isEmpty
              ? const EmptyNote(Icons.history, 'Nothing yet.')
              : MoreList(events, (e) => EventTile(e), key: ValueKey(events.length), step: 10),
          open: false),
    ];
  }

  static double? _packKwh(Car c) {
    final ah = n(c.summary?['real_ah']) ?? n(c.pack?['nominal_ah']), cells = (c.pack?['cells'] as List?)?.length ?? 24;
    return ah == null ? null : ah * cells * 3.2 / 1000;
  }

  Widget _trips(List<Map<String, dynamic>> trips) => trips.isEmpty
      ? const EmptyNote(Icons.route, 'No trips received yet.')
      : MoreList(
          trips,
          (t) => MergeSemantics(
            child: InkWell(
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RoutePage(widget.id, trip: t))),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(children: [
                  Icon(Icons.route, color: kSpeedBands[speedBand(n(t['avg_spd']) ?? 0)].$2, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(asTime(t['start']) == null ? '—' : dateTimeLabel(asTime(t['start'])!), style: tBody),
                      if (asMap(t['clean'])?['note'] != null) Text('${asMap(t['clean'])!['note']}', style: tSmall.copyWith(color: C.warn)),
                      Text('${mins(t)} · ${t['soc_start'] ?? '—'}→${t['soc_end'] ?? '—'}% · top ${f0(n(asMap(t['clean'])?['max_spd']) ?? n(t['max_spd']) ?? 0)} km/h', style: tSmall),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('${f1(n(asMap(t['clean'])?['km']) ?? n(t['km']) ?? 0)} km', style: numStyle(16)),
                    Text(whKm(t), style: tSmall),
                  ]),
                ]),
              ),
            ),
          ),
          key: ValueKey(trips.length),
        );

  Widget _report(Car c) {
    final s = c.status;
    String v(String k, int dp) => n(s[k]) == null ? '—' : n(s[k])!.toStringAsFixed(dp);
    return Column(children: [
      StatGrid([
        Stat('Voltage', v('voltage', 1), 'V'),
        Stat('Current', v('current', 1), 'A'),
        Stat('Odometer', n(s['odo_km']) == null ? '—' : thousands(n(s['odo_km'])!), 'km'),
        Stat('Cell spread', v('delta_mv', 0), 'mV'),
        Stat('Battery temp', v('batt_temp', 1), '°C'),
        Stat('BMS temp', v('mos_temp', 1), '°C'),
        Stat('Cycles', v('cycles', 0), ''),
        Stat('Average', v('wh_km', 0), 'Wh/km'),
        Stat('km per Ah', v('km_ah', 2), ''),
        Stat('Pack resistance', v('ir_mohm', 1), 'mΩ'),
        Stat('Lowest cell', v('cell_min', 3), 'V'),
        Stat('Highest cell', v('cell_max', 3), 'V'),
      ]),
      const SizedBox(height: 10),
      KV('Reported', c.seen == null ? 'never' : dateTimeLabel(c.seen!)),
      KV('BMS link', c.bms.isEmpty ? '—' : c.bms),
      KV('BMS', '${c.device['bms'] ?? '—'}'),
      KV('Customer\'s phone', [c.phoneModel, if (c.app.isNotEmpty) 'app ${c.app}'].where((x) => x.isNotEmpty).join(' · ')),
    ]);
  }
}

/// Battery, range and what the car does right now. The live values move without redrawing the page.
class _Hero extends StatelessWidget {
  final Car c;
  final ValueNotifier<LivePos?> live;
  const _Hero(this.c, this.live);

  @override
  Widget build(BuildContext context) => Panel(
        gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(C.card2, C.blue, 0.16)!, C.card, Color.lerp(C.card, C.green, 0.08)!]),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.customer.isEmpty ? 'Customer' : c.customer, style: tTitle, overflow: TextOverflow.ellipsis),
                Text([c.model, c.battery].where((s) => s.isNotEmpty).join(' · '), style: tSmall),
              ]),
            ),
            const SizedBox(width: 8),
            ValueListenableBuilder(
              valueListenable: live,
              builder: (context, p, _) => p == null
                  ? Pill(carState(c), color: carColor(c), icon: carIcon(c))
                  : Pill('LIVE · ${p.mode.isEmpty ? 'Car on' : p.mode}', color: C.green, icon: Icons.sensors),
            ),
          ]),
          const SizedBox(height: 14),
          ValueListenableBuilder(
            valueListenable: live,
            builder: (context, p, _) {
              final soc = p?.soc ?? c.soc, kw = p?.kw ?? _kw(c), v = p?.v ?? n(c.status['voltage']), i = p?.i ?? n(c.status['current']);
              return Row(children: [
                RepaintBoundary(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: (soc ?? 0) / 100),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (context, x, child) => GaugeRing(value: x, size: 132, color: soc != null && soc <= 20 ? C.danger : null, child: child!),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(soc == null ? '—' : '${f0(soc)}%', style: numStyle(32, weight: FontWeight.w700)),
                      Text(c.realSoc != null ? 'really ${f0(c.realSoc!)}%' : (c.rangeKm == null ? '' : '${f0(c.rangeKm!)} km'),
                          style: tSmall.copyWith(color: c.realSoc == null ? null : C.warn)),
                    ]),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: StatGrid([
                    Stat(p != null ? 'Speed' : 'Today', p != null ? f0(p.spd ?? 0) : (c.todayKm == null ? '—' : f1(c.todayKm!)), p != null ? 'km/h' : 'km'),
                    Stat(kw != null && kw > 0.2 ? 'Into battery' : 'Power', kw == null ? '—' : f1(kw.abs()), 'kW'),
                    Stat('Voltage', v == null ? '—' : f1(v), 'V'),
                    Stat('Current', i == null ? '—' : f1(i), 'A'),
                  ], cols: 2),
                ),
              ]);
            },
          ),
          const SizedBox(height: 14),
          ContactButtons(c.phone),
        ]),
      );

  static double? _kw(Car c) {
    final v = n(c.status['voltage']), i = n(c.status['current']);
    return v == null || i == null ? null : v * i / 1000;
  }
}

/// Today's driving coloured by speed, with the car where it is now.
class _TodayMap extends StatefulWidget {
  final Car c;
  final ValueNotifier<LivePos?> live;
  final String reports; // changes with every report of the car
  final int version;
  const _TodayMap(this.c, this.live, {required this.reports, required this.version});
  @override
  State<_TodayMap> createState() => _TodayMapState();
}

class _TodayMapState extends State<_TodayMap> {
  Track? t;
  bool fitted = false;
  final ctrl = MapController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_TodayMap old) {
    super.didUpdateWidget(old);
    if (old.reports != widget.reports) _load();
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final x = await Api.I.track(widget.c.id, day: dayKey(DateTime.now()));
      if (!mounted) return;
      setState(() => t = x);
      if (!fitted && x.points.length > 1) {
        fitted = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ctrl.fitCamera(CameraFit.bounds(
              bounds: LatLngBounds.fromPoints([for (final p in x.points) LatLng(p[1], p[2])]), padding: const EdgeInsets.all(30), maxZoom: 16));
        });
      }
    } catch (e) {
      debugPrint('ADMIN: today\'s route $e'); // the map still shows the last place
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final p = t?.points ?? const [];
    if (!c.hasLocation && p.isEmpty) {
      return const EmptyNote(Icons.location_off_outlined, 'No GPS location received yet.');
    }
    final at = c.hasLocation ? LatLng(c.lat!, c.lon!) : LatLng(p.last[1], p.last[2]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 240,
          child: FlutterMap(
            mapController: ctrl,
            options: MapOptions(
                initialCenter: at,
                initialZoom: 14.5,
                maxZoom: 19,
                backgroundColor: C.bg2,
                // one finger scrolls the page, two fingers move the map
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.pinchZoom | InteractiveFlag.pinchMove | InteractiveFlag.doubleTapZoom)),
            children: [
              const Tiles(),
              if (t != null) PolylineLayer(polylines: speedLines(t!), simplificationTolerance: 0.4),
              ValueListenableBuilder(
                valueListenable: widget.live,
                builder: (context, l, _) => MarkerLayer(markers: [
                  Marker(
                      point: l != null && l.hasLocation ? LatLng(l.lat!, l.lon!) : at,
                      width: 22,
                      height: 22,
                      child: dot(l != null ? C.blue : carColor(c), border: 3)),
                ]),
              ),
              attribution,
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      if (p.length > 1) ...[
        const SpeedLegend(),
        const SizedBox(height: 8),
        Text('${f1(t!.km)} km by GPS · top ${f0(t!.top)} km/h · ${t!.hardBraking().length} hard braking', style: tSmall),
      ] else
        Text('Not driven today. This is the last known place.', style: tSmall),
      if (c.gpsProblem.isNotEmpty) Hint('Location: ${c.gpsProblem}', color: C.warn, icon: Icons.location_off_outlined),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RoutePage(c.id, day: dayKey(DateTime.now())))),
            icon: const Icon(Icons.route, size: 18),
            label: const Text('Today\'s route'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => launchUrl(Uri.parse('https://maps.google.com/?q=${at.latitude},${at.longitude}'), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.place_outlined, size: 18),
            label: const Text('Google Maps'),
          ),
        ),
      ]),
    ]);
  }
}

class _Energy extends StatelessWidget {
  final Car c;
  final Map<String, dynamic>? e; // the server's figures (v7)
  final List<Map<String, dynamic>> daily;
  const _Energy(this.c, this.e, this.daily);

  @override
  Widget build(BuildContext context) {
    final life = lifetime(c);
    final days = daily.take(30).toList();
    double sum(String k) => days.fold(0, (a, d) => a + (n(d[k]) ?? 0));
    final km = n(e?['km']) ?? sum('km');
    final co2 = n(e?['co2_kg']) ?? co2Saved(sum('km'), sum('kwh_out') / kChargerEfficiency);
    final regen = n(e?['regen_wh']) ?? sum('kwh_regen') * 1000, brake = n(e?['brake_loss_wh']);
    final period = n(e?['days']) == null ? 'Last ${days.length} days recorded' : 'Last ${f0(n(e!['days'])!)} days';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('$period · ${f0(km)} km', style: tSmall),
      const SizedBox(height: 10),
      if ((n(e?['ghost_km']) ?? 0) >= 1) ...[
        Text('${f0(n(e!['ghost_km'])!)} km of false GPS distance are left out', style: tSmall),
        const SizedBox(height: 10),
      ],
      StatGrid([
        Stat('CO₂ avoided', km < 0.5 ? '—' : f1(co2), 'kg', color: C.green),
        Stat('Petrol not burnt', km < 0.5 ? '—' : f1(n(e?['petrol_l']) ?? km / 14), 'L'),
        if (n(e?['saved_rs']) != null) Stat('Money saved', rs(n(e!['saved_rs'])!), '', size: 18),
        Stat('Regenerated', f2(regen / 1000), 'kWh'),
        if (brake != null) Stat('Lost in brakes', f2(brake / 1000), 'kWh', color: C.warn),
        if (n(e?['brake_pct']) != null) Stat('Brake loss', f1(n(e!['brake_pct'])!), '% of use'),
      ]),
      if (brake != null && n(e?['brake_km']) != null)
        Hint('Brake loss is known for ${f0(n(e!['brake_km'])!)} of ${f0(km)} km, where GPS was good.'),
      if (life != null) ...[
        const SizedBox(height: 10),
        KV('CO₂ avoided since recording began', '${f0(life.co2)} kg'),
      ],
      Hint('${e?['note'] ?? 'Estimate against a petrol Mehran: 14 km per litre, 2.31 kg CO₂ per litre, 0.45 kg per kWh from the grid.'}'),
    ]);
  }
}

class _Daily extends StatefulWidget {
  final List<Map<String, dynamic>> rows;
  final Map<String, ({double used, double charged, bool estimate})> percent;
  const _Daily(this.rows, this.percent);
  @override
  State<_Daily> createState() => _DailyState();
}

class _DailyState extends State<_Daily> {
  int days = 14, what = 0;

  @override
  Widget build(BuildContext context) {
    final byDay = {for (final r in widget.rows) '${r['day']}': r};
    final now = DateTime.now();
    final list = [for (var i = days - 1; i >= 0; i--) DateTime(now.year, now.month, now.day - i)];
    double v(DateTime d, String k) => n(byDay[dayKey(d)]?[k]) ?? 0;
    double sum(String k) => list.fold(0, (a, d) => a + v(d, k));
    ({double used, double charged, bool estimate})? pct(DateTime d) => widget.percent[dayKey(d)];
    final used = [for (final d in list) if ((pct(d)?.used ?? 0) > 0) pct(d)!.used];
    final estimated = list.any((d) => pct(d)?.estimate == true && pct(d)!.used > 0);
    final values = [
      for (final d in list)
        switch (what) { 0 => pct(d)?.used ?? 0, 1 => v(d, 'km'), 2 => v(d, 'kwh_out'), 3 => v(d, 'kwh_in'), 4 => pct(d)?.charged ?? 0, _ => v(d, 'km') > 0.5 ? v(d, 'kwh_out') * 1000 / v(d, 'km') : 0.0 }
    ];
    final km = sum('km');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (i, s) in ['Battery % used', 'km', 'kWh used', 'kWh charged', '% charged', 'Wh/km'].indexed)
            Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: Text(s), selected: what == i, onSelected: (_) => setState(() => what = i))),
          for (final d in [14, 30, 90])
            Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: Text('$d d'), selected: days == d, selectedColor: C.blue.withValues(alpha: 0.25), onSelected: (_) => setState(() => days = d))),
        ]),
      ),
      const SizedBox(height: 12),
      barChart(values, [for (final d in list) days == 14 ? dowLabel(d) : dayLabel(d)], color: C.blue, left: (v) => v == 0 ? '0' : f0(v)),
      const SizedBox(height: 10),
      StatGrid([
        Stat('Distance', f0(km), 'km'),
        Stat('Energy', f1(sum('kwh_out')), 'kWh'),
        Stat('Average', km > 1 ? f0(sum('kwh_out') * 1000 / km) : '—', 'Wh/km'),
        Stat('Used a day', used.isEmpty ? '—' : f0(used.reduce((a, b) => a + b) / used.length), '%'),
        Stat('Trips', f0(sum('trips')), ''),
        Stat('Driving', f1(sum('drive_h')), 'h'),
        Stat('Charging', f1(sum('charge_h')), 'h'),
      ]),
      if ((what == 0 || what == 4) && estimated) const Hint('Some days are worked out from the energy used, because the charge was not counted on them.'),
    ]);
  }
}
