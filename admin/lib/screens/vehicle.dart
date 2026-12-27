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
import '../stats.dart';
import '../store.dart';
import '../ui/widgets/charts.dart';
import '../ui/widgets/kit.dart';
import '../widgets/bits.dart';
import '../widgets/car_art.dart';
import '../widgets/car_bits.dart';
import '../widgets/maps.dart';
import '../widgets/sections.dart';
import '../widgets/time_chart.dart';
import 'ask.dart';
import 'battery_panel.dart';
import 'charging_panel.dart';
import 'control_panel.dart';
import 'copy_panel.dart';
import 'health_panel.dart';
import 'insights_panel.dart';
import 'passport_panel.dart';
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

  /// The live readings since the page opened, at most the last 10 minutes.
  final trace = ValueNotifier<List<LivePos>>(const []);
  final scroll = ScrollController();
  int tab = 0;
  static const _tabs = ['Overview', 'Driving', 'Battery', 'Charging', 'Energy', 'Control'];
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
    trace.dispose();
    scroll.dispose();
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
      if (p['status'] != 'active' || p['kind'] == 'web' || seen == null || DateTime.now().difference(seen).inDays >= 3) continue;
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
      if (p != null && p.fresh && (trace.value.isEmpty || trace.value.last.t != p.t)) {
        final l = [...trace.value, p];
        trace.value = l.length > 120 ? l.sublist(l.length - 120) : l;
      }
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
        controller: scroll,
        group: tab,
        pinned: sections.isEmpty ? null : PillTabs(_tabs, tab, _open),
        onRefresh: _load,
        header: [
          if (err != null) Panel(child: Hint(data == null ? err! : '$err Showing the last known data.', color: C.warn, icon: Icons.cloud_off_outlined)),
          if (c != null) _Hero(c, live, onTab: _open),
          if (data == null && err == null) const Skeleton(heights: [60, 240, 180]),
          if (data != null && _version < 7)
            const Panel(accent: C.warn, child: NeedServer('Real capacity, charging curves, corrections and AI')),
        ],
      ),
    );
  }

  void _open(int i) {
    if (i == tab) return;
    setState(() => tab = i);
    // a long page scrolled down: the new tab starts at its first section
    const hero = 560.0;
    if (scroll.hasClients && scroll.offset > hero) scroll.jumpTo(hero);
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
    final daily = withoutFalseKm(_list('daily'), trips);
    final energy = asMap(a?['energy']);
    return [
      // ---- overview
      if (pair != null)
        Section('copy', 'Same battery in two entries', Icons.merge_type,
            (_) => CopyPanel(key: ValueKey('${pair.from.id}>${pair.to.id}'), from: pair.from, to: pair.to, onDone: _load)),
      Section('live', 'Live', Icons.sensors, (_) => _LiveTrace(trace)),
      Section('insights', 'Insights', Icons.auto_awesome_outlined,
          (_) => InsightsPanel(vehicle: widget.id, version: _version, findings: found),
          trailing: todo == 0 ? const Pill('OK', color: C.green) : Pill('$todo', color: found.first.level == Level.act ? C.danger : C.warn)),
      Section('location', 'Route today', Icons.route,
          (_) => _TodayMap(c, live, reports: '${asMap(data?['vehicle'])?['seen']}', version: _version),
          trailing: Text(c.gpsAt == null ? '' : ago(c.gpsAt), style: tSmall)),
      Section('week', 'Last 7 days, hour by hour', Icons.view_timeline_outlined, (_) => WeekStrip(weekBlocks(trips, sessions, DateTime.now()))),
      Section('report', 'All figures of the last report', Icons.speed_outlined, (_) => _report(c), open: false),
      Section(
          'history',
          'History',
          Icons.history,
          (_) => events.isEmpty
              ? const EmptyNote(Icons.history, 'Nothing yet.')
              : MoreList(events, (e) => EventTile(e), key: ValueKey(events.length), step: 10),
          open: false),
      // ---- driving
      Section('style', 'Driving style', Icons.speed_outlined, (_) => _Style(trips), group: 1),
      Section('calendar', 'Kilometres every day', Icons.calendar_month_outlined, (_) => KmCalendar(daily), group: 1),
      Section('hours', 'When it is driven', Icons.schedule, (_) => HourHeat(hourUse(trips)), group: 1),
      Section('trips', 'Trips', Icons.directions_car_outlined, (_) => _trips(trips), trailing: Text('${trips.length}', style: tSmall), group: 1),
      Section('daily', 'Daily use', Icons.bar_chart, (_) => _Daily(daily, dailyPercent(asMaps(a?['soc_daily']), _list('daily'), _packKwh(c))), group: 1),
      // ---- battery
      Section('pack', 'Cells now', Icons.battery_full, (_) => _Pack(c), group: 2),
      Section('capacity', 'Battery health', Icons.battery_charging_full_outlined,
          (_) => HealthPanel(car: c, analysis: a, history: _list('cal_history'), version: _version, onChanged: _load),
          trailing: c.cal.isEmpty ? null : const Pill('adjusted', color: C.blue), group: 2),
      Section('passport', 'Battery passport', Icons.verified_outlined,
          (_) => PassportPanel(vehicle: widget.id, version: _version, id: '${data?['passport'] ?? ''}', phone: c.phone, onChanged: _load),
          trailing: '${data?['passport'] ?? ''}'.isEmpty ? null : const Pill('Public', color: C.green), open: false, group: 2),
      Section('soc', 'Cells at every battery %', Icons.stacked_line_chart, (_) => SocMapPanel(vehicle: widget.id, version: _version), group: 2),
      Section('cells', 'Every cell and the BMS', Icons.grid_view_outlined, (_) => BatteryPanel(c.pack), open: false, bare: true, group: 2),
      // ---- charging
      Section('charging', 'Charging curves', Icons.ev_station_outlined,
          (_) => ChargingPanel(vehicle: widget.id, version: _version, sessions: sessions),
          trailing: Text('${sessions.length}', style: tSmall), group: 3),
      Section('places', 'Charging places', Icons.place_outlined, (_) => PlacesPanel(asMaps(a?['places']), _version), group: 3),
      // ---- energy
      Section('flow', 'Where the energy goes', Icons.account_tree_outlined, (_) => _Flow(energy), group: 4),
      Section('energy', 'Savings, brakes and CO₂', Icons.eco_outlined, (_) => _Energy(c, energy, _list('daily')), group: 4),
      Section('trend', 'Efficiency week by week', Icons.trending_down, (_) => _Trend(weeklyEfficiency(daily)), group: 4),
      // ---- control
      Section('control', 'Car control', Icons.power_settings_new,
          (_) => CarControlBox(vehicle: widget.id, version: _version, battery: c.pack, commands: commands, onChanged: onCmds), group: 5),
      Section('messages', 'Messages to the customer', Icons.chat_outlined,
          (_) => MessagesBox(vehicle: widget.id, version: _version, messages: _list('messages')), group: 5),
      Section(
          'phones',
          'Phones and app logs',
          Icons.phone_android,
          (_) => PhonesControl(
              vehicle: widget.id, version: _version, phones: _list('phones'), logs: _list('logs'), shares: _list('shares'), onCommands: onCmds, onReload: _load),
          open: false,
          bare: true,
          group: 5),
      Section('settings', 'BMS switches and settings', Icons.tune,
          (_) => RemotePanel(vehicle: widget.id, battery: c.pack, commands: commands, version: _version, onChanged: onCmds),
          open: false, bare: true, group: 5),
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

/// The car, its battery and what it does right now. The live values move without redrawing the page.
class _Hero extends StatelessWidget {
  final Car c;
  final ValueNotifier<LivePos?> live;
  final ValueChanged<int> onTab;
  const _Hero(this.c, this.live, {required this.onTab});

  @override
  Widget build(BuildContext context) => Column(children: [
        ValueListenableBuilder(
          valueListenable: live,
          builder: (context, p, _) {
            final soc = p?.soc ?? c.soc, kw = p?.kw ?? _kw(c), v = p?.v ?? n(c.status['voltage']), i = p?.i ?? n(c.status['current']);
            final into = kw != null && (p?.mode == 'Charging' || (p == null && c.charging));
            return Column(children: [
              Row(children: [
                Expanded(
                  child: Text([c.customer, c.battery].where((s) => s.isNotEmpty).join(' · '), style: tBody.copyWith(color: C.muted), overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(width: 8),
                p == null
                    ? Pill(carState(c), color: carColor(c), icon: carIcon(c))
                    : Pill('LIVE · ${p.mode.isEmpty ? 'Car on' : p.mode}', color: C.green, icon: Icons.sensors),
              ]),
              CarArt(mode: carMode(c, p), soc: soc, speed: p?.spd ?? 0, height: 200),
              const SizedBox(height: 4),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Rolling(soc, suffix: '%', style: numStyle(58, weight: FontWeight.w600, color: soc != null && soc <= 20 ? C.danger : null)),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.rangeKm == null ? 'Range not known' : '${f0(c.rangeKm!)} km range', style: tTitle),
                      Text(c.realSoc != null ? 'really ${f0(c.realSoc!)}%, the BMS is off' : (p == null ? 'reported ${ago(c.seen)}' : 'live now'),
                          style: tSmall.copyWith(color: c.realSoc != null ? C.warn : null)),
                    ]),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: p != null ? Metric('Speed', p.spd ?? 0, 'km/h') : Metric('Today', c.todayKm, 'km', decimals: 1)),
                Expanded(child: Metric(into ? 'Charging' : (kw != null && kw > 0.2 ? 'Into battery' : 'Power'), kw?.abs(), 'kW', decimals: 1, color: kw != null && kw > 0.2 ? C.green : null)),
                Expanded(child: Metric('Voltage', v, 'V', decimals: 1)),
                Expanded(child: Metric('Current', i?.abs(), 'A')),
              ]),
            ]);
          },
        ),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          RoundAction(Icons.auto_awesome, 'Ask AI', () => askAi(context, vehicle: c.id), color: C.blue),
          RoundAction(Icons.call_outlined, 'Call', c.phone.isEmpty ? null : () => launchUrl(Uri.parse('tel:${c.phone.replaceAll(' ', '')}'))),
          RoundAction(Icons.chat_outlined, 'WhatsApp',
              c.phone.isEmpty ? null : () => launchUrl(Uri.parse('https://wa.me/${ContactButtons.intl(c.phone)}'), mode: LaunchMode.externalApplication)),
          RoundAction(Icons.route, 'Routes', () => Navigator.push(context, MaterialPageRoute(builder: (_) => RoutePage(c.id, day: dayKey(DateTime.now()))))),
          RoundAction(Icons.tune, 'Control', () => onTab(5)),
        ]),
        const SizedBox(height: 12),
      ]);

  static double? _kw(Car c) {
    final v = n(c.status['voltage']), i = n(c.status['current']);
    return v == null || i == null ? null : v * i / 1000;
  }
}

