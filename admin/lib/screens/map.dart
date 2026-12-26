import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../analysis.dart';
import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../fleet.dart';
import '../live.dart';
import '../ui/widgets/kit.dart';
import '../widgets/car_bits.dart';
import '../widgets/maps.dart';
import 'fleet.dart';
import 'vehicle.dart';

/// Every car: live while it is on, else at its last reported position.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final ctrl = MapController();
  String? follow;
  String fitted = '';
  bool ready = false;

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  void _zoom(double by) => ctrl.move(ctrl.camera.center, (ctrl.camera.zoom + by).clamp(3, 19));

  void _fit(List<LatLng> pts) {
    if (pts.isEmpty) return;
    if (pts.length == 1) {
      ctrl.move(pts.first, 14);
      return;
    }
    ctrl.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(pts), padding: const EdgeInsets.fromLTRB(50, 90, 70, 130), maxZoom: 15));
  }

  void _show(BuildContext context, Car c) {
    showModalBottomSheet(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(c.id, style: tTitle),
            const SizedBox(width: 8),
            Pill(carState(c), color: carColor(c), icon: carIcon(c)),
          ]),
          const SizedBox(height: 4),
          Text([c.customer, c.model].where((s) => s.isNotEmpty).join(' · '), style: tSmall),
          const SizedBox(height: 10),
          KV('Battery', c.soc == null ? '—' : '${f0(c.soc!)} %  ·  range ${c.rangeKm == null ? '—' : f0(c.rangeKm!)} km'),
          KV('Location from', c.gpsAt == null ? '—' : dateTimeLabel(c.gpsAt!)),
          if (LiveFleet.I.of(c.id) case final p?)
            KV('Live now', '${p.mode} · ${f0(p.spd ?? 0)} km/h · ${f1((p.kw ?? 0).abs())} kW · ${f0(p.age)} s ago'),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                Navigator.pop(context);
                Navigator.push(context, MaterialPageRoute(builder: (_) => VehiclePage(c.id)));
              },
              child: const Text('Open car'),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Fleet.I, LiveFleet.I]),
      builder: (context, _) {
        final live = LiveFleet.I;
        final cars = Fleet.I.cars.where((c) => c.hasLocation || live.of(c.id)?.hasLocation == true).toList();
        LatLng at(Car c) {
          final p = live.of(c.id);
          return p != null && p.hasLocation ? LatLng(p.lat!, p.lon!) : LatLng(c.lat!, c.lon!);
        }

        final n = live.liveCount;
        final followed = cars.where((c) => c.id == follow).firstOrNull;
        if (followed != null && ready) {
          final to = at(followed);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && follow == followed.id) ctrl.move(to, ctrl.camera.zoom);
          });
        }
        final ids = cars.map((c) => c.id).join(',');
        if (ready && ids != fitted && follow == null) {
          fitted = ids;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fit([for (final c in cars) at(c)]);
          });
        }
        return Stack(children: [
          FlutterMap(
            mapController: ctrl,
            options: MapOptions(
              backgroundColor: C.bg2,
              initialCenter: kIslamabad,
              initialZoom: 11,
              minZoom: 3,
              maxZoom: 19,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
              onMapReady: () => setState(() => ready = true),
              onPositionChanged: (_, byHand) {
                if (byHand && follow != null) setState(() => follow = null);
              },
            ),
            children: [
              const Tiles(),
              PolylineLayer(polylines: [
                for (final c in cars)
                  if ((live.trails[normVid(c.id)] ?? const []).length > 1) ...speedLines(Track([...live.trails[normVid(c.id)]!]), width: 4),
              ]),
              GlideMarkers([
                for (final c in cars) (id: c.id, at: at(c), child: GestureDetector(onTap: () => _show(context, c), child: _CarMarker(c, live.of(c.id)))),
              ]),
              attribution,
            ],
          ),
          Positioned(
            left: 12,
            top: 12,
            right: 64,
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              _Chip(cars.isEmpty ? 'No car has sent a location yet' : '${cars.length} car${cars.length == 1 ? '' : 's'}', C.text, Icons.map_outlined),
              if (live.unsupported)
                const _Chip('Live map: update the server', C.warn, Icons.system_update_alt)
              else if (live.error != null)
                _Chip(live.error!, C.warn, Icons.cloud_off_outlined)
              else
                _Chip(n > 0 ? 'LIVE · $n car${n == 1 ? '' : 's'}' : 'No car is on right now', n > 0 ? C.green : C.muted,
                    n > 0 ? Icons.sensors : Icons.sensors_off),
            ]),
          ),
          Positioned(
            right: 12,
            top: 12,
            child: Column(children: [
              _MapButton(Icons.add, 'Zoom in', () => _zoom(1)),
              _MapButton(Icons.remove, 'Zoom out', () => _zoom(-1)),
              _MapButton(Icons.fit_screen, 'Show all cars', () {
                setState(() => follow = null);
                _fit([for (final c in cars) at(c)]);
              }),
              _MapButton(Icons.contrast, 'Dark or light map', () => mapDark.value = !mapDark.value),
            ]),
          ),
          if (n > 0) Positioned(left: 12, bottom: cars.isEmpty ? 24 : 116, child: const _LegendBox()),
          if (cars.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 22,
              height: 84,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final c in cars)
                    _CarTile(c, live.of(c.id), follow == c.id, () {
                      setState(() => follow = follow == c.id ? null : c.id);
                      if (follow != null) ctrl.move(at(c), ctrl.camera.zoom < 14 ? 15 : ctrl.camera.zoom);
                    }, () => openCar(context, c.id)),
                ],
              ),
            ),
        ]);
      },
    );
  }
}

