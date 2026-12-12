import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../app_state.dart';
import '../../cloud/cloud_car.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../logic/engine.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

class TripsScreen extends StatefulWidget {
  const TripsScreen({super.key});
  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  int days = 30;

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: Listenable.merge([a.engine, a.cloud]),
      builder: (context, _) {
        final e = a.engine;
        final s = e.summarize(days);
        // trips the car's other phones recorded (not on this phone), newest first with the own ones
        final own = {for (final t in e.trips) ((t['start_t'] as num?) ?? 0).toInt() ~/ 60000};
        final others = [
          for (final t in a.cloud.otherTrips)
            if (!own.contains(((t['start'] as num?) ?? 0).toInt() ~/ 60000)) CloudCar.asLocalTrip(t)
        ];
        final all = [...e.trips, ...others]
          ..sort((x, y) => ((y['start_t'] as num?) ?? 0).compareTo((x['start_t'] as num?) ?? 0));
        final otherKm = others.fold<double>(0, (k, t) => k + ((t['km'] as num?) ?? 0).toDouble());
        final today = DateTime.now();
        final last14 = List.generate(14, (i) => DateTime(today.year, today.month, today.day).subtract(Duration(days: 13 - i)));
        final byDay = {for (final r in e.daily) r['day'] as String: r};
        final km14 = [for (final d in last14) ((byDay[dayKey(d)]?['km'] as num?) ?? 0).toDouble()];
        final binVals = [for (var b = 0; b < 5; b++) e.binWhKm(b) ?? 0.0];
        final pay = e.paybackMonths;
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
          Row(children: [
            const Text('Trips & usage', style: tHeader),
            const Spacer(),
            for (final d in const [7, 30, 365])
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(
                  label: Text(d == 365 ? '1 yr' : '$d d'),
                  selected: days == d,
                  onSelected: (_) => setState(() => days = d),
                  selectedColor: C.green.withValues(alpha: 0.2),
                  side: const BorderSide(color: C.line),
                  labelStyle: TextStyle(fontFamily: kFont, color: days == d ? C.green : C.muted, fontWeight: FontWeight.w600),
                  showCheckmark: false,
                ),
              ),
          ]),
          const SizedBox(height: 12),
          Box(
            title: days == 365 ? 'Last 12 months' : 'Last $days days',
            child: StatGrid([
              Stat('Driven', thousands(s.km), 'km', color: C.blue),
              Stat('Energy', f1(s.kwh), 'kWh'),
              Stat('Average', s.km > 0.5 ? f0(s.whPerKm) : '—', 'Wh/km'),
              Stat('Electricity', rs(s.cost), ''),
              Stat('Saved', s.km >= 0.5 ? rs(s.saved) : '—', '', color: C.green),
              Stat('CO₂ avoided', s.km >= 0.5 ? f0(s.co2SavedKg) : '—', 'kg', color: C.teal),
              Stat('Trips', '${s.trips}', ''),
              Stat('Driving', f1(s.driveS / 3600), 'h'),
              Stat('Cost', s.km > 0.5 ? f2(s.rsPerKm) : '—', 'Rs/km'),
            ]),
          ),
          Box(title: 'Daily distance · 14 days (km)', child: barChart(km14, [for (final d in last14) dowLabel(d).substring(0, 2)], color: C.blue)),
          Box(
            title: 'Consumption by speed (Wh/km)',
            child: Column(children: [
              barChart(binVals, Engine.binLabels, color: C.green),
              const Hint('Each bar is your real average at that speed. Lower is better.'),
            ]),
          ),
          if (pay != null)
            Box(
              title: 'Conversion payback',
              accent: C.green,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('≈ ${f1(pay)} months', style: numStyle(30, color: C.green, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('Conversion ${rs(a.cfg.conversionCost)} paid back by fuel savings at your current driving.', style: tSmall),
              ]),
            ),
          Box(
            title: 'All trips',
            child: all.isEmpty
                ? const EmptyNote(Icons.route_outlined, 'No trips yet. They are recorded automatically.')
                : Column(children: [
                    if (others.isNotEmpty)
                      Hint('${others.length} trip${others.length == 1 ? '' : 's'} (${f1(otherKm)} km) were recorded by '
                          'the car\'s other phone${others.length == 1 ? '' : 's'}. The totals above count this phone only.',
                          icon: Icons.cloud_outlined),
                    for (final t in all.take(80)) _TripRow(t),
                  ]),
          ),
        ]);
      },
    );
  }
}

class _TripRow extends StatelessWidget {
  final Map<String, Object?> t;
  const _TripRow(this.t);