/// Speed and power since the page was opened, one reading every few seconds.
class _LiveTrace extends StatefulWidget {
  final ValueNotifier<List<LivePos>> trace;
  const _LiveTrace(this.trace);
  @override
  State<_LiveTrace> createState() => _LiveTraceState();
}

class _LiveTraceState extends State<_LiveTrace> {
  int show = 0;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: widget.trace,
        builder: (context, l, _) {
          if (l.isEmpty) {
            return const EmptyNote(Icons.sensors_off, 'The car sends live values while it drives or charges and its phone is with it. They appear here by themselves.');
          }
          final (name, unit, dec, f) = <(String, String, int, double? Function(LivePos))>[
            ('Speed', 'km/h', 0, (p) => p.spd),
            ('Power', 'kW', 1, (p) => p.kw?.abs()),
            ('Current', 'A', 0, (p) => p.i?.abs()),
            ('Voltage', 'V', 1, (p) => p.v),
          ][show];
          final pts = [
            for (final p in l)
              if (f(p) != null) (p.t ?? p.fetched.millisecondsSinceEpoch.toDouble(), f(p)!)
          ];
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, children: [
              for (final (i, s) in ['Speed', 'Power', 'Current', 'Voltage'].indexed) ChoiceChip(label: Text(s), selected: show == i, onSelected: (_) => setState(() => show = i)),
            ]),
            const SizedBox(height: 10),
            if (pts.length < 2)
              Text('First reading ${f1(pts.isEmpty ? 0 : pts.first.$2)} $unit. The line starts with the next one.', style: tSmall)
            else
              TimeChart([ChartLine(name, kLineA, [pts])], unit: unit, decimals: dec, minY: show == 3 ? null : 0, height: 140),
          ]);
        },
      );
}

