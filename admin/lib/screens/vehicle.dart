import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets/charts.dart';
import '../ui/widgets/kit.dart';
import '../widgets/car_bits.dart';
import '../widgets/maps.dart';
import 'battery_panel.dart';
import 'control_panel.dart';

/// Everything about one car: live status, location, daily use, trips, charging, history.
class VehiclePage extends StatefulWidget {
  final String id;
  const VehiclePage(this.id, {super.key});
  @override
  State<VehiclePage> createState() => _VehiclePageState();
}

class _VehiclePageState extends State<VehiclePage> {
  Map<String, dynamic>? data;
  String? err;
  bool loading = false;
  List<Map<String, dynamic>>? cmds;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final d = await Api.I.vehicle(widget.id);
      debugPrint('ADMIN: vehicle ${widget.id} trips=${(d['trips'] as List?)?.length} days=${(d['daily'] as List?)?.length}');
      setState(() {
        data = d;
        cmds = null;
        err = null;
      });
    } catch (e) {
      setState(() => err = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  int get _version => n(data?['version'])?.toInt() ?? 4;

  List<Map<String, dynamic>> _list(String k) =>
      [for (final x in (data?[k] as List? ?? [])) (x as Map).cast<String, dynamic>()];

  @override
  Widget build(BuildContext context) {
    final v = data?['vehicle'];
    final car = v is Map ? Car.from(v.cast<String, dynamic>()) : null;
    return Scaffold(
      appBar: AppBar(title: Text(widget.id), actions: [
        IconButton(onPressed: loading ? null : _load, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
      ]),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
          if (err != null) Box(child: Hint(err!, color: C.warn, icon: Icons.cloud_off_outlined)),
          if (data == null && err == null)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (car != null) ...[
            _customer(car),
            LiveCarBox(vehicle: widget.id, version: _version),
            CarControlBox(
              vehicle: widget.id,
              version: _version,
              battery: car.pack,
              commands: cmds ?? _list('commands'),
              onChanged: (l) => setState(() => cmds = l),
            ),
            _status(car),
            _location(car),
            MessagesBox(vehicle: widget.id, version: _version, messages: _list('messages')),
            BatteryPanel(car.pack),
            RemotePanel(
              vehicle: widget.id,
              battery: car.pack,
              commands: cmds ?? _list('commands'),
              version: _version,
              onChanged: (l) => setState(() => cmds = l),
            ),
            if (data?['phones'] is List)
              PhonesControl(
                vehicle: widget.id,
                version: _version,
                phones: _list('phones'),
                logs: _list('logs'),
                onCommands: (l) => setState(() => cmds = l),
                onReload: _load,
              ),
          ],
          if (data != null) ...[
            _daily(),
            _trips(),
            _charges(),
            _events(),
          ],
        ]),
      ),
    );
  }

  Widget _customer(Car c) => Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(c.customer.isEmpty ? 'Customer' : c.customer, style: tTitle)),
            Pill(carState(c), color: carColor(c), icon: carIcon(c)),
          ]),
          const SizedBox(height: 4),
          Text([c.model, c.battery].where((s) => s.isNotEmpty).join(' · '), style: tSmall),
          if (c.phone.isNotEmpty) Text(c.phone, style: tSmall),
          const SizedBox(height: 12),
          ContactButtons(c.phone),
        ]),
      );

  Widget _status(Car c) {
    final s = c.status;
    String v(String k, int dp) => n(s[k]) == null ? '—' : n(s[k])!.toStringAsFixed(dp);
    return Box(
      title: 'Last report',
      trailing: Text(c.seen == null ? '' : ago(c.seen), style: tSmall),
      child: Column(children: [
        StatGrid([
          Stat('Battery', v('soc', 0), '%', color: (c.soc ?? 100) <= 20 ? C.danger : C.green),
          Stat('Range', v('range_km', 0), 'km', color: C.green),
          Stat('Today', v('today_km', 1), 'km', color: C.blue),
          Stat('Voltage', v('voltage', 1), 'V'),
          Stat('Current', v('current', 1), 'A'),
          Stat('Odometer', n(s['odo_km']) == null ? '—' : thousands(n(s['odo_km'])!), 'km'),
          Stat('Cell spread', v('delta_mv', 0), 'mV'),
          Stat('Battery temp', v('batt_temp', 1), '°C'),
          Stat('BMS temp', v('mos_temp', 1), '°C'),
          Stat('Health', v('soh', 0), '%'),
          Stat('Capacity', v('capacity_ah', 0), 'Ah'),
          Stat('Cycles', v('cycles', 0), ''),
          Stat('Average', v('wh_km', 0), 'Wh/km'),
          Stat('km per Ah', v('km_ah', 2), ''),
          Stat('Pack resistance', v('ir_mohm', 1), 'mΩ'),
        ]),
        if (c.alarms.isNotEmpty) ...[
          const SizedBox(height: 8),
          AlertBanner('BMS alarm', c.alarms, 2),
        ],
        if (c.phoneIssues.isNotEmpty && c.phoneIssues != 'All phone settings OK') ...[
          const SizedBox(height: 8),
          Hint('Customer\'s phone needs: ${c.phoneIssues}', color: C.warn, icon: Icons.phone_android),
        ],
        if (c.gpsProblem.isNotEmpty) Hint('Location: ${c.gpsProblem}', color: C.warn, icon: Icons.location_off_outlined),
        const SizedBox(height: 6),
        KV('BMS link', c.bms.isEmpty ? '—' : c.bms),
        KV('Customer\'s phone', [c.phoneModel, if (c.app.isNotEmpty) 'app ${c.app}'].where((x) => x.isNotEmpty).join(' · ')),
      ]),
    );
  }

  Widget _location(Car c) {
    if (!c.hasLocation) {
      return const Box(title: 'Location', child: EmptyNote(Icons.location_off_outlined, 'No GPS location received yet.'));
    }
    final p = LatLng(c.lat!, c.lon!);
    return Box(
      title: 'Location',
      trailing: Text(c.gpsAt == null ? '' : ago(c.gpsAt), style: tSmall),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 210,
            child: FlutterMap(
              options: MapOptions(initialCenter: p, initialZoom: 14.5, backgroundColor: C.bg2),
              children: [
                darkTiles(),
                MarkerLayer(markers: [Marker(point: p, width: 22, height: 22, child: dot(carColor(c), border: 3))]),
                attribution,
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => RoutePage(widget.id, day: dayKey(DateTime.now())))),
              icon: const Icon(Icons.route, size: 18),
              label: const Text('Today\'s route'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse('https://maps.google.com/?q=${c.lat},${c.lon}'),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.place_outlined, size: 18),
              label: const Text('Google Maps'),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _daily() {
    final rows = _list('daily');
    final byDay = {for (final r in rows) '${r['day']}': r};
    final now = DateTime.now();
    final days = [for (var i = 13; i >= 0; i--) now.subtract(Duration(days: i))];
    final km = [for (final d in days) n(byDay[dayKey(d)]?['km']) ?? 0.0];
    final month = rows.where((r) => '${r['day']}'.compareTo(dayKey(now.subtract(const Duration(days: 29)))) >= 0);
    final mKm = month.fold<double>(0, (a, r) => a + (n(r['km']) ?? 0));
    final mKwh = month.fold<double>(0, (a, r) => a + (n(r['kwh_out']) ?? 0));
    final mTrips = month.fold<double>(0, (a, r) => a + (n(r['trips']) ?? 0));
    return Box(
      title: 'Daily distance · 14 days (km)',
      child: Column(children: [
        barChart(km, [for (final d in days) dowLabel(d)], color: C.blue),
        const SizedBox(height: 10),
        StatGrid([
          Stat('30 days', f0(mKm), 'km', color: C.blue),
          Stat('Energy', f1(mKwh), 'kWh'),
          Stat('Average', mKm > 1 ? f0(mKwh * 1000 / mKm) : '—', 'Wh/km'),
          Stat('Trips', f0(mTrips), ''),
        ], cols: 4),
      ]),
    );
  }

  Widget _trips() {
    final trips = _list('trips');
    return Box(
      title: 'Trips',
      trailing: Text('${trips.length}', style: tSmall),
      child: trips.isEmpty
          ? const EmptyNote(Icons.route, 'No trips received yet.')
          : Column(children: [
              for (final t in trips.take(40))
                MergeSemantics(
                  child: InkWell(
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RoutePage(widget.id, trip: t))),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(children: [
                        const Icon(Icons.route, color: C.blue, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_when(t['start']), style: tBody),
                            Text(
                                '${_mins(t)} · SOC ${t['soc_start'] ?? '—'}→${t['soc_end'] ?? '—'}% · top ${f0(n(t['max_spd']) ?? 0)} km/h',
                                style: tSmall),
                          ]),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text('${f1(n(t['km']) ?? 0)} km', style: numStyle(16)),
                          Text(_whkm(t), style: tSmall),
                        ]),
                      ]),
                    ),
                  ),
                ),
            ]),
    );
  }

  Widget _charges() {
    final ch = _list('charges');
    return Box(
      title: 'Charging',
      trailing: Text('${ch.length}', style: tSmall),
      child: ch.isEmpty
          ? const EmptyNote(Icons.ev_station_outlined, 'No charging sessions received yet.')
          : Column(children: [
              for (final c in ch.take(15))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(children: [
                    Icon(Icons.ev_station, color: (n(c['full']) ?? 0) > 0 ? C.green : C.teal, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_when(c['start']), style: tBody),
                        Text('${_mins(c)} · SOC ${c['soc_start'] ?? '—'}→${c['soc_end'] ?? '—'}% · max ${f0(n(c['max_a']) ?? 0)} A',
                            style: tSmall),
                      ]),
                    ),
                    Text('${f1((n(c['wh']) ?? 0) / 1000)} kWh', style: numStyle(16)),
                  ]),
                ),
            ]),
    );
  }

  Widget _events() {
    final ev = _list('events');
    return Box(
      title: 'History',
      child: ev.isEmpty
          ? const EmptyNote(Icons.history, 'Nothing yet.')
          : Column(children: [for (final e in ev.take(60)) EventTile(e)]),
    );
  }

  static String _when(Object? ms) {
    final t = n(ms);
    return t == null ? '—' : dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(t.toInt()));
  }

  static String _mins(Map<String, dynamic> x) {
    final s = n(x['start']), e = n(x['end']);
    if (s == null || e == null) return '—';
    return dur(Duration(milliseconds: (e - s).toInt()));
  }

  static String _whkm(Map<String, dynamic> t) {
    final km = n(t['km']) ?? 0, wh = n(t['wh']) ?? 0;
    return km > 0.2 && wh > 0 ? '${f0(wh / km)} Wh/km' : '';
  }
}

