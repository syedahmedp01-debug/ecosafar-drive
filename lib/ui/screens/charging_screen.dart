import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

class ChargingScreen extends StatelessWidget {
  const ChargingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: Listenable.merge([a.engine, a.cloud]),
      builder: (context, _) {
        final e = a.engine, d = e.d, cfg = a.cfg;
        final curve = e.chgCurve;
        final t0 = curve.isEmpty ? DateTime.now() : curve.first.t;
        double mins(DateTime t) => t.difference(t0).inSeconds / 60.0;
        final v = [for (final p in curve) FlSpot(mins(p.t), p.v)];
        final i = [for (final p in curve) FlSpot(mins(p.t), p.i)];
        final span = v.isEmpty ? 0.0 : v.last.x;
        final iv = span <= 0 ? 1.0 : math.max(1.0, (span / 5).ceilToDouble());
        final recent = e.charges.take(30).toList();
        final kwh30 = recent.fold<double>(0, (s, c) => s + ((c['wh'] as num?) ?? 0).toDouble() / 1000);
        final cost30 = recent.fold<double>(0, (s, c) => s + ((c['cost'] as num?) ?? 0).toDouble());
        final s30 = e.summarize(30);
        final eff = s30.inWh > 1000 ? s30.outWh / s30.inWh * 100 : null;
        return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
          const Text('Charging', style: tHeader),
          const SizedBox(height: 12),
          if (e.charging && d != null) ...[
            Box(
              accent: C.green,
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [C.card2, C.card]),
              title: 'Charging now',
              trailing: Pill(dur(d.t.difference(e.chgStart!)), color: C.green, icon: Icons.timer_outlined),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${d.soc}%', style: numStyle(48, color: C.green, weight: FontWeight.w700)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                          e.etaMin == null ? 'Topping up' : 'Full in ≈ ${dur(Duration(minutes: e.etaMin!.round()))}',
                          style: tTitle),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Meter(d.soc / 100, height: 12),
                const SizedBox(height: 6),
                Text('Started at ${e.chgSoc0}% · ${hm(e.chgStart!)}', style: tSmall),
                const SizedBox(height: 16),
                StatGrid([
                  Stat('Added', f1(e.chgAh), 'Ah', color: C.green),
                  Stat('To full', f0(e.toFullAh), 'Ah'),
                  Stat('Expected total', f0(e.expectedTotalAh), 'Ah'),
                  Stat('Current', f1(d.current), 'A'),
                  Stat('Power', f2(d.powerKw), 'kW'),
                  Stat('Voltage', f1(d.voltage), 'V'),
                  Stat('Energy in', f2(e.chgWh / 1000), 'kWh'),
                  Stat('Cost so far', rs(e.chgWh / 1000 / cfg.chargerEff * cfg.kwhPrice), ''),
                  Stat('Battery', d.battTemp == null ? 'N/A' : f0(d.battTemp!), d.battTemp == null ? '' : '°C',
                      color: d.battTemp == null ? C.warn : (d.battTemp! > 45 ? C.danger : null)),
                ]),
                const Hint('Time to full slows near the end because the charger tapers its current (CV stage).'),
              ]),
            ),
          ] else
            Box(
              child: Row(children: [
                const Icon(Icons.power_outlined, color: C.muted, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    d == null
                        ? (a.cloud.hasCar && a.cloud.status?['mode'] == 'Charging'
                            ? 'The car is charging now (reported ${ago(a.cloud.seen)} by ${a.cloud.via}).'
                            : 'This phone is not connected to the car. Sessions recorded by the car\'s other phones are listed below.')
                        : 'Not charging. Plug in the charger and the session is recorded automatically.',
                    style: tBody,
                  ),
                ),
              ]),
            ),
          Box(
            title: e.charging ? 'This session' : 'Last session',
            child: Column(children: [
              lineChart([v], colors: const [C.green], bottom: (x) => '${x.round()}m', bottomInterval: iv, left: (y) => f0(y)),
              const SizedBox(height: 6),
              const Row(children: [Text('Pack voltage (V)', style: tSmall)]),
              const SizedBox(height: 16),
              lineChart([i], colors: const [C.blue], bottom: (x) => '${x.round()}m', bottomInterval: iv, left: (y) => f0(y)),
              const SizedBox(height: 6),
              const Row(children: [Text('Charge current (A)', style: tSmall)]),
            ]),
          ),
          Box(
            title: 'Last 30 sessions',
            child: StatGrid([
              Stat('Sessions', '${recent.length}', ''),
              Stat('Energy', f1(kwh30), 'kWh'),
              Stat('Cost', rs(cost30), ''),
              Stat('Per session', recent.isEmpty ? '—' : f1(kwh30 / recent.length), 'kWh'),
              Stat('Round-trip', eff == null ? '—' : f0(eff), '%'),
              Stat('Price', f0(cfg.kwhPrice), 'Rs/kWh'),
            ]),
          ),
          Box(
            title: 'History',
            child: recent.isEmpty
                ? const EmptyNote(Icons.ev_station_outlined, 'No charging sessions yet.')
                : Column(children: [
                    for (final c in recent)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(color: C.green.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                            child: Icon(c['full'] == 1 ? Icons.battery_full : Icons.battery_charging_full, color: C.green, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(c['start_t'] as int)),
                                  style: tBody.copyWith(fontWeight: FontWeight.w600)),
                              Text(
                                  '${dur(Duration(milliseconds: (c['end_t'] as int) - (c['start_t'] as int)))} · '
                                  'SOC ${c['soc_start']}→${c['soc_end']}%${c['full'] == 1 ? ' · full' : ''}',
                                  style: tSmall),
                            ]),
                          ),
                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text('${f1(((c['ah'] as num?) ?? 0).toDouble())} Ah', style: numStyle(16)),
                            Text(rs(((c['cost'] as num?) ?? 0).toDouble()), style: tSmall),
                          ]),
                        ]),
                      ),
                  ]),
          ),
          if (a.cloud.otherCharges.isNotEmpty)
            Box(
              title: 'Recorded by the car\'s other phones',
              child: Column(children: [
                for (final c in a.cloud.otherCharges.take(30))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      const Icon(Icons.cloud_outlined, color: C.blue, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(((c['start'] as num?) ?? 0).toInt())),
                              style: tBody.copyWith(fontWeight: FontWeight.w600)),
                          Text(
                              'SOC ${c['soc_start'] ?? '—'}→${c['soc_end'] ?? '—'}%'
                              '${'${c['via'] ?? ''}'.isEmpty ? '' : ' · by ${c['via']}'}',
                              style: tSmall),
                        ]),
                      ),
                      Text('${f1(((c['ah'] as num?) ?? 0).toDouble())} Ah', style: numStyle(16)),
                    ]),
                  ),
              ]),
            ),
        ]);
      },
    );
  }
}
