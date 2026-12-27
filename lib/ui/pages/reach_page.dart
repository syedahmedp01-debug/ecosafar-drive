import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../app_state.dart';
import '../../core/format.dart';
import '../../core/mathx.dart';
import '../../logic/engine.dart';
import '../drive/car_now.dart';
import '../drive/design.dart';
import '../drive/route.dart';

/// Roads are longer than the straight line: about 1.3 times, on average.
const double kRoadFactor = 1.3;

/// "Can I reach it?": how far the charge goes on the map, and what is left on arrival.
class ReachPage extends StatefulWidget {
  const ReachPage({super.key});
  @override
  State<ReachPage> createState() => _ReachPageState();
}

class _ReachPageState extends State<ReachPage> {
  final _map = MapController();
  int kmh = 50;
  double km = 20;
  LatLng? to;

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = AppState.I.engine, n = CarNow.read();
    final soc = e.soc ?? n.soc;
    final whKm = e.whKmAt(kmh.toDouble());
    final pack = e.effCapacity * AppState.I.cfg.nominalPackV;
    final range = soc == null ? 0.0 : math.max(0.0, (soc - AppState.I.cfg.reservePct) / 100 * pack / whKm);
    final here = n.lat == null || n.lon == null ? null : LatLng(n.lat!, n.lon!);
    final arrive = soc == null ? null : soc - km * whKm / pack * 100, back = soc == null ? null : soc - 2 * km * whKm / pack * 100;
    final top = math.max(30.0, (range * 1.25 / 10).ceil() * 10.0);
    return SubPage(title: 'Can I reach it?', children: [
      if (here != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              height: 330,
              child: FlutterMap(
                mapController: _map,
                options: MapOptions(
                  backgroundColor: Hue.well,
                  initialCameraFit: CameraFit.bounds(bounds: _around(here, math.max(4, range / kRoadFactor)), padding: const EdgeInsets.all(12)),
                  interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                  onTap: (_, p) => setState(() {
                    to = p;
                    km = clampD(haversineM(here.latitude, here.longitude, p.latitude, p.longitude) / 1000 * kRoadFactor, 1, 400);
                  }),
                ),
                children: [
                  mapTiles(),
                  CircleLayer(circles: [
                    CircleMarker(
                        point: here,
                        radius: range / kRoadFactor * 1000,
                        useRadiusInMeter: true,
                        color: Hue.mBlue.withValues(alpha: 0.10),
                        borderColor: Hue.mBlue,
                        borderStrokeWidth: 2),
                    CircleMarker(
                        point: here,
                        radius: range / 2 / kRoadFactor * 1000,
                        useRadiusInMeter: true,
                        color: Hue.mGreen.withValues(alpha: 0.13),
                        borderColor: Hue.mGreen,
                        borderStrokeWidth: 2),
                  ]),
                  if (to != null) PolylineLayer(polylines: [Polyline(points: [here, to!], strokeWidth: 3, color: C.text, pattern: const StrokePattern.dotted())]),
                  MarkerLayer(markers: [
                    Marker(point: here, width: 30, height: 30, child: const _Dot(C.blue, Icons.directions_car)),
                    if (to != null) Marker(point: to!, width: 30, height: 30, child: const _Dot(Color(0xFF16262F), Icons.flag)),
                  ]),
                  mapCredit,
                ],
              ),
            ),
          ),
        ),
      if (here != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Wrap(spacing: 16, runSpacing: 6, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [Dot(Hue.mGreen), const SizedBox(width: 6), Text('There and back', style: dSub)]),
            Row(mainAxisSize: MainAxisSize.min, children: [Dot(Hue.mBlue), const SizedBox(width: 6), Text('One way', style: dSub)]),
            Text('Tap the map to choose a place', style: dSub),
          ]),
        ),
      Panel(
        child: soc == null
            ? const Blank(Icons.battery_unknown, 'Needs one reading of the battery.')
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: _Left('Arrive with', arrive!)),
                  Expanded(child: _Left('Back home with', back!)),
                ]),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: Text(to == null ? 'Distance' : 'About ${f0(km)} km by road', style: dBody.copyWith(fontWeight: FontWeight.w600))),
                  Text('${f0(km)} km', style: dNum(17)),
                ]),
                Slider(
                    value: clampD(km, 1, top),
                    min: 1,
                    max: top,
                    activeColor: Hue.mBlue,
                    onChanged: (v) => setState(() {
                          km = v;
                          to = null;
                        })),
                const SizedBox(height: 4),
                Choice<int>(items: const {30: 'City', 50: 'Main roads', 70: 'Highway'}, value: kmh, onChanged: (v) => setState(() => kmh = v)),
                Note('With ${f0(soc)}% now and ${f0(whKm)} Wh/km'
                    '${e.binWhKm(math.min(4, kmh ~/ 20)) != null ? ', measured on this car at about $kmh km/h' : ', your average so far'}. '
                    'The circles count roads as 1.3 times the straight line and keep ${f0(AppState.I.cfg.reservePct)}% in reserve. Hills and rain take more.'),
              ]),
      ),
    ]);
  }

  static LatLngBounds _around(LatLng p, double km) {
    final a = km / 111.3, o = km / (111.3 * math.cos(p.latitude * math.pi / 180));
    return LatLngBounds(LatLng(p.latitude - a, p.longitude - o), LatLng(p.latitude + a, p.longitude + o));
  }
}

class _Left extends StatelessWidget {
  final String label;
  final double soc;
  const _Left(this.label, this.soc);
  @override
  Widget build(BuildContext context) {
    final ok = soc >= 15, no = soc < 3;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: dSub),
      const SizedBox(height: 6),
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Text(no ? 'No' : f0(soc), style: dNum(38)),
        if (!no) Text(' %', style: dSub.copyWith(fontSize: 17)),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        Icon(ok ? Icons.check_circle_outline : (no ? Icons.block : Icons.error_outline), size: 17, color: ok ? Hue.mGreen : (no ? Hue.mRed : Hue.mAmber)),
        const SizedBox(width: 5),
        Flexible(child: Text(ok ? 'comfortable' : (no ? 'not enough charge' : 'tight, charge first'), style: dSub)),
      ]),
    ]);
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  final IconData icon;
  const _Dot(this.color, this.icon);
  @override
  Widget build(BuildContext context) => DecoratedBox(
      decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5)),
      child: Icon(icon, size: 15, color: Colors.white));
}
