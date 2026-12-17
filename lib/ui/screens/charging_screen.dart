import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../logic/engine.dart';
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
            child: ChargeCurveView(curve),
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
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => showSessionGraph(context, c),
                        child: Padding(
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
                          const SizedBox(width: 4),
                          const Icon(Icons.chevron_right, color: C.faint, size: 20),
                        ]),
                      ),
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


/// Graph of one charging session against the clock, like a phone's battery graph:
/// charge level (%), then pack voltage and charge current.
class ChargeCurveView extends StatelessWidget {
  final List<CurvePoint> curve;
  const ChargeCurveView(this.curve, {super.key});

  @override
  Widget build(BuildContext context) {
    if (curve.length < 2) {
      return const EmptyNote(Icons.show_chart, 'The graph appears a minute after charging starts.');
    }
    final t0 = curve.first.t;
    double hrs(DateTime t) => t.difference(t0).inSeconds / 3600.0;
    final soc = [for (final p in curve) FlSpot(hrs(p.t), p.soc.toDouble())];
    final v = [for (final p in curve) FlSpot(hrs(p.t), p.v)];
    final i = [for (final p in curve) FlSpot(hrs(p.t), p.i)];
    final span = math.max(1 / 60, soc.last.x);
    final iv = span / 4;
    String clock(double x) => hm(t0.add(Duration(seconds: (x * 3600).round())));
    Widget label(String s) => Padding(padding: const EdgeInsets.only(top: 6, bottom: 14), child: Text(s, style: tSmall));
    final first = curve.first, last = curve.last;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text('${first.soc}% → ${last.soc}%', style: numStyle(20, color: C.green, weight: FontWeight.w700)),
        const Spacer(),
        Text('${hm(first.t)} – ${hm(last.t)} · ${dur(last.t.difference(first.t))}', style: tSmall),
      ]),
      const SizedBox(height: 12),
      lineChart([soc], colors: const [C.green], minY: 0, maxY: 100, height: 200,
          bottom: clock, bottomInterval: iv, left: (y) => '${y.round()}%'),
      label('Charge level over time'),
      lineChart([v], colors: const [C.teal], bottom: clock, bottomInterval: iv, left: (y) => f0(y), height: 150),
      label('Pack voltage (V)'),
      lineChart([i], colors: const [C.blue], bottom: clock, bottomInterval: iv, left: (y) => f0(y), height: 150),
      label('Charge current (A)'),
    ]);
  }
}

/// Opens a past session's graph from the history list.
void showSessionGraph(BuildContext context, Map<String, Object?> c) {
  final start = (c['start_t'] as num?)?.toInt() ?? 0, end = (c['end_t'] as num?)?.toInt() ?? 0;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => FutureBuilder<List<CurvePoint>>(
        future: AppState.I.engine.sessionCurve(start, end),
        builder: (ctx, snap) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(18, 10, 18, 28), children: [
          Center(
            child: Container(
                width: 38, height: 4, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(2))),
          ),
          const SizedBox(height: 14),
          Text(dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(start)), style: tTitle),
          const SizedBox(height: 4),
          Text('${f1(((c['ah'] as num?) ?? 0).toDouble())} Ah · ${f2(((c['wh'] as num?) ?? 0).toDouble() / 1000)} kWh · '
              '${rs(((c['cost'] as num?) ?? 0).toDouble())}', style: tSmall),
          const SizedBox(height: 16),
          if (!snap.hasData)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
          else if (snap.data!.length < 2)
            const EmptyNote(Icons.show_chart, 'No samples were saved for this session.')
          else
            ChargeCurveView(snap.data!),
        ]),
      ),
    ),
  );
}
