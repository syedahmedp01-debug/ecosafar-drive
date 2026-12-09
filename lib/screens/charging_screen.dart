import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../app_state.dart';
import '../charts.dart';
import '../main.dart' show TopBar;
import '../theme.dart';

class ChargingScreen extends StatelessWidget {
  const ChargingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: a.engine,
      builder: (context, _) {
        final e = a.engine, d = e.d;
        final curve = e.chgCurve;
        final t0 = curve.isEmpty ? DateTime.now() : curve.first.t;
        double mins(DateTime t) => t.difference(t0).inSeconds / 60.0;
        final vSpots = [for (final p in curve) FlSpot(mins(p.t), p.v)];
        final iSpots = [for (final p in curve) FlSpot(mins(p.t), p.i)];
        final span = vSpots.isEmpty ? 0.0 : vSpots.last.x;
        final interval = span <= 0 ? 1.0 : (span / 5).ceilToDouble();

        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          const TopBar('Charging'),
          if (e.charging && d != null)
            Panel(
              title: 'Charging now',
              trailing: Text(durStr(d.t.difference(e.chgStart!)), style: const TextStyle(color: Brand.green)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Text(f1(e.chgAh),
                      style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: Brand.green)),
                  const SizedBox(width: 6),
                  Text('Ah added  of ~${f0(e.expectedTotalAh)} Ah expected',
                      style: const TextStyle(color: Brand.muted)),
                ]),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: d.soc / 100,
                    minHeight: 10,
                    backgroundColor: Brand.line,
                    color: Brand.green,
                  ),
                ),
                const SizedBox(height: 4),
                Text('SOC ${e.chgSoc0}% → ${d.soc}%', style: const TextStyle(color: Brand.muted, fontSize: 12)),
                const SizedBox(height: 12),
                MetricRow([
                  Metric('Current', f1(d.current), 'A', color: Brand.green),
                  Metric('Voltage', f1(d.voltage), 'V'),
                  Metric('Energy in', f2(e.chgWh / 1000), 'kWh'),
                ]),
                const SizedBox(height: 10),
                MetricRow([
                  Metric('To full', f0(e.toFullAh), 'Ah'),
                  Metric('Time left', e.etaMin == null ? '—' : durStr(Duration(minutes: e.etaMin!.round())), ''),
                  Metric('Batt temp', d.battTemp == null ? 'N/A' : f1(d.battTemp!), d.battTemp == null ? '' : '°C',
                      color: d.battTemp == null ? Brand.warn : null),
                ]),
                const Note('Time left slows near the end because the charger tapers the current (CV stage).'),
              ]),
            )
          else
            Panel(
              title: 'Not charging',
              child: e.charges.isEmpty
                  ? const Text('Plug in the charger. A session starts automatically and is saved when it ends.',
                      style: TextStyle(color: Brand.muted))
                  : _summary(e.charges.first),
            ),
          Panel(
            title: e.charging ? 'This session · voltage (V)' : 'Last session · voltage (V)',
            child: lines([vSpots], bottom: (v) => '${v.round()}m', bottomInterval: interval),
          ),
          Panel(
            title: e.charging ? 'This session · current (A)' : 'Last session · current (A)',
            child: lines([iSpots], colors: const [Brand.blue], bottom: (v) => '${v.round()}m', bottomInterval: interval),
          ),
          Panel(
            title: 'History',
            child: e.charges.isEmpty
                ? const Text('No sessions yet.', style: TextStyle(color: Brand.muted))
                : Column(children: [for (final c in e.charges.take(30)) _row(c)]),
          ),
        ]);
      },
    );
  }

  Widget _summary(Map<String, Object?> c) {
    final s = DateTime.fromMillisecondsSinceEpoch(c['start_t'] as int);
    final en = DateTime.fromMillisecondsSinceEpoch(c['end_t'] as int);
    return Column(children: [
      InfoLine('Last session', '${dateTimeStr(s)} · ${durStr(en.difference(s))}'),
      InfoLine('Added', '${f1((c['ah'] as num))} Ah · ${f2((c['wh'] as num) / 1000)} kWh', color: Brand.green),
      InfoLine('SOC', '${c['soc_start']}% → ${c['soc_end']}%'),
      InfoLine('Pack voltage', '${f1(c['v_start'] as num)} → ${f1(c['v_end'] as num)} V'),
      InfoLine('Peak current / temp', '${f0(c['max_a'] as num)} A · ${f0(c['max_temp'] as num)} °C'),
    ]);
  }

  Widget _row(Map<String, Object?> c) {
    final s = DateTime.fromMillisecondsSinceEpoch(c['start_t'] as int);
    final en = DateTime.fromMillisecondsSinceEpoch(c['end_t'] as int);
    final full = c['full'] == 1;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Icon(full ? Icons.battery_full : Icons.battery_charging_full, color: full ? Brand.green : Brand.muted, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${dateTimeStr(s)} · ${durStr(en.difference(s))}', style: const TextStyle(fontSize: 13)),
            Text('SOC ${c['soc_start']}% → ${c['soc_end']}%${full ? ' · full' : ''}',
                style: const TextStyle(color: Brand.muted, fontSize: 11)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${f1(c['ah'] as num)} Ah', style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('${f2((c['wh'] as num) / 1000)} kWh', style: const TextStyle(color: Brand.muted, fontSize: 11)),
        ]),
      ]),
    );
  }
}
