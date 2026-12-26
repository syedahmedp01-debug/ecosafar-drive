import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_cancellable_tile_provider/flutter_map_cancellable_tile_provider.dart';
import 'package:latlong2/latlong.dart';

import '../analysis.dart';
import '../core/theme.dart';
import 'sections.dart';

const kIslamabad = LatLng(33.6844, 73.0479);

/// Dark map or the plain OpenStreetMap colours, for every map in the app.
final mapDark = ValueNotifier<bool>(true);

/// OpenStreetMap tiles (no key needed). The dark look is one filter over the whole layer: a filter
/// per tile made the map stutter.
class Tiles extends StatelessWidget {
  const Tiles({super.key});

  static const _dark = ColorFilter.matrix(<double>[
    -0.1701, -0.5722, -0.0578, 0, 210, //
    -0.1892, -0.6365, -0.0643, 0, 236,
    -0.2041, -0.6866, -0.0693, 0, 258,
    0, 0, 0, 1, 0,
  ]);
  static const _plain = ColorFilter.mode(Colors.transparent, BlendMode.dst);

  /// Tests put local tiles here.
  static String url = const String.fromEnvironment('ECOSAFAR_TILES', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
  static final _provider = CancellableNetworkTileProvider();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: mapDark,
        builder: (context, dark, child) => ColorFiltered(colorFilter: dark ? _dark : _plain, child: child),
        child: TileLayer(
          urlTemplate: url,
          userAgentPackageName: 'pk.ecosafar.ecosafar_admin',
          tileProvider: _provider,
          maxNativeZoom: 19,
          keepBuffer: 3,
        ),
      );
}

MapOptions mapOptions(List<LatLng> pts, {double maxZoom = 16, PositionCallback? onMove}) => MapOptions(
      backgroundColor: C.bg2,
      initialCenter: pts.isEmpty ? kIslamabad : pts.first,
      initialZoom: pts.isEmpty ? 11 : 14,
      maxZoom: 19,
      minZoom: 3,
      initialCameraFit: pts.length < 2
          ? null
          : CameraFit.bounds(bounds: LatLngBounds.fromPoints(pts), padding: const EdgeInsets.all(40), maxZoom: maxZoom),
      interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
      onPositionChanged: onMove,
    );

/// The credit OpenStreetMap asks for, small and out of the way.
final attribution = Align(
  alignment: Alignment.bottomRight,
  child: Container(
    margin: const EdgeInsets.all(6),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: const Color(0xB305080B), borderRadius: BorderRadius.circular(8)),
    child: const Text('© OpenStreetMap contributors', style: TextStyle(fontFamily: kFont, fontSize: 10, color: Color(0xFFB8C5CD))),
  ),
);

Widget dot(Color c, {double border = 2.5}) => Container(
      decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: border)),
    );

/// The route as lines coloured by speed.
List<Polyline> speedLines(Track t, {double width = 5}) => [
      for (final r in t.runs())
        Polyline(
          points: [for (var i = r.from; i <= r.to; i++) LatLng(t.points[i][1], t.points[i][2])],
          color: kSpeedBands[r.band].$2,
          strokeWidth: width,
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
    ];

class SpeedLegend extends StatelessWidget {
  final bool braking;
  const SpeedLegend({super.key, this.braking = false});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 14, runSpacing: 6, children: [
        for (final b in kSpeedBands) LegendDot(b.$2, '${b.$3}${b == kSpeedBands.last ? ' km/h' : ''}'),
        if (braking)
          Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.warning_rounded, size: 14, color: Colors.white),
            const SizedBox(width: 5),
            Text('hard braking', style: tSmall),
          ]),
      ]);
}

/// A route coloured by speed: green start, red end, hard braking, and the car at [at] (an index).
class RouteMap extends StatelessWidget {
  final Track track;
  final ValueNotifier<int?>? at;
  const RouteMap(this.track, {super.key, this.at});

  @override
  Widget build(BuildContext context) {
    final p = track.points;
    if (p.isEmpty) {
      return Container(
        color: C.bg2,
        alignment: Alignment.center,
        child: Text('No GPS points for this period', style: tSmall),
      );
    }
    LatLng ll(int i) => LatLng(p[i][1], p[i][2]);
    return FlutterMap(
      options: mapOptions([for (final x in p) LatLng(x[1], x[2])]),
      children: [
        const Tiles(),
        PolylineLayer(polylines: speedLines(track), simplificationTolerance: 0.4),
        MarkerLayer(markers: [
          for (final i in track.hardBraking())
            Marker(point: ll(i), width: 18, height: 18, child: const Icon(Icons.warning_rounded, size: 18, color: Colors.white)),
          Marker(point: ll(0), width: 18, height: 18, child: dot(C.green)),
          Marker(point: ll(p.length - 1), width: 18, height: 18, child: dot(C.danger)),
        ]),
        if (at != null)
          ValueListenableBuilder(
            valueListenable: at!,
            builder: (context, i, _) => i == null || i >= p.length
                ? const SizedBox()
                : MarkerLayer(markers: [
                    Marker(point: ll(i), width: 26, height: 26, child: dot(kSpeedBands[speedBand(p[i][3])].$2, border: 4)),
                  ]),
          ),
        attribution,
      ],
    );
  }
}
