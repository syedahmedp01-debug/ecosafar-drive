// Routes: coloured by speed on a map, and as a small picture in lists.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../../app_state.dart';
import '../../logic/engine.dart';
import '../../logic/track.dart';
import 'design.dart';

const kTiles = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

/// Where map pictures come from; tests put their own source here.
TileProvider Function()? mapSource;

TileLayer mapTiles() => TileLayer(
      urlTemplate: kTiles,
      tileProvider: mapSource?.call(),
      userAgentPackageName: 'pk.ecosafar.ecosafar_drive',
      tileBuilder: C.dark ? (context, tile, _) => ColorFiltered(colorFilter: _night, child: tile) : null,
    );

/// The light map as a calm dark one: brightness turned round, colours taken out, a touch of blue.
/// Only the route keeps its colours.
const _k = 0.80, _night = ColorFilter.matrix([
  -0.2126 * _k, -0.7152 * _k, -0.0722 * _k, 0, 226, //
  -0.2126 * _k, -0.7152 * _k, -0.0722 * _k, 0, 238, //
  -0.2126 * _k, -0.7152 * _k, -0.0722 * _k, 0, 248, //
  0, 0, 0, 1, 0,
]);

/// The credit OpenStreetMap asks for.
Widget get mapCredit => Align(
      alignment: Alignment.bottomRight,
      child: ColoredBox(
        color: C.dark ? const Color(0x990E1A22) : const Color(0x99FFFFFF),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          child: Text('© OpenStreetMap', style: TextStyle(fontFamily: kFont, fontSize: 9.5, color: C.dark ? const Color(0xFFB9C6CE) : const Color(0xFF33444F))),
        ),
      ),
    );

/// Pieces of the track that share one speed colour. Neighbouring pieces share their end point.
List<(int band, List<LatLng> pts)> speedPieces(CleanTrack c) {
  final out = <(int, List<LatLng>)>[];
  final p = c.points;
  for (var i = 1; i < p.length; i++) {
    if (c.breaks.contains(i)) continue;
    final b = speedBand((p[i - 1].spd + p[i].spd) / 2);
    final a = LatLng(p[i - 1].lat, p[i - 1].lon), z = LatLng(p[i].lat, p[i].lon);
    if (out.isNotEmpty && out.last.$1 == b && out.last.$2.last == a) {
      out.last.$2.add(z);
    } else {
      out.add((b, [a, z]));
    }
  }
  return out;
}

class _Pin extends StatelessWidget {
  final Color color;
  final IconData? icon;
  const _Pin(this.color, [this.icon]);
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
            color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5), boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 4)]),
        child: icon == null ? null : Icon(icon, size: 14, color: Colors.white),
      );
}

/// The map of a trip. [cursor] (ms) moves a marker along the route, together with the charts.
class RouteMap extends StatefulWidget {
  final CleanTrack track;
  final ValueNotifier<double?>? cursor;
  final double height;
  final bool live;
  const RouteMap(this.track, {super.key, this.cursor, this.height = 320, this.live = false});
  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  final _ctl = MapController();

  CameraFit get _fit => CameraFit.bounds(
      bounds: LatLngBounds.fromPoints([for (final p in widget.track.points) LatLng(p.lat, p.lon)]),
      padding: const EdgeInsets.fromLTRB(34, 34, 34, 50),
      maxZoom: 16.5);

  LatLng? _at(double? ms) {
    final p = widget.track.points;
    if (ms == null || p.isEmpty || ms < p.first.t || ms > p.last.t + 1000) return null;
    var lo = 0, hi = p.length - 1;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      p[m].t < ms ? lo = m + 1 : hi = m;
    }
    return LatLng(p[lo].lat, p[lo].lon);
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.track, p = c.points;
    if (p.length < 2) {
      return SizedBox(height: 90, child: Center(child: Text('No GPS route was recorded for this trip.', style: dSub)));
    }
    final pieces = speedPieces(c);
    final first = LatLng(p.first.lat, p.first.lon), last = LatLng(p.last.lat, p.last.lon);
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: widget.height,
        child: Stack(children: [
          FlutterMap(
            mapController: _ctl,
            options: MapOptions(
              backgroundColor: Hue.well,
              initialCameraFit: _fit,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            ),
            children: [
              mapTiles(),
              PolylineLayer(polylines: [
                for (final x in pieces) Polyline(points: x.$2, strokeWidth: 9, color: C.dark ? const Color(0xFF0B1620) : Colors.white),
                for (final x in pieces) Polyline(points: x.$2, strokeWidth: 5, color: kSpeedColors[x.$1]),
              ]),
              MarkerLayer(markers: [
                Marker(point: first, width: 20, height: 20, child: _Pin(Hue.mGreen)),
                Marker(point: last, width: 24, height: 24, child: _Pin(const Color(0xFF16262F), widget.live ? Icons.navigation : Icons.flag)),
              ]),
              if (widget.cursor != null)
                ValueListenableBuilder<double?>(
                  valueListenable: widget.cursor!,
                  builder: (context, ms, _) {
                    final at = _at(ms);
                    return MarkerLayer(markers: [if (at != null) Marker(point: at, width: 22, height: 22, child: const _Pin(C.blue))]);
                  },
                ),
              mapCredit,
            ],
          ),
          Positioned(left: 10, top: 10, child: const SpeedLegend(boxed: true)),
          Positioned(
            right: 10,
            top: 10,
            child: Material(
              color: Hue.panel,
              shape: const CircleBorder(),
              elevation: 2,
              child: IconButton(
                  tooltip: 'Whole route', icon: Icon(Icons.fit_screen_outlined, size: 20, color: C.text), onPressed: () => _ctl.fitCamera(_fit)),
            ),
          ),
        ]),
      ),
    );
  }
}

