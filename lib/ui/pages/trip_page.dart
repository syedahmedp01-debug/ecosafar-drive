import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/format.dart';
import '../../logic/battery_analysis.dart';
import '../../logic/engine.dart';
import '../../logic/track.dart';
import '../drive/design.dart';
import '../drive/plots.dart';
import '../drive/route.dart';

/// One trip: the route coloured by speed, the curves under it (a finger on a curve shows the place
/// on the map), and where its energy went.
class TripPage extends StatefulWidget {
  final Map<String, Object?> trip;
  const TripPage(this.trip, {super.key});
  @override
  State<TripPage> createState() => _TripPageState();
}

class _TripPageState extends State<TripPage> {
  final cursor = ValueNotifier<double?>(null);
  CleanTrack? track;
  List<Smp> samples = const [];
  bool loaded = false;

  Map<String, Object?> get t => widget.trip;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    cursor.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final a = AppState.I, from = (t['start_t'] as num).toInt(), to = (t['end_t'] as num).toInt();
    try {
      if (t['remote'] == true) {
        // recorded by the car's other phone: the route comes from EcoSafar's cloud
        final p = await a.uploader.cloudTrack(from, to);
        track = cleanTrack([for (final x in p) TrackPoint(x[0].toInt(), x[1], x[2], x[3])]);
      } else {
        final r = await Future.wait([a.engine.cleanTrackOf(t), a.engine.samplesBetween(from, to)]);
        track = r[0] as CleanTrack;
        samples = r[1] as List<Smp>;
      }
    } catch (_) {}
    if (mounted) setState(() => loaded = true);
  }

  double n(String k) => ((t[k] as num?) ?? 0).toDouble();

  String _soc(DateTime a, DateTime b) {
    final e = AppState.I.engine, x = t['soc_start'], y = t['soc_end'];
    if (x is! num || y is! num) return '—';
    return '${e.realSocAt(x, a.millisecondsSinceEpoch)} to ${e.realSocAt(y, b.millisecondsSinceEpoch)}';
  }

  Set<int> _gaps(List<Smp> s) => {for (var i = 1; i < s.length; i++) if (s[i].t - s[i - 1].t > 90000) i};

  @override
  Widget build(BuildContext context) {
    final start = DateTime.fromMillisecondsSinceEpoch((t['start_t'] as num).toInt());
    final end = DateTime.fromMillisecondsSinceEpoch((t['end_t'] as num).toInt());
    final cfg = AppState.I.cfg;
    final km = Engine.kmOf(t), wh = n('wh'), ghost = t['ghost'] == 1;
    final cost = wh / 1000 / cfg.chargerEff * cfg.kwhPrice, petrol = cfg.petrolKmL > 0 ? km / cfg.petrolKmL * cfg.petrolPrice : 0.0;
    final c = track;
    final pts = c?.points ?? const <TrackPoint>[];
    final st = c == null || pts.length < 2 ? null : trackStats(c);
    final x0 = start.millisecondsSinceEpoch.toDouble(), x1 = end.millisecondsSinceEpoch.toDouble();
    return SubPage(title: '${dateTimeLabel(start)}–${hm(end)}', children: [
      if (!loaded)
        const SizedBox(height: 320, child: Center(child: CircularProgressIndicator()))
      else if (c != null)
        RouteMap(c, cursor: cursor),
      const SizedBox(height: 12),
      if (ghost)
        const Panel(
            child: Blank(Icons.gps_off, 'Not counted: the GPS reported this distance, but the battery gave no energy for it. The car did not drive.')),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Figs([
            Fig('Distance', f1(ghost ? n('km') : km), unit: 'km', size: 27),
            Fig('Energy', f2(wh / 1000), unit: 'kWh', size: 27),
            Fig('Average use', km > 0.2 && wh > 0 ? f0(wh / km) : '—', unit: 'Wh/km', size: 27),
          ]),
          const SizedBox(height: 18),
          Figs([
            Fig('Time', dur(end.difference(start)), size: 18),
            Fig('Driving', n('move_s') > 0 ? dur(Duration(seconds: n('move_s').round())) : '—', size: 18),
            Fig('Average speed', f0(n('avg_spd')), unit: 'km/h', size: 18),
            Fig('Battery', _soc(start, end), unit: '%', size: 18),
            Fig('Top speed', f0(n('max_spd')), unit: 'km/h', size: 18),
            Fig('Peak power', f0(n('max_kw')), unit: 'kW', size: 18),
          ]),
          if (t['score'] is num) ...[
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: Text('Economy, against your own best trips', style: dSub)),
              Text('${t['score']} of 100', style: dNum(15.5)),
            ]),
            const SizedBox(height: 7),
            Bar((t['score'] as num) / 100, color: (t['score'] as num) >= 70 ? Hue.mGreen : Hue.mAmber),
          ],
          if (t['resumed'] == 1) const Note('The phone closed the app during this trip. It was picked up again, and the energy in between came from the BMS counter.', icon: Icons.restart_alt),
          if (n('dropped') > 0 || (c?.jumps ?? 0) > 0)
            Note('${math.max(n('dropped').round(), c?.jumps ?? 0)} false GPS points were taken out of the route.', icon: Icons.gps_not_fixed),
          if (t['remote'] == true) Note('Recorded by ${'${t['via'] ?? ''}'.isEmpty ? 'the car\'s other phone' : t['via']}.', icon: Icons.cloud_outlined),
        ]),
      ),
      if (pts.length > 2)
        Panel(
          title: 'Speed',
          sub: 'Touch the curve: the place shows on the map',
          child: Plot(
            series: [
              Serie('km/h', Hue.mBlue, [for (final p in pts) p.t.toDouble()], [for (final p in pts) p.spd], breaks: c!.breaks, tint: speedColor, width: 2.4)
            ],
            clock: true,
            minX: x0,
            maxX: x1,
            zero: true,
            cursor: cursor,
            idle: 'km/h',
            height: 150,
          ),
        ),
      if (samples.length > 2) ...[
        Panel(
          title: 'Power',
          child: Plot(
            series: [
              Serie('kW', Hue.mBlue, [for (final s in samples) s.t.toDouble()], [for (final s in samples) -s.v * s.a / 1000], breaks: _gaps(samples), fill: true, width: 1.6)
            ],
            clock: true,
            minX: x0,
            maxX: x1,
            zero: true,
            cursor: cursor,
            idle: 'kW out of the battery, below zero: back into it',
            height: 160,
          ),
        ),
        Panel(
          title: 'Cells under load',
          fold: 'trip_cells',
          open: false,
          child: Plot(
            series: [
              Serie('Highest', Hue.mAmber, [for (final s in samples) s.t.toDouble()], [for (final s in samples) s.hi], breaks: _gaps(samples), width: 1.6),
              Serie('Lowest', Hue.mBlue, [for (final s in samples) s.t.toDouble()], [for (final s in samples) s.lo], breaks: _gaps(samples), width: 1.6),
            ],
            clock: true,
            minX: x0,
            maxX: x1,
            fy: f2,
            cursor: cursor,
            height: 150,
          ),
        ),
      ],
      if (st != null && !ghost && km > 0.3) _Went(t, st, km, wh),
      if (st != null)
        Panel(
          title: 'Kilometres at each speed',
          child: SplitBar([for (var i = 0; i < 4; i++) ('${kSpeedNames[i]} km/h', st.bands[i], kSpeedColors[i])], fmt: (v) => '${f1(v)} km'),
        ),
      Panel(
        title: 'Cost',
        child: Column(children: [
          Line('Electricity', rs(cost)),
          Line('Petrol would have cost', rs(petrol)),
          Line('Saved', rs(math.max(0, petrol - cost))),
          Line('CO₂ avoided', '${f1(math.max(0, (cfg.petrolKmL > 0 ? km / cfg.petrolKmL * kPetrolCo2 : 0) - wh / 1000 / cfg.chargerEff * kGridCo2))} kg'),
        ]),
      ),
    ]);
  }
}