/// How the car is driven: a score, and what it is made of.
class _Style extends StatelessWidget {
  final List<Map<String, dynamic>> trips;
  const _Style(this.trips);
  @override
  Widget build(BuildContext context) {
    final d = driving(trips);
    if (d == null) return const EmptyNote(Icons.speed_outlined, 'Needs at least 10 km of trips.');
    double top(String k) => trips.fold(0, (a, t) => (n(t[k]) ?? 0) > a ? n(t[k])! : a);
    final brake = trips.fold<double>(0, (a, t) => a + (n(asMap(t['clean'])?['brake_wh']) ?? 0));
    final word = d.score >= 85 ? 'Gentle' : (d.score >= 65 ? 'Normal' : 'Hard');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        GaugeRing(
          value: d.score / 100,
          size: 112,
          color: d.score >= 65 ? null : C.warn,
          child: Column(mainAxisSize: MainAxisSize.min, children: [Text('${d.score}', style: numStyle(32, weight: FontWeight.w700)), Text(word, style: tSmall)]),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: StatGrid([
            Stat('Hard moments', f1(d.hardPer10), 'per 10 km', size: 20),
            Stat('Top speed', f0(trips.fold<double>(0, (a, t) { final v = n(asMap(t['clean'])?['max_spd']) ?? n(t['max_spd']) ?? 0; return v > a && v < 150 ? v : a; })), 'km/h', size: 20),
            Stat('Peak power', f1(top('max_kw')), 'kW', size: 20),
            Stat('Peak current', f0(top('max_a')), 'A', size: 20),
          ], cols: 2),
        ),
      ]),
      Hint('From the last ${trips.length} trips, ${f0(d.km)} km. Hard braking, hard accelerating and driving above 80 km/h lower the score.'
          '${brake > 100 ? ' ${f1(brake / 1000)} kWh went into the brakes.' : ''}'),
    ]);
  }
}

