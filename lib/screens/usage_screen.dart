import 'package:flutter/material.dart';
import '../app_state.dart';
import '../charts.dart';
import '../main.dart' show TopBar;
import '../theme.dart';

class _Agg {
  double km = 0, outWh = 0;
}

class UsageScreen extends StatelessWidget {
  const UsageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: a.engine,
      builder: (context, _) {
        final e = a.engine, s = a.settings;
        final byDay = <String, _Agg>{};
        for (final r in e.daily) {
          byDay[r['day'] as String] = _Agg()
            ..km = (r['km'] as num).toDouble()
            ..outWh = (r['out_wh'] as num).toDouble();
        }
        final today = DateTime.now();
        DateTime d0(DateTime t) => DateTime(t.year, t.month, t.day);
        String key(DateTime t) => '${t.year}-${two(t.month)}-${two(t.day)}';

        // last 14 days
        final days = List.generate(14, (i) => d0(today).subtract(Duration(days: 13 - i)));
        final dayKm = days.map((d) => byDay[key(d)]?.km ?? 0).toList();
        final dayKwh = days.map((d) => (byDay[key(d)]?.outWh ?? 0) / 1000).toList();

        // weeks (Monday start) and months
        final weeks = <DateTime, _Agg>{}, months = <DateTime, _Agg>{};
        for (final en in byDay.entries) {
          final p = en.key.split('-').map(int.parse).toList();
          final d = DateTime(p[0], p[1], p[2]);
          final w = d.subtract(Duration(days: d.weekday - 1));
          final m = DateTime(d.year, d.month);
          (weeks[w] ??= _Agg())
            ..km += en.value.km
            ..outWh += en.value.outWh;
          (months[m] ??= _Agg())
            ..km += en.value.km
            ..outWh += en.value.outWh;
        }
        final wk = weeks.keys.toList()..sort();
        final mk = months.keys.toList()..sort();
        final lastWeeks = wk.length > 8 ? wk.sublist(wk.length - 8) : wk;
        final lastMonths = mk.length > 6 ? mk.sublist(mk.length - 6) : mk;

        double cost(_Agg g) => g.outWh / 1000 / 0.90 * s.kwhPrice; // grid energy incl. charger loss
        double petrol(_Agg g) => g.km / s.petrolKmL * s.petrolPrice;
        final thisMonth = months[DateTime(today.year, today.month)] ?? _Agg();

        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          const TopBar('Usage'),
          Panel(
            title: 'Efficiency',
            child: Column(children: [
              MetricRow([
                Metric('Logged', f0(e.loggedKm), 'km'),
                Metric('km per Ah', f2(e.kmPerAh), '', color: Brand.green),
                Metric('Energy', f0(e.whPerKm), 'Wh/km'),
                Metric('Cost', f1(e.whPerKm / 1000 / 0.9 * s.kwhPrice), 'Rs/km'),
              ]),
              Note(e.kmPerAhMeasured
                  ? 'Measured from your last ${f0(e.loggedKm > 300 ? 300 : e.loggedKm)} km.'
                  : 'Default estimate until 10 km of trips are logged.'),
            ]),
          ),
          Panel(
            title: 'This month',
            child: MetricRow([
              Metric('Driven', f0(thisMonth.km), 'km'),
              Metric('Energy', f1(thisMonth.outWh / 1000), 'kWh'),
              Metric('Electricity', f0(cost(thisMonth)), 'Rs'),
              Metric('Saved vs petrol', f0(petrol(thisMonth) - cost(thisMonth)), 'Rs', color: Brand.green),
            ]),
          ),
          Panel(title: 'Daily distance · last 14 days (km)', child: bars(dayKm, days.map(dayLabel).toList())),
          Panel(
              title: 'Daily energy · last 14 days (kWh)',
              child: bars(dayKwh, days.map(dayLabel).toList(), color: Brand.blue)),
          Panel(
            title: 'Weekly',
            child: _table(
                ['Week of', 'km', 'kWh', 'Rs'],
                [
                  for (final w in lastWeeks.reversed)
                    [dayLabel(w), f0(weeks[w]!.km), f1(weeks[w]!.outWh / 1000), f0(cost(weeks[w]!))]
                ]),
          ),
          Panel(
            title: 'Monthly',
            child: _table(
                ['Month', 'km', 'kWh', 'Saved Rs'],
                [
                  for (final m in lastMonths.reversed)
                    [
                      monthLabel(m),
                      f0(months[m]!.km),
                      f1(months[m]!.outWh / 1000),
                      f0(petrol(months[m]!) - cost(months[m]!))
                    ]
                ]),
          ),
          Panel(
            title: 'Trips',
            child: e.trips.isEmpty
                ? const Text('No trips yet.', style: TextStyle(color: Brand.muted))
                : Column(children: [
                    for (final t in e.trips.take(30)) _tripRow(t),
                  ]),
          ),
        ]);
      },
    );
  }

  Widget _table(List<String> head, List<List<String>> rows) {
    if (rows.isEmpty) return const Text('No data yet.', style: TextStyle(color: Brand.muted));
    TableRow row(List<String> c, {bool h = false}) => TableRow(children: [
          for (var i = 0; i < c.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(c[i],
                  textAlign: i == 0 ? TextAlign.left : TextAlign.right,
                  style: TextStyle(
                      fontSize: 12.5,
                      color: h ? Brand.muted : Brand.text,
                      fontWeight: h ? FontWeight.w600 : FontWeight.w500)),
            ),
        ]);
    return Table(
      columnWidths: const {0: FlexColumnWidth(1.6)},
      children: [row(head, h: true), ...rows.map((r) => row(r))],
    );
  }

  Widget _tripRow(Map<String, Object?> t) {
    final start = DateTime.fromMillisecondsSinceEpoch(t['start_t'] as int);
    final end = DateTime.fromMillisecondsSinceEpoch(t['end_t'] as int);
    final km = (t['km'] as num).toDouble(), ah = (t['ah'] as num).toDouble(), wh = (t['wh'] as num).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        const Icon(Icons.route, color: Brand.blue, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${dateTimeStr(start)} · ${durStr(end.difference(start))}', style: const TextStyle(fontSize: 13)),
            Text('SOC ${t['soc_start']}% → ${t['soc_end']}% · peak ${f0((t['max_a'] as num))} A',
                style: const TextStyle(color: Brand.muted, fontSize: 11)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${f1(km)} km', style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(km > 0.1 ? '${f0(wh / km)} Wh/km · ${f2(km / (ah <= 0 ? 1 : ah))} km/Ah' : '${f1(ah)} Ah',
              style: const TextStyle(color: Brand.muted, fontSize: 11)),
        ]),
      ]),
    );
  }
}