  @override
  Widget build(BuildContext context) {
    final start = DateTime.fromMillisecondsSinceEpoch(t['start_t'] as int);
    final end = DateTime.fromMillisecondsSinceEpoch(t['end_t'] as int);
    final km = (t['km'] as num).toDouble(), wh = (t['wh'] as num).toDouble();
    final score = t['score'] as int?;
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TripDetailPage(trip: t))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: C.blue.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.route, color: C.blue, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(dateTimeLabel(start), style: tBody.copyWith(fontWeight: FontWeight.w600)),
              Text('${dur(end.difference(start))} · SOC ${t['soc_start'] ?? '—'}→${t['soc_end'] ?? '—'}%', style: tSmall),
              if (t['remote'] == true)
                Text('by ${'${t['via']}'.isEmpty ? 'another phone' : t['via']}', style: tSmall.copyWith(color: C.blue)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${f1(km)} km', style: numStyle(16)),
            Text(km > 0.2 ? '${f0(wh / km)} Wh/km' : '—', style: tSmall),
          ]),
          if (score != null) ...[
            const SizedBox(width: 10),
            Container(
              width: 34,
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                  color: (score >= 80 ? C.green : (score >= 60 ? C.warn : C.danger)).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8)),
              child: Text('$score',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontFamily: kFont,
                      fontWeight: FontWeight.w700,
                      color: score >= 80 ? C.green : (score >= 60 ? C.warn : C.danger))),
            ),
          ],
        ]),
      ),
    );
  }
}

/// One trip on a map with its numbers and charts. `live` shows the current trip.
class TripDetailPage extends StatefulWidget {
  final Map<String, Object?>? trip;
  final bool live;
  const TripDetailPage({super.key, this.trip, this.live = false});

  @override
  State<TripDetailPage> createState() => _TripDetailPageState();
}

