import 'package:flutter/material.dart';

import '../analysis.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../fleet.dart';
import '../ui/widgets/kit.dart';
import '../widgets/car_bits.dart';
import '../widgets/sections.dart';
import 'fleet.dart';
import 'insights_panel.dart';

/// What needs the owner now, then every alert day by day, for all cars or one.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  String? car;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Fleet.I,
        builder: (context, _) {
          final f = Fleet.I;
          final now = [
            for (final c in f.cars)
              if (car == null || c.id == car)
                for (final x in checks(c, fleet: f.cars))
                  if (x.level != Level.good) (c, x)
          ]..sort((a, b) => a.$2.level.index.compareTo(b.$2.level.index));
          final list = [for (final e in f.alerts) if (car == null || '${e['vehicle']}' == car) e];
          final days = <String, List<Map<String, dynamic>>>{};
          for (final e in list) {
            final t = asTime(e['t']);
            days.putIfAbsent(t == null ? '' : dayKey(t), () => []).add(e);
          }
          String name(String k) {
            if (k.isEmpty) return 'Without a date';
            final d = dayFromKey(k), n = DateTime.now();
            if (k == dayKey(n)) return 'Today';
            return k == dayKey(DateTime(n.year, n.month, n.day - 1)) ? 'Yesterday' : '${dowLabel(d)}, ${dayLabel(d)}';
          }

          return RefreshIndicator(
            onRefresh: f.refresh,
            child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 24), children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text('Alerts', style: tHeader.copyWith(fontSize: 30))),
              const SizedBox(height: 14),
              if (f.cars.length > 1) ...[
                SizedBox(
                  height: 40,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final id in <String?>[null, for (final c in f.cars) c.id])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(label: Text(id ?? 'All cars'), selected: car == id, onSelected: (_) => setState(() => car = id)),
                      ),
                  ]),
                ),
                const SizedBox(height: 12),
              ],
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('Needs attention now', style: tTitle.copyWith(fontSize: 18))),
                    if (now.isNotEmpty) Pill('${now.length}', color: now.first.$2.level == Level.act ? C.danger : C.warn),
                  ]),
                  const SizedBox(height: 6),
                  if (now.isEmpty)
                    const EmptyNote(Icons.check_circle_outline, 'All cars are fine in their last report.')
                  else
                    MoreList(now, (x) => FindingTile(x.$2, car: x.$1.id, onTap: () => openCar(context, x.$1.id)), key: ValueKey('$car${now.length}'), step: 6),
                ]),
              ),
              if (days.isEmpty) const Panel(child: EmptyNote(Icons.notifications_none, 'No alerts recorded yet.')),
              for (final d in days.entries.take(30)) ...[
                Padding(padding: const EdgeInsets.fromLTRB(6, 10, 6, 8), child: Text(name(d.key), style: tTitle)),
                Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  child: Column(children: [for (final e in d.value) EventTile(e, showVehicle: car == null, onTap: () => openCar(context, '${e['vehicle']}'))]),
                ),
              ],
            ]),
          );
        },
      );
}