/// A label on the map: solid, so it can be read over streets.
class _Chip extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;
  const _Chip(this.text, this.color, this.icon);
  @override
  Widget build(BuildContext context) => DecoratedBox(
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(20)), child: Pill(text, color: color, icon: icon));
}

class _LegendBox extends StatelessWidget {
  const _LegendBox();
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12)),
      child: const SpeedLegend());
}

class _MapButton extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  const _MapButton(this.icon, this.tip, this.onTap);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: IconButton(
          onPressed: onTap,
          tooltip: tip,
          icon: Icon(icon, size: 20),
          style: IconButton.styleFrom(backgroundColor: C.card, foregroundColor: C.text, fixedSize: const Size(44, 44)),
        ),
      );
}

/// Tap: follow the car on the map. The arrow opens it.
class _CarTile extends StatelessWidget {
  final Car c;
  final LivePos? p;
  final bool on;
  final VoidCallback onTap, onOpen;
  const _CarTile(this.c, this.p, this.on, this.onTap, this.onOpen);

  @override
  Widget build(BuildContext context) {
    final soc = p?.soc ?? c.soc;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Material(
        color: C.card,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16), side: BorderSide(color: on ? C.blue : C.line, width: on ? 2 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 230,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(c.id, style: tBody.copyWith(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                    Text(on ? 'Following' : (p == null ? carState(c) : '${p!.mode} · ${f0(p!.spd ?? 0)} km/h'),
                        style: tSmall.copyWith(color: on ? C.blue : (p == null ? C.muted : C.green)), overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 6),
                    Meter((soc ?? 0) / 100, color: (soc ?? 100) <= 20 ? C.danger : C.green, height: 5),
                  ]),
                ),
                const SizedBox(width: 8),
                Text(soc == null ? '—' : '${f0(soc)}%', style: numStyle(16)),
                IconButton(onPressed: onOpen, icon: Icon(Icons.chevron_right, color: C.muted), tooltip: 'Open ${c.id}'),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Markers that slide to a new position instead of jumping there.
class GlideMarkers extends StatefulWidget {
  final List<({String id, LatLng at, Widget child})> cars;
  const GlideMarkers(this.cars, {super.key});
  @override
  State<GlideMarkers> createState() => _GlideMarkersState();
}

class _GlideMarkersState extends State<GlideMarkers> with SingleTickerProviderStateMixin {
  late final AnimationController a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500), value: 1);
  Map<String, LatLng> from = {};

  LatLng _now(({String id, LatLng at, Widget child}) c) {
    final f = from[c.id], t = Curves.easeInOut.transform(a.value);
    if (f == null) return c.at;
    return LatLng(f.latitude + (c.at.latitude - f.latitude) * t, f.longitude + (c.at.longitude - f.longitude) * t);
  }

  @override
  void didUpdateWidget(GlideMarkers old) {
    super.didUpdateWidget(old);
    final was = {for (final c in old.cars) c.id: c};
    if (widget.cars.every((c) => was[c.id] == null || was[c.id]!.at == c.at)) return;
    from = {for (final c in old.cars) c.id: _now(c)};
    a.forward(from: 0);
  }

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: a,
        builder: (context, _) => MarkerLayer(markers: [
          for (final c in widget.cars)
            Marker(key: ValueKey(c.id), point: _now(c), width: 190, height: 58, alignment: Alignment.topCenter, child: c.child),
        ]),
      );
}

/// A car on the map: its number, battery and (live) speed, coloured by what it is doing.
class _CarMarker extends StatelessWidget {
  final Car c;
  final LivePos? p;
  const _CarMarker(this.c, this.p);

  @override
  Widget build(BuildContext context) {
    final live = p;
    final col = live == null
        ? carColor(c)
        : switch (live.mode) {
            'Driving' => C.blue,
            'Charging' => C.green,
            _ => C.teal,
          };
    final soc = live?.soc ?? c.soc;
    final text = live == null
        ? '${c.id} · ${soc == null ? '—' : f0(soc)}%'
        : '${c.id} · ${f0(live.spd ?? 0)} km/h · ${soc == null ? '—' : f0(soc)}%';
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: C.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: col, width: live == null ? 1 : 2),
        ),
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: tSmall.copyWith(color: C.text, fontWeight: FontWeight.w600)),
      ),
      const SizedBox(height: 4),
      SizedBox(
        width: live == null ? 18 : 22,
        height: live == null ? 18 : 22,
        child: Container(
          decoration: BoxDecoration(
            color: col,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: [if (live != null) BoxShadow(color: col.withValues(alpha: 0.6), blurRadius: 10, spreadRadius: 2)],
          ),
        ),
      ),
    ]);
  }
}