/// Where this trip's energy went, and what came back.
class _Went extends StatelessWidget {
  final Map<String, Object?> t;
  final TrackStats st;
  final double km, wh;
  const _Went(this.t, this.st, this.km, this.wh);
  @override
  Widget build(BuildContext context) {
    final tyres = kCarKg * 9.81 * kCarCrr * km * 1000 / 3600, air = st.airWh;
    final standing = ((t['idle_wh'] as num?) ?? 0).toDouble();
    final brakes = ((t['brake_wh'] as num?) ?? st.brakeWh).toDouble();
    final regen = ((t['regen_wh'] as num?) ?? 0).toDouble();
    final hard = ((t['hard'] as num?) ?? st.hardBrakes).toInt(), harsh = ((t['harsh'] as num?) ?? 0).toInt();
    return Panel(
      title: 'Where the energy went',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SplitBar([
          ('Rolling on the tyres', tyres, Hue.mBlue),
          ('Pushing the air', air, Hue.mViolet),
          ('Lost in the brakes', brakes, Hue.mAmber),
          ('Standing with the car on', standing, Hue.mRed),
          ('Motor, gearbox, hills', math.max(0, wh - tyres - air - brakes - standing), Hue.mGrey),
        ], fmt: (x) => '${f0(x)} Wh'),
        const SizedBox(height: 6),
        Line('Won back by the motor', '${f0(regen)} Wh', mark: Hue.mGreen),
        Line('Hard braking', hard == 0 ? 'none' : '$hard times'),
        Line('Hard starts', harsh == 0 ? 'none' : '$harsh times'),
        const Note('Tyres, air and brakes are worked out from the speed curve for a car of 900 kg with driver.'),
      ]),
    );
  }
}

