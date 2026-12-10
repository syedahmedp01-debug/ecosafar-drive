import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../fleet.dart';
import '../ui/widgets/kit.dart';
import '../widgets/car_bits.dart';
import 'vehicle.dart';

/// Cars that need attention now, then recent alerts from all cars.
class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Fleet.I,
      builder: (context, _) {
        final f = Fleet.I;
        final now = f.cars.where((c) => c.problem).toList();
        return RefreshIndicator(
          onRefresh: f.refresh,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
            const Text('Alerts', style: tHeader),
            const SizedBox(height: 12),
            Box(
              title: 'Need attention now',
              child: now.isEmpty
                  ? const EmptyNote(Icons.check_circle_outline, 'All cars are fine: no BMS alarms and no battery below 20%.')
                  : Column(children: [
                      for (final c in now)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(c.alarms.isNotEmpty ? Icons.warning_amber_rounded : Icons.battery_alert,
                              color: c.alarms.isNotEmpty ? C.danger : C.warn),
                          title: Text(c.id, style: tBody),
                          subtitle: Text(
                              c.alarms.isNotEmpty ? c.alarms : 'Battery ${c.soc?.toStringAsFixed(0) ?? '—'}% · ${c.customer}',
                              style: tSmall),
                          trailing: const Icon(Icons.chevron_right, color: C.faint),
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VehiclePage(c.id))),
                        ),
                    ]),
            ),
            Box(
              title: 'Recent alerts',
              child: f.alerts.isEmpty
                  ? const EmptyNote(Icons.notifications_none, 'No alerts yet.')
                  : Column(children: [
                      for (final e in f.alerts)
                        EventTile(e,
                            showVehicle: true,
                            onTap: () =>
                                Navigator.push(context, MaterialPageRoute(builder: (_) => VehiclePage('${e['vehicle']}')))),
                    ]),
            ),
          ]),
        );
      },
    );
  }
}
