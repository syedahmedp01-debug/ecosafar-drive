import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../app_state.dart';
import '../charts.dart';
import '../main.dart' show TopBar;
import '../theme.dart';

class HealthScreen extends StatelessWidget {
  const HealthScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: a.engine,
      builder: (context, _) {
        final e = a.engine, s = a.settings, d = e.d;
        final soh = e.sohPct;
        final sohColor = soh == null ? Brand.muted : (soh >= 90 ? Brand.green : (soh >= 80 ? Brand.warn : Brand.danger));

        // capacity history
        final cap = e.capPts;
        final capT0 = cap.isEmpty ? 0 : cap.first['t'] as int;
        final capSpots = [
          for (final r in cap)
            FlSpot(((r['t'] as int) - capT0) / 86400000.0, (r['ah'] as num).toDouble())
        ];

        // resistance trend
        final irD = e.irDaily;
        final irT0 = irD.isEmpty ? DateTime.now() : irD.first.key;
        final irSpots = [for (final p in irD) FlSpot(p.key.difference(irT0).inDays.toDouble(), p.value)];

        // per-cell resistance
        final cellIr = e.cellIrMilli;
        final med = median(cellIr);
        final weak = {for (var i = 0; i < cellIr.length; i++) if (med > 0 && cellIr[i] > med * 1.3) i};

        final life = e.cyclesLeft;

        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          const TopBar('Health'),
          Panel(
            title: 'State of health',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text(soh == null ? '—' : '${f0(soh)}%',
                    style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: sohColor)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      e.capacityAh == null
                          ? 'Not measured yet'
                          : '${f0(e.capacityAh!)} Ah of ${f0(s.ratedAh)} Ah rated',
                      style: const TextStyle(color: Brand.muted)),
                ),
              ]),
              if (d != null) InfoLine('BMS reported SOH', '${d.soh}%'),
              const Note('Measured by the app when you drive from full down to about 7% (lowest cell near 3.00 V '
                  'at light load), or charge from there to full. One deep cycle a month keeps it up to date. '
                  'Accuracy about ±5%.'),
            ]),
          ),
          Panel(
            title: 'Measured capacity (Ah) over days',
            child: capSpots.length < 2
                ? Text(
                    cap.isEmpty
                        ? 'Needs at least one deep cycle.'
                        : '1 measurement: ${f0((cap.first['ah'] as num))} Ah (${cap.first['method']})',
                    style: const TextStyle(color: Brand.muted))
                : lines([capSpots], dots: true, bottom: (v) => 'd${v.round()}'),
          ),
          Panel(
            title: 'Pack internal resistance',
            trailing: Text(e.packIrMilli == null ? '' : '${f1(e.packIrMilli!)} mΩ now',
                style: const TextStyle(color: Brand.green, fontSize: 12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              irSpots.length < 2
                  ? Text(
                      e.ir.isEmpty
                          ? 'Measured automatically from sudden load changes while driving (≥30 A step).'
                          : '${e.ir.length} measurements so far. The trend chart appears after 2 days of driving.',
                      style: const TextStyle(color: Brand.muted))
                  : lines([irSpots], dots: true, bottom: (v) => 'd${v.round()}', left: (v) => f0(v)),
              const Note('Includes cells, busbars, BMS and cables. A steady rise over months means ageing or a loose '
                  'connection. A sudden jump means check the busbar bolts.'),
            ]),
          ),
          Panel(
            title: 'Cell internal resistance (mΩ)',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              bars(cellIr, [for (var i = 0; i < cellIr.length; i++) '${i + 1}'],
                  color: Brand.blue, highlight: weak, left: (v) => v.toStringAsFixed(1)),
              if (weak.isNotEmpty)
                Note('Cell ${weak.map((i) => i + 1).join(', ')} is more than 30% above the others. '
                    'Check its busbar torque first, then watch it.', color: Brand.warn)
              else if (cellIr.isNotEmpty)
                const Note('All cells are within 30% of each other.'),
            ]),
          ),
          if (d != null)
            Panel(
              title: 'Balance-wire resistance (from BMS, Ω)',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var i = 0; i < d.leadRes.length; i++)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(color: Brand.bg, borderRadius: BorderRadius.circular(6)),
                      child: Text('${i + 1}: ${f3(d.leadRes[i])}',
                          style: TextStyle(fontSize: 11, color: d.leadRes[i] > 0.3 ? Brand.warn : Brand.text)),
                    ),
                ]),
                const Note('This is the sense-wire resistance, not cell health. A high value means a loose balance lead.'),
              ]),
            ),
          Panel(
            title: 'Cycle life',
            child: Column(children: [
              InfoLine('BMS cycle count', d == null ? '—' : '${d.cycles}'),
              InfoLine('Full cycles measured by app', f1(e.efc)),
              InfoLine('Energy delivered', '${f0(e.totalOutWh / 1000)} kWh'),
              InfoLine('Expected cycles left (to 80% health)', f0(life.cycles), color: Brand.green),
              InfoLine('At one cycle per day', '≈ ${f1(life.cycles / 365)} years'),
              Note(life.basis),
            ]),
          ),
        ]);
      },
    );
  }
}