/// Cells of the last report as towers, with the ones to look at.
class _Pack extends StatelessWidget {
  final Car c;
  const _Pack(this.c);
  @override
  Widget build(BuildContext context) {
    final b = c.pack;
    final v = [for (final x in (b?['cells'] is List ? b!['cells'] as List : const [])) if ((n(x) ?? 0) > 1) n(x)!];
    if (v.length < 2) return const EmptyNote(Icons.battery_unknown_outlined, 'No cell voltages in the last report.');
    var lo = 0, hi = 0;
    for (var i = 1; i < v.length; i++) {
      if (v[i] < v[lo]) lo = i;
      if (v[i] > v[hi]) hi = i;
    }
    final mv = (v[hi] - v[lo]) * 1000;
    final temps = [for (final x in (b?['temps'] is List ? b!['temps'] as List : const [])) if (n(x) != null) n(x)!];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Rolling(mv, style: numStyle(34, weight: FontWeight.w700, color: mv > 50 ? C.danger : (mv > 20 ? C.warn : C.green))),
        const SizedBox(width: 5),
        Text('mV between the highest and the lowest cell', style: tSmall),
      ]),
      const SizedBox(height: 12),
      CellTower(v),
      const SizedBox(height: 14),
      StatGrid([
        Stat('Cell ${hi + 1}, highest', f3(v[hi]), 'V', size: 18, color: const Color(0xFFE0A020)),
        Stat('Cell ${lo + 1}, lowest', f3(v[lo]), 'V', size: 18, color: const Color(0xFF35B6EA)),
        Stat('Average', f3(v.reduce((a, b) => a + b) / v.length), 'V', size: 18),
        if (temps.isNotEmpty) Stat('Battery', f1(temps.reduce((a, b) => a > b ? a : b)), '°C', size: 18),
        if (n(b?['mos']) != null) Stat('BMS', f1(n(b!['mos'])!), '°C', size: 18),
        if (n(b?['remain_ah']) != null) Stat('Left', f0(n(b!['remain_ah'])!), 'Ah', size: 18),
      ]),
      Hint('Read ${ago(asTime(b?['t']))}. The dashed line is the average. ${mv <= 20 ? 'This pack is well balanced.' : 'A slow, full charge with the balancer on brings the cells together.'}'),
    ]);
  }
}