/// The trip that is running: map, figures and the last kilometres, all live.
class LiveTripPage extends StatelessWidget {
  const LiveTripPage({super.key});
  @override
  Widget build(BuildContext context) => LiveBuilder(
        also: AppState.I.engine,
        builder: (context) {
          final e = AppState.I.engine;
          final w = e.tripWhKm, k = e.tripKmAh;
          return SubPage(title: 'This trip', children: [
            _LiveMap(e),
            const SizedBox(height: 12),
            Panel(
              child: Column(children: [
                Figs([
                  Fig('Distance', f1(e.tripKm), unit: 'km', size: 27),
                  Fig('Used', f2(e.tripNetWh / 1000), unit: 'kWh', size: 27),
                  Fig('Average use', w == null ? '—' : f0(w), unit: 'Wh/km', size: 27),
                ]),
                const SizedBox(height: 18),
                Figs([
                  Fig('Time', dur(e.tripDuration), size: 18),
                  Fig('Top speed', f0(e.tripMaxSpd), unit: 'km/h', size: 18),
                  Fig('Won back', f0(e.tripRegenWh), unit: 'Wh', size: 18),
                  Fig('km per Ah', k == null ? '—' : f2(k), size: 18),
                  Fig('Peak power', f0(e.tripMaxKw), unit: 'kW', size: 18),
                  Fig('Peak current', f0(e.tripMaxA), unit: 'A', size: 18),
                ]),
              ]),
            ),
          ]);
        },
      );
}

/// The live map is drawn again only when a new point came, not at every reading.
class _LiveMap extends StatefulWidget {
  final Engine e;
  const _LiveMap(this.e);
  @override
  State<_LiveMap> createState() => _LiveMapState();
}

class _LiveMapState extends State<_LiveMap> {
  int _n = -1;
  Widget _w = const SizedBox();
  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    if ((e.liveTrack.length - _n).abs() >= (_n < 20 ? 1 : 3)) {
      _n = e.liveTrack.length;
      _w = RouteMap(CleanTrack(List.of(e.liveTrack), Set.of(e.liveBreaks), 0), live: true);
    }
    return _w;
  }
}
