import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/theme.dart';

const kIslamabad = LatLng(33.6844, 73.0479);

TileLayer darkTiles() => TileLayer(
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'pk.ecosafar.ecosafar_admin',
      tileBuilder: darkModeTileBuilder,
    );

MapOptions mapOptions(List<LatLng> pts, {double maxZoom = 16}) => MapOptions(
      backgroundColor: C.bg2,
      initialCenter: pts.isEmpty ? kIslamabad : pts.first,
      initialZoom: pts.isEmpty ? 11 : 14,
      initialCameraFit: pts.length < 2
          ? null
          : CameraFit.bounds(bounds: LatLngBounds.fromPoints(pts), padding: const EdgeInsets.all(40), maxZoom: maxZoom),
      interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
    );

const attribution = SimpleAttributionWidget(source: Text('OpenStreetMap contributors'));

Widget dot(Color c, {double border = 2.5}) => Container(
      decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: border)),
    );

/// A route on a dark map: green start, red end.
class RouteMap extends StatelessWidget {
  final List<LatLng> points;
  const RouteMap(this.points, {super.key});

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return Container(
        color: C.bg2,
        alignment: Alignment.center,
        child: const Text('No GPS points for this period', style: tSmall),
      );
    }
    return FlutterMap(
      options: mapOptions(points),
      children: [
        darkTiles(),
        PolylineLayer(polylines: [
          Polyline(points: points, strokeWidth: 8, color: C.blue.withValues(alpha: 0.25)),
          Polyline(points: points, strokeWidth: 4, color: C.blue),
        ]),
        MarkerLayer(markers: [
          Marker(point: points.first, width: 18, height: 18, child: dot(C.green)),
          Marker(point: points.last, width: 18, height: 18, child: dot(C.danger)),
        ]),
        attribution,
      ],
    );
  }
}