/// Where the electricity from the socket went.
class _Flow extends StatelessWidget {
  final Map<String, dynamic>? e;
  const _Flow(this.e);
  @override
  Widget build(BuildContext context) {
    final f = energyFlow(e);
    if (f == null) return const EmptyNote(Icons.account_tree_outlined, 'Not enough driving recorded yet.');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Rolling(f.grid, style: numStyle(34, weight: FontWeight.w700)),
        const SizedBox(width: 5),
        Expanded(child: Text('kWh from the socket in ${f0(n(e?['days']) ?? 0)} days', style: tSmall)),
      ]),
      const SizedBox(height: 14),
      SplitBar([
        (label: 'Moving the car', value: f.driving, color: const Color(0xFF0099D6), text: '${f1(f.driving)} kWh'),
        (label: 'Lost in the brakes', value: f.brakes, color: const Color(0xFFC98500), text: '${f1(f.brakes)} kWh'),
        (label: 'Lost in the charger', value: f.charger, color: const Color(0xFF7A8A95), text: '${f1(f.charger)} kWh'),
      ]),
      if (f.regen > 0.05) Hint('${f1(f.regen)} kWh came back by regenerative braking and were used again.', icon: Icons.recycling, color: C.green),
      const Hint('Braking is estimated from GPS speed and the weight of the car, hills not counted. The charger is taken as 92% efficient.'),
    ]);
  }
}

class _Trend extends StatelessWidget {
  final List<({DateTime week, double whKm, double km})> weeks;
  const _Trend(this.weeks);
  @override
  Widget build(BuildContext context) {
    if (weeks.length < 2) return const EmptyNote(Icons.show_chart, 'Needs two weeks with at least 10 km.');
    final first = weeks.first.whKm, last = weeks.last.whKm, d = (last - first) / first * 100;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      barChart([for (final w in weeks) w.whKm], [for (final w in weeks) dayLabel(w.week)], color: C.blue, height: 160),
      const SizedBox(height: 8),
      Text(
          d.abs() < 3
              ? 'Steady at about ${f0(last)} Wh/km.'
              : '${f0(last)} Wh/km last week, ${f0(d.abs())}% ${d < 0 ? 'less' : 'more'} than in the first week shown.',
          style: tBody),
      const Hint('Lower is better. More than before can mean low tyres, a dragging brake, more load or more traffic.'),
    ]);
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
                child: ChoiceChip(label: Text('$d d'), selected: days == d, onSelected: (_) => setState(() => days = d))),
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
