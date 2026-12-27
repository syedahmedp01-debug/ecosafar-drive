import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../book.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../fleet.dart';
import '../stats.dart';
import '../store.dart';
import '../ui/widgets/charts.dart';
import '../ui/widgets/kit.dart';
import '../widgets/bits.dart';
import '../widgets/sections.dart';
import 'fleet.dart';

/// Every car's month next to each other: kilometres, energy, money and CO₂, ready to copy into a sheet.
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  final Map<String, Map<String, dynamic>> replies = {};
  final failed = <String>{};
  int done = 0;
  late DateTime month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// What is on the phone first, then every car from the server, one after the other.
  Future<void> _load() async {
    final cars = [...Fleet.I.cars];
    for (final c in cars) {
      final m = await Store.read('car:${c.id}');
      if (m != null) replies.putIfAbsent(c.id, () => m);
    }
    if (mounted) setState(() {});
    for (final c in cars) {
      try {
        replies[c.id] = await Api.I.vehicle(c.id);
        failed.remove(c.id);
      } catch (e) {
        failed.add(c.id);
        debugPrint('ADMIN: report ${c.id} $e');
      }
      if (!mounted) return;
      setState(() => done++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Customers.I.settings;
    final petrol = s.petrol ?? 305, kwh = s.kwh ?? 60;
    final r = MonthReport.of(month, replies.values.toList());
    final now = DateTime.now(), current = month.year == now.year && month.month == now.month;
    final km = r.sum((c) => c.km), used = r.sum((c) => c.used);
    final days = [for (var i = 0; i < r.length; i++) r.sum((c) => c.kmByDay[i])];
    final total = Fleet.I.cars.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Monthly report'), actions: [
        IconButton(
          onPressed: r.cars.isEmpty
              ? null
              : () {
                  Clipboard.setData(ClipboardData(text: r.table(petrol, kwh)));
                  toast(context, 'Copied. Paste it into Google Sheets, Excel or WhatsApp.');
                },
          icon: const Icon(Icons.copy_all_outlined),
          tooltip: 'Copy as a table',
        ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 28), children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          IconButton(onPressed: () => setState(() => month = DateTime(month.year, month.month - 1)), icon: const Icon(Icons.chevron_left), tooltip: 'Month before'),
          Text(monthLabel(month), style: tTitle),
          IconButton(
              onPressed: current ? null : () => setState(() => month = DateTime(month.year, month.month + 1)), icon: const Icon(Icons.chevron_right), tooltip: 'Next month'),
        ]),
        const SizedBox(height: 8),
        if (done < total)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 10),
              Text('Bringing up to date: $done of $total cars', style: tSmall),
            ]),
          ),
        if (failed.isNotEmpty)
          Panel(child: Hint('${failed.join(', ')}: not up to date, no answer from the server.', color: C.warn, icon: Icons.cloud_off_outlined)),
        if (replies.isEmpty && done < total)
          const Skeleton()
        else ...[
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Rolling(km, style: numStyle(46, weight: FontWeight.w700)),
                const SizedBox(width: 6),
                Text('km', style: tTitle.copyWith(color: C.muted)),
              ]),
              Text('driven by ${r.cars.where((c) => c.km >= 1).length} of $total cars', style: tSmall),
              const SizedBox(height: 16),
              barChart(days, [for (var i = 1; i <= r.length; i++) '$i'], color: C.blue, height: 150),
            ]),
          ),
          Panel(
            child: StatGrid([
              Stat('Saved', rs(r.sum((c) => c.saved(petrol, kwh))), '', color: C.green, size: 18),
              Stat('CO₂ avoided', f0(r.sum((c) => c.co2)), 'kg', color: C.green),
              Stat('Petrol not burnt', f0(r.sum((c) => c.petrolL)), 'L'),
              Stat('Energy used', f0(used), 'kWh'),
              Stat('Average', km < 1 ? '—' : f0(used * 1000 / km), 'Wh/km'),
              Stat('Electricity', rs(r.sum((c) => c.grid) * kwh), '', size: 18),
              Stat('Trips', f0(r.sum((c) => c.trips)), ''),
              Stat('Driving', f0(r.sum((c) => c.driveH)), 'h'),
              Stat('Charging', f0(r.sum((c) => c.chargeH)), 'h'),
            ]),
          ),
          for (final c in r.cars) _car(c, petrol, kwh),
          Hint('Against a petrol Mehran at 14 km per litre, petrol at ${rs(petrol)} a litre and electricity at ${rs(kwh)} a kWh'
              '${s.petrol == null || s.kwh == null ? ' (standard prices, set yours in Settings)' : ''}.'),
        ],
      ]),
    );
  }

  Widget _car(CarMonth c, double petrol, double kwh) => Panel(
        onTap: () => openCar(context, c.id),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.id, style: tTitle),
                if (c.customer.isNotEmpty) Text(c.customer, style: tSmall),
              ]),
            ),
            Text('${f0(c.km)} km', style: numStyle(22)),
          ]),
          if (c.km < 1)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text('Not driven in this month.', style: tSmall))
          else ...[
            const SizedBox(height: 14),
            StatGrid([
              Stat('Average', f0(c.used * 1000 / c.km), 'Wh/km', size: 18),
              Stat('Days driven', '${c.days}', '', size: 18),
              Stat('Saved', rs(c.saved(petrol, kwh)), '', size: 18),
              Stat('Used', f0(c.used), 'kWh', size: 18),
              Stat('Charged', f0(c.charged), 'kWh', size: 18),
              Stat('CO₂ avoided', f0(c.co2), 'kg', size: 18),
            ]),
          ],
        ]),
      );
}