/// A trip's route, or everything driven on one day.
class RoutePage extends StatefulWidget {
  final String id;
  final Map<String, dynamic>? trip;
  final String? day;
  const RoutePage(this.id, {super.key, this.trip, this.day});
  @override
  State<RoutePage> createState() => _RoutePageState();
}

class _RoutePageState extends State<RoutePage> {
  List<List<double>>? pts;
  String? err;

  @override
  void initState() {
    super.initState();
    Api.I.track(widget.id, trip: widget.trip, day: widget.day).then((p) {
      debugPrint('ADMIN: route ${p.length} points');
      if (mounted) setState(() => pts = p);
    }).catchError((Object e) {
      if (mounted) setState(() => err = e.toString());
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.trip;
    final p = pts;
    final line = p == null ? <LatLng>[] : [for (final x in p) LatLng(x[1], x[2])];
    var km = 0.0, top = 0.0;
    const d = Distance();
    for (var i = 1; i < line.length; i++) {
      km += d.as(LengthUnit.Meter, line[i - 1], line[i]) / 1000;
    }
    for (final x in p ?? const <List<double>>[]) {
      if (x[3] > top) top = x[3];
    }
    return Scaffold(
      appBar: AppBar(title: Text(t != null ? 'Trip · ${widget.id}' : 'Route on ${widget.day} · ${widget.id}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: 360,
            child: err != null
                ? Center(child: Hint(err!, color: C.warn))
                : (p == null ? const Center(child: CircularProgressIndicator()) : RouteMap(line)),
          ),
        ),
        const SizedBox(height: 12),
        if (t != null)
          Box(
            child: StatGrid([
              Stat('Distance', f1(n(t['km']) ?? 0), 'km', color: C.blue),
              Stat('Time', _VehiclePageState._mins(t), ''),
              Stat('Energy', f2((n(t['wh']) ?? 0) / 1000), 'kWh'),
              Stat('Average', _VehiclePageState._whkm(t).replaceAll(' Wh/km', '').ifEmpty('—'), 'Wh/km'),
              Stat('Top speed', f0(n(t['max_spd']) ?? 0), 'km/h'),
              Stat('Avg speed', f0(n(t['avg_spd']) ?? 0), 'km/h'),
              Stat('SOC', '${t['soc_start'] ?? '—'}→${t['soc_end'] ?? '—'}', '%'),
              Stat('Peak power', f1(n(t['max_kw']) ?? 0), 'kW'),
              Stat('Hard accel.', f0(n(t['harsh']) ?? 0), ''),
            ]),
          )
        else if (p != null)
          Box(
            child: StatGrid([
              Stat('GPS distance', f1(km), 'km', color: C.blue),
              Stat('Points', '${p.length}', ''),
              Stat('Top speed', f0(top), 'km/h'),
            ]),
          ),
        if (t != null) Box(child: KV('Started', _VehiclePageState._when(t['start']))),
      ]),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
