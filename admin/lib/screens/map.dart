import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../fleet.dart';
import '../live.dart';
import '../ui/widgets/kit.dart';
import '../widgets/car_bits.dart';
import '../widgets/maps.dart';
import 'vehicle.dart';

/// Every car at its last reported position.
class MapScreen extends StatelessWidget {
  const MapScreen({super.key});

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

        final pts = [for (final c in cars) at(c)];
        final n = live.liveCount;
        return Stack(children: [
          FlutterMap(
            // a new key when the set of cars changes, so the camera fits them again
            key: ValueKey(cars.map((c) => c.id).join(',')),
            options: mapOptions(pts, maxZoom: 15),
            children: [
              darkTiles(),
              MarkerLayer(markers: [
                for (final c in cars)
                  Marker(
                    point: at(c),
                    width: 170,
                    height: 58,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      onTap: () => _show(context, c),
                      child: _CarMarker(c, live.of(c.id)),
                    ),
                  ),
              ]),
              attribution,
            ],
          ),
          Positioned(
            left: 12,
            top: 12,
            right: 12,
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              Pill(
                cars.isEmpty ? 'No car has sent a location yet' : '${cars.length} car${cars.length == 1 ? '' : 's'} on the map',
                color: C.text,
                icon: Icons.map_outlined,
              ),
              if (live.unsupported)
                const Pill('Live map: update the server to version 6', color: C.warn, icon: Icons.system_update_alt)
              else
                Pill(
                  n > 0
                      ? 'LIVE · $n car${n == 1 ? '' : 's'} sending · ${live.updated == null ? '' : hms(live.updated!)}'
                      : 'Live: no car is on right now',
                  color: n > 0 ? C.green : C.muted,
                  icon: n > 0 ? Icons.sensors : Icons.sensors_off,
                ),
            ]),
          ),
        ]);
      },
    );
  }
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
          color: C.card.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: col, width: live == null ? 1 : 2),
        ),
        child: Text(text, style: tSmall.copyWith(color: C.text, fontWeight: FontWeight.w600)),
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
