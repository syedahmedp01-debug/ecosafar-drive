import 'package:flutter/material.dart';

import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../fleet.dart';
import '../ui/widgets/kit.dart';
import '../widgets/car_bits.dart';
import 'control_panel.dart';
import 'vehicle.dart';

class FleetScreen extends StatelessWidget {
  const FleetScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final f = Fleet.I;
    return ListenableBuilder(
      listenable: f,
      builder: (context, _) {
        final cars = f.cars;
        final online = cars.where((c) => c.online).length;
        final driving = cars.where((c) => c.driving).length;
        final charging = cars.where((c) => c.charging).length;
        final km = cars.fold<double>(0, (a, c) => a + (_today(c) ? (c.todayKm ?? 0) : 0));
        final problems = cars.where((c) => c.problem).length;
        return RefreshIndicator(
          onRefresh: f.refresh,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
            Row(children: [
              const BrandMark(size: 30),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const BrandWordmark(size: 21),
                Text('Admin · ${cars.length} car${cars.length == 1 ? '' : 's'}', style: tSmall),
              ]),
              const Spacer(),
              IconButton(
                onPressed: () => messageAll(context),
                icon: const Icon(Icons.campaign_outlined, color: C.muted),
                tooltip: 'Message all customers',
              ),
              if (f.loading)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              else
                IconButton(onPressed: f.refresh, icon: const Icon(Icons.refresh, color: C.muted), tooltip: 'Refresh'),
            ]),
            const SizedBox(height: 12),
            if (f.error != null) Box(child: Hint(f.error!, color: C.warn, icon: Icons.cloud_off_outlined)),
            Box(
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [C.card2, C.card]),
              child: StatGrid([
                Stat('Online now', '$online', '', color: C.green, icon: Icons.wifi_tethering),
                Stat('Driving', '$driving', '', color: C.blue, icon: Icons.directions_car),
                Stat('Charging', '$charging', '', color: C.teal, icon: Icons.ev_station),
                Stat('Km today', f1(km), 'km', icon: Icons.route),
                Stat('Need attention', '$problems', '', color: problems > 0 ? C.danger : null, icon: Icons.warning_amber_rounded),
                Stat('Updated', f.updated == null ? '—' : hm(f.updated!), '', icon: Icons.schedule),
              ]),
            ),
            if (cars.isEmpty && f.error == null && f.updated != null)
              const Box(
                child: EmptyNote(Icons.directions_car_outlined,
                    'No cars yet. A car appears here a few minutes after its customer registers in EcoSafar Drive (Customers tab).'),
              ),
            for (final c in cars)
              CarCard(c, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VehiclePage(c.id)))),
          ]),
        );
      },
    );
  }

  static bool _today(Car c) {
    final s = c.seen;
    if (s == null) return false;
    final now = DateTime.now();
    return s.year == now.year && s.month == now.month && s.day == now.day;
  }
}