class _TripDetailPageState extends State<TripDetailPage> {
  List<LatLng> pts = [];
  List<FlSpot> speed = [], power = [];
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    if (!widget.live) _load();
  }

  Future<void> _load() async {
    final t = widget.trip!;
    if (t['remote'] == true) {
      // recorded by the car's other phone: the route comes from the EcoSafar cloud
      final t0 = (t['start_t'] as num).toInt();
      try {
        final p = await AppState.I.uploader.cloudTrack(t0, (t['end_t'] as num).toInt());
        if (!mounted) return;
        setState(() {
          pts = [for (final x in p) LatLng(x[1], x[2])];
          speed = [for (final x in p) FlSpot((x[0] - t0) / 60000, x[3])];
          loaded = true;
        });
      } catch (_) {
        if (mounted) setState(() => loaded = true);
      }
      return;
    }
    final id = (t['id'] as num?)?.toInt() ?? 0;
    if (id < 0) {
      // a demo trip: its route is kept in memory only
      final track = AppState.I.engine.demoTracks[id] ?? const [];
      setState(() {
        pts = [for (final p in track) LatLng(p[0], p[1])];
        loaded = true;
      });
      return;
    }
    final db = AppState.I.db;
    final g = await db.query('gps', where: 'trip = ?', whereArgs: [t['id']], orderBy: 't', limit: 20000);
    final s = await db.query('samples',
        where: 't >= ? AND t <= ?', whereArgs: [t['start_t'], t['end_t']], orderBy: 't', limit: 5000);
    final t0 = t['start_t'] as int;
    setState(() {
      pts = [for (final r in g) LatLng((r['lat'] as num).toDouble(), (r['lon'] as num).toDouble())];
      speed = [for (final r in g) FlSpot(((r['t'] as int) - t0) / 60000, ((r['spd'] as num?) ?? 0).toDouble())];
      power = [
        for (final r in s)
          FlSpot(((r['t'] as int) - t0) / 60000, -((r['v'] as num).toDouble() * (r['i'] as num).toDouble()) / 1000)
      ];
      loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final e = AppState.I.engine;
    return Scaffold(
      appBar: AppBar(title: Text(widget.live ? 'Trip in progress' : 'Trip')),
      body: ListenableBuilder(
        listenable: e,
        builder: (context, _) {
          final points = widget.live ? [for (final p in e.liveTrack) LatLng(p[0], p[1])] : pts;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 300,
                child: points.length < 2
                    ? Container(
                        color: C.card,
                        child: Center(
                          child: Text(!widget.live && !loaded ? 'Loading…' : 'No GPS route recorded for this trip',
                              style: tSmall),
                        ),
                      )
                    : _RouteMap(points: points),
              ),
            ),
            const SizedBox(height: 12),
            widget.live ? _liveStats(e) : _stats(widget.trip!),
            if (!widget.live && speed.length > 1)
              Box(
                title: 'Speed (km/h)',
                child: lineChart([speed], colors: const [C.blue], bottom: (v) => '${v.round()}m', bottomInterval: _interval(speed)),
              ),
            if (!widget.live && power.length > 1)
              Box(
                title: 'Power from battery (kW)',
                child: lineChart([power], colors: const [C.green], bottom: (v) => '${v.round()}m', bottomInterval: _interval(power)),
              ),
          ]);
        },
      ),
    );
  }

  double _interval(List<FlSpot> s) => math.max(1, (s.last.x / 5).ceilToDouble());

  Widget _liveStats(Engine e) {
    final w = e.tripWhKm, k = e.tripKmAh;
    return Box(
      child: StatGrid([
        Stat('Distance', f1(e.tripKm), 'km', color: C.blue),
        Stat('Time', dur(e.tripDuration), ''),
        Stat('Top speed', f0(e.tripMaxSpd), 'km/h'),
        Stat('Used', f2(e.tripNetWh / 1000), 'kWh'),
        Stat('Wh/km', w == null ? '—' : f0(w), ''),
        Stat('km per Ah', k == null ? '—' : f2(k), ''),
        Stat('Regen', f2(e.tripRegenWh / 1000), 'kWh', color: C.green),
        Stat('Peak power', f1(e.tripMaxKw), 'kW'),
        Stat('Peak current', f0(e.tripMaxA), 'A'),
      ]),
    );
  }

  Widget _stats(Map<String, Object?> t) {
    double n(String k) => ((t[k] as num?) ?? 0).toDouble();
    final km = n('km'), wh = n('wh'), ah = n('ah');
    final start = DateTime.fromMillisecondsSinceEpoch(t['start_t'] as int);
    final end = DateTime.fromMillisecondsSinceEpoch(t['end_t'] as int);
    final score = t['score'] as int?;
    final cfg = AppState.I.cfg;
    final cost = wh / 1000 / cfg.chargerEff * cfg.kwhPrice;
    final petrol = cfg.petrolKmL > 0 ? km / cfg.petrolKmL * cfg.petrolPrice : 0;
    return Column(children: [
      Box(
        title: '${dateTimeLabel(start)} – ${hm(end)}',
        trailing: score == null ? null : Pill('Efficiency $score/100', color: score >= 80 ? C.green : C.warn),
        child: StatGrid([
          Stat('Distance', f1(km), 'km', color: C.blue),
          Stat('Time', dur(end.difference(start)), ''),
          Stat('Moving', dur(Duration(seconds: n('move_s').round())), ''),
          Stat('Average', f0(n('avg_spd')), 'km/h'),
          Stat('Top speed', f0(n('max_spd')), 'km/h'),
          Stat('Energy', f2(wh / 1000), 'kWh'),
          Stat('Wh/km', km > 0.2 ? f0(wh / km) : '—', ''),
          Stat('km per Ah', ah > 0.05 ? f2(km / ah) : '—', ''),
          Stat('Regen', f2(n('regen_wh') / 1000), 'kWh', color: C.green),
          Stat('Peak power', f1(n('max_kw')), 'kW'),
          Stat('Peak current', f0(n('max_a')), 'A'),
          Stat('Max battery', n('max_temp') > 0 ? f0(n('max_temp')) : '—', '°C'),
          Stat('SOC', '${t['soc_start']}→${t['soc_end']}', '%'),
          Stat('Hard starts', '${t['harsh'] ?? 0}', ''),
          Stat('Cost', rs(cost), ''),
        ]),
      ),
      Box(
        child: KV('Petrol Mehran would have cost', '${rs(petrol)} (saved ${rs(petrol - cost)})', color: C.green),
      ),
    ]);
  }
}

class _RouteMap extends StatelessWidget {
  final List<LatLng> points;
  const _RouteMap({required this.points});

  @override
  Widget build(BuildContext context) {
    Widget dot(Color c) => Container(
          decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5)),
        );
    return FlutterMap(
      options: MapOptions(
        backgroundColor: C.bg2,
        initialCameraFit: CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(points),
          padding: const EdgeInsets.all(36),
          maxZoom: 16,
        ),
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'pk.ecosafar.ecosafar_drive',
          tileBuilder: darkModeTileBuilder,
        ),
        PolylineLayer(polylines: [
          Polyline(points: points, strokeWidth: 8, color: C.blue.withValues(alpha: 0.25)),
          Polyline(points: points, strokeWidth: 4, color: C.blue),
        ]),
        MarkerLayer(markers: [
          Marker(point: points.first, width: 18, height: 18, child: dot(C.green)),
          Marker(point: points.last, width: 18, height: 18, child: dot(C.danger)),
        ]),
        const SimpleAttributionWidget(source: Text('OpenStreetMap contributors')),
      ],
    );
  }
}