/// What the route colours mean, in km/h.
class SpeedLegend extends StatelessWidget {
  final bool boxed;
  const SpeedLegend({super.key, this.boxed = false});
  @override
  Widget build(BuildContext context) {
    final row = Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 4; i++) ...[
        if (i > 0) const SizedBox(width: 9),
        Container(width: 12, height: 5, decoration: BoxDecoration(color: kSpeedColors[i], borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 4),
        Text(kSpeedNames[i], style: dTiny.copyWith(color: C.text)),
      ],
      const SizedBox(width: 5),
      Text('km/h', style: dTiny),
    ]);
    if (!boxed) return row;
    return DecoratedBox(
      decoration: BoxDecoration(color: Hue.panel.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(9)),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6), child: row),
    );
  }
}

/// The shape of a trip as a small picture (no map tiles: quick in a long list).
class RouteThumb extends StatefulWidget {
  final Map<String, Object?> trip;
  final double size;
  const RouteThumb(this.trip, {super.key, this.size = 58});
  @override
  State<RouteThumb> createState() => _RouteThumbState();
}

class _RouteThumbState extends State<RouteThumb> {
  static final Map<String, CleanTrack> _seen = {};
  CleanTrack? _c;

  String get _key => '${widget.trip['id']}/${widget.trip['start_t']}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(RouteThumb old) {
    super.didUpdateWidget(old);
    if ('${old.trip['id']}/${old.trip['start_t']}' != _key) _load();
  }

  Future<void> _load() async {
    final k = _key, have = _seen[k];
    if (have != null || widget.trip['remote'] == true) {
      _c = have;
      return;
    }
    _c = null;
    try {
      final c = await AppState.I.engine.cleanTrackOf(widget.trip);
      if (_seen.length > 160) _seen.remove(_seen.keys.first);
      _seen[k] = _small(c);
      if (mounted && k == _key) setState(() => _c = _seen[k]);
    } catch (_) {}
  }

  static CleanTrack _small(CleanTrack c) {
    if (c.points.length <= 90) return c;
    final step = c.points.length / 90, pts = <TrackPoint>[];
    final brk = <int>{};
    var last = 0;
    for (var i = 0.0; i < c.points.length; i += step) {
      final k = i.floor();
      if (c.breaks.any((b) => b > last && b <= k)) brk.add(pts.length);
      pts.add(c.points[k]);
      last = k;
    }
    pts.add(c.points.last);
    return CleanTrack(pts, brk, c.dropped);
  }

  @override
  Widget build(BuildContext context) => Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(color: Hue.well, borderRadius: BorderRadius.circular(13)),
        child: _c == null || _c!.points.length < 2
            ? Icon(widget.trip['remote'] == true ? Icons.cloud_outlined : Icons.route_outlined, color: C.faint, size: 22)
            : CustomPaint(painter: RoutePainter(_c!)),
      );
}

class RoutePainter extends CustomPainter {
  final CleanTrack c;
  final double width, pad;
  RoutePainter(this.c, {this.width = 2.6, this.pad = 9});

  @override
  void paint(Canvas canvas, Size size) {
    final p = c.points;
    var a0 = double.infinity, a1 = -double.infinity, o0 = double.infinity, o1 = -double.infinity;
    for (final x in p) {
      a0 = math.min(a0, x.lat);
      a1 = math.max(a1, x.lat);
      o0 = math.min(o0, x.lon);
      o1 = math.max(o1, x.lon);
    }
    final kx = math.cos((a0 + a1) / 2 * math.pi / 180);
    final w = math.max(1e-6, (o1 - o0) * kx), h = math.max(1e-6, a1 - a0);
    final k = math.min((size.width - pad * 2) / w, (size.height - pad * 2) / h);
    Offset at(LatLng x) => Offset(size.width / 2 + ((x.longitude - (o0 + o1) / 2) * kx) * k, size.height / 2 - (x.latitude - (a0 + a1) / 2) * k);
    for (final s in speedPieces(c)) {
      canvas.drawPath(
          Path()..addPolygon([for (final x in s.$2) at(x)], false),
          Paint()
            ..color = kSpeedColors[s.$1]
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round);
    }
    canvas.drawCircle(at(LatLng(p.last.lat, p.last.lon)), width * 1.25, Paint()..color = C.text);
  }

  @override
  bool shouldRepaint(RoutePainter o) => o.c != c;
}

/// Where the car stands: a small map with one pin and, with [reachKm], how far it can go.
class PlaceMap extends StatelessWidget {
  final double lat, lon, height;
  final Color? color;
  const PlaceMap(this.lat, this.lon, {super.key, this.height = 180, this.color});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: height,
          child: FlutterMap(
            key: ValueKey('${lat.toStringAsFixed(4)},${lon.toStringAsFixed(4)}'),
            options: MapOptions(
                initialCenter: LatLng(lat, lon),
                initialZoom: 15,
                backgroundColor: Hue.well,
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.pinchZoom | InteractiveFlag.doubleTapZoom)),
            children: [
              mapTiles(),
              MarkerLayer(markers: [Marker(point: LatLng(lat, lon), width: 30, height: 30, child: _Pin(color ?? C.blue, Icons.directions_car))]),
              mapCredit,
            ],
          ),
        ),
      );
}
