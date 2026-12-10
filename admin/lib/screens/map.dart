import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../fleet.dart';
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
      listenable: Fleet.I,
      builder: (context, _) {
        final cars = Fleet.I.cars.where((c) => c.hasLocation).toList();
        final pts = [for (final c in cars) LatLng(c.lat!, c.lon!)];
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
                    point: LatLng(c.lat!, c.lon!),
                    width: 150,
                    height: 56,
                    alignment: Alignment.topCenter,
                    child: GestureDetector(
                      onTap: () => _show(context, c),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: C.card.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: carColor(c)),
                          ),
                          child: Text('${c.id} · ${c.soc == null ? '—' : f0(c.soc!)}%',
                              style: tSmall.copyWith(color: C.text, fontWeight: FontWeight.w600)),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(width: 18, height: 18, child: dot(carColor(c))),
                      ]),
                    ),
                  ),
              ]),
              attribution,
            ],
          ),
          Positioned(
            left: 12,
            top: 12,
            child: Pill(
              cars.isEmpty ? 'No car has sent a location yet' : '${cars.length} car${cars.length == 1 ? '' : 's'} on the map',
              color: C.text,
              icon: Icons.map_outlined,
            ),
          ),
        ]);
      },
    );
  }
}
