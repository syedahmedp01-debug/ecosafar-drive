import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/format.dart';
import '../../core/mathx.dart';
import '../../logic/battery_analysis.dart';
import '../../logic/engine.dart';
import '../drive/design.dart';
import '../drive/plots.dart';

class HealthPage extends StatelessWidget {
  const HealthPage({super.key});
  @override
  Widget build(BuildContext context) => const SubPage(title: 'Battery health', children: [HealthSheet()]);
}

/// Health three ways (measured, what the BMS claims, what is normal for its age), capacity tests,
/// the false 100 % and the life ahead.
class HealthSheet extends StatelessWidget {
  const HealthSheet({super.key});

  @override
  Widget build(BuildContext context) => HistoryBuilder(builder: (context) {
        final a = AppState.I, e = a.engine, cfg = a.cfg, b = e.book.now;
        final cloud = a.cloud.battery?['health'];
        final ch = e.d == null && cloud is Map ? cloud : const {};
        double? cn(String k) => ch[k] is num ? (ch[k] as num).toDouble() : null;
        final owner = e.ownerSoh, measured = e.sohPct ?? cn('soh');
        final h = b?.health;
        final shown = owner?.value ?? measured;
        final bms = h?.bms ?? (e.d?.soh ?? 0);
        final expected = h?.expected ?? cn('expected');
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(shown == null ? '—' : f0(shown), style: dNum(62)),
                Padding(padding: const EdgeInsets.only(left: 3, bottom: 6), child: Text('%', style: dNum(24, color: C.muted))),
                const SizedBox(width: 16),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Text(
                        shown == null
                            ? 'Not measured yet'
                            : (owner != null
                                ? 'Set by EcoSafar${measured != null ? '. Measured by the app: ${f0(measured)}%' : ''}'
                                : 'Measured: ${f0(e.capacityAh ?? cn('capacity_ah') ?? 0)} of ${f0(cfg.ratedAh)} Ah'),
                        style: dBody.copyWith(fontWeight: FontWeight.w600)),
                  ),
                ),
              ]),
              if (owner != null && owner.reason.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Reason: ${owner.reason}', style: dSub)),
              const SizedBox(height: 18),
              _Scale([
                if (measured != null) ('Measured', measured, Hue.mGreen),
                if (bms > 0) ('BMS says', bms.toDouble(), Hue.mBlue),
                if (expected != null) ('Normal for its age', expected, Hue.mViolet),
              ]),
              Note(measured == null
                  ? 'Measured by itself: charge the battery completely once, then drive it down to about 15% on that charge.'
                  : 'Measured means counted: every ampere between a complete charge and nearly empty. The BMS only counts cycles, so it says 100% for a long time.'),
            ]),
          ),
          _Capacity(e, b),
          if (b != null && b.soc.falseFull.isNotEmpty) _FalseFulls(b),
          _Life(e, h),
          _Resistance(e),
          _Balance(e),
        ]);
      });
}

/// Several percentages on one scale, each with its name.
class _Scale extends StatelessWidget {
  final List<(String, double, Color)> p;
  const _Scale(this.p);
  @override
  Widget build(BuildContext context) {
    if (p.isEmpty) return const SizedBox();
    final k = MediaQuery.textScalerOf(context).scale(10) / 10, value = 46.0 * k + 6;
    return LayoutBuilder(builder: (context, box) {
      final below = box.maxWidth < 290 * k, name = below ? 0.0 : 122.0 * k + 6; // no room beside the name: the bar goes below it
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final x in p) ...[
          if (below) Padding(padding: const EdgeInsets.only(top: 6), child: Text(x.$1, style: dSub.copyWith(color: C.text))),
          Padding(
            padding: EdgeInsets.symmetric(vertical: below ? 2 : 6),
            child: Row(children: [
              if (!below) SizedBox(width: name, child: Text(x.$1, style: dSub.copyWith(color: C.text))),
              Expanded(child: Bar((x.$2 - 60) / 40, color: x.$3, height: 10)),
              SizedBox(width: value, child: Text('${f0(x.$2)}%', textAlign: TextAlign.right, style: dNum(15.5))),
            ]),
          ),
        ],
        Row(children: [
          SizedBox(width: name),
          Text('60%', style: dTiny),
          const Spacer(),
          Text('80%', style: dTiny),
          const Spacer(),
          Text('100%', style: dTiny),
          SizedBox(width: value),
        ]),
      ]);
    });
  }
}

class _Capacity extends StatelessWidget {
  final Engine e;
  final BatteryAnalysis? b;
  const _Capacity(this.e, this.b);
  @override
  Widget build(BuildContext context) {
    final cfg = AppState.I.cfg, cap = b?.capacity;
    final tests = cap?.tests ?? const <CapTest>[];
    final conf = switch (cap?.confidence) { 'high' => 'High confidence', 'medium' => 'Medium confidence', _ => 'Not measured yet' };
    return Panel(
      title: 'Real capacity',
      trailing: Tag(conf, color: cap?.confidence == 'high' ? Hue.mGreen : (cap?.confidence == 'medium' ? Hue.mAmber : C.muted)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Figs([
          Fig('Holds', e.capacityAh == null ? '—' : f0(e.capacityAh!), unit: 'Ah'),
          Fig('At least', cap?.minAh == null ? '—' : f0(cap!.minAh!), unit: 'Ah'),
          Fig('Sold as', f0(cfg.ratedAh), unit: 'Ah'),
        ]),
        if (tests.length >= 2) ...[
          const SizedBox(height: 16),
          Plot(
            clock: true,
            height: 150,
            series: [Serie('Ah', Hue.mGreen, [for (final t in tests) t.to.toDouble()], [for (final t in tests) t.ah])],
            marks: [for (final t in tests) Mark(t.to.toDouble(), t.ah, Hue.mGreen)],
            minY: math.min(cfg.ratedAh * 0.8, tests.map((t) => t.ah).reduce(math.min) - 8),
            maxY: cfg.ratedAh * 1.03,
            refs: [RefLine(cfg.ratedAh, 'sold as ${f0(cfg.ratedAh)}'), RefLine(cfg.ratedAh * 0.8, '80%')],
            idle: 'Each measurement, Ah',
          ),
        ],
        const SizedBox(height: 6),
        for (final t in tests.reversed.take(4))
          Line(dayLabel(DateTime.fromMillisecondsSinceEpoch(t.to)), '${f0(t.ah)} Ah',
              sub: '${f0(t.minAh)} Ah taken out from full down to ${t.socEnd}%, ${f1(t.wh / 1000)} kWh'),
        if (tests.isEmpty)
          Blank(Icons.straighten,
              'Needs one complete charge followed by driving down to about 15%.${cap?.deepest != null ? ' Deepest so far: ${cap!.deepest}%.' : ''}'),
      ]),
    );
  }
}

class _FalseFulls extends StatelessWidget {
  final BatteryAnalysis b;
  const _FalseFulls(this.b);
  @override
  Widget build(BuildContext context) => Panel(
        title: 'When the BMS was wrong',
        sub: '100% shown while the battery was not full',
        fold: 'false_full',
        child: Column(children: [
          for (final f in b.soc.falseFull.reversed.take(8))
            Line(dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(f.t)), '${f.shown}% was ${f.real}%',
                mark: Hue.mAmber, sub: f.cellMax > 0 ? 'Highest cell ${f3(f.cellMax)} V, lowest ${f3(f.cellMin)} V' : null),
          const Note('One cell reaches the top first and the BMS stops the charger. Percentage, range and costs in this app are counted, so they stay right.'),
        ]),
      );
}

class _Life extends StatelessWidget {
  final Engine e;
  final HealthView? h;
  const _Life(this.e, this.h);
  @override
  Widget build(BuildContext context) {
    final life = e.cyclesLeft, perDay = e.cyclesPerDay;
    final years = h?.yearsLeft;
    return Panel(
      title: 'Life ahead',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Figs([
          Fig('Until 80% health', years == null ? '—' : (years >= 15 ? '15+' : f1(years)), unit: 'years'),
          Fig('Full cycles used', f0(e.cyclesUsed)),
          Fig('Cycles left', thousands(life.cycles)),
        ]),
        const SizedBox(height: 10),
        Line('Energy delivered', '${thousands(e.totalOutWh / 1000)} kWh'),
        Line('Won back by braking', '${f1(e.totalRegenWh / 1000)} kWh'),
        Line('Your use', perDay > 0 ? 'one full cycle every ${f1(1 / perDay)} days' : 'learning'),
        if (h?.ageYears != null) Line('In use for', h!.ageYears! < 1 ? '${f0(h!.ageYears! * 12)} months' : '${f1(h!.ageYears!)} years'),
        Note('${life.basis}. The years also count ageing by time, about ${f1(kFadeYear)}% a year.'),
      ]),
    );
  }
}

class _Resistance extends StatelessWidget {
  final Engine e;
  const _Resistance(this.e);
  @override
  Widget build(BuildContext context) {
    final d = e.irDaily;
    return Panel(
      title: 'Pack resistance over time',
      trailing: e.packIrMilli == null ? null : Text('${f1(e.packIrMilli!)} mΩ', style: dNum(17)),
      child: d.length < 2
          ? Blank(Icons.show_chart, e.ir.isEmpty ? 'Measured from quick changes of the current while driving.' : '${e.ir.length} measurements so far. The curve starts after two days.')
          : Column(children: [
              Plot(
                clock: true,
                height: 150,
                series: [Serie('mΩ', Hue.mViolet, [for (final p in d) p.key.millisecondsSinceEpoch.toDouble()], [for (final p in d) p.value])],
                refs: d.length > 6 ? [RefLine(median([for (final p in d) p.value]), 'usual')] : const [],
                fy: f1,
                idle: 'Milliohm at 25 °C, middle of each day',
              ),
              const Note('A slow rise over months is ageing. A sudden jump usually means a loose bolt.'),
            ]),
    );
  }
}

class _Balance extends StatelessWidget {
  final Engine e;
  const _Balance(this.e);
  @override
  Widget build(BuildContext context) {
    final cfg = AppState.I.cfg;
    final days = e.daily.take(30).toList().reversed.toList();
    final v = [for (final r in days) ((r['max_delta'] as num?) ?? 0).toDouble()];
    return Panel(
      title: 'Balance of the cells',
      sub: 'Largest difference at rest, each day',
      child: Bars(
        up: v,
        labels: [for (final r in days) '${dayFromKey(r['day'] as String).day}'],
        names: [for (final r in days) dayLabel(dayFromKey(r['day'] as String))],
        color: Hue.mBlue,
        tint: (i) => v[i] > cfg.deltaAlertMv ? Hue.mAmber : Hue.mBlue,
        fmt: (x) => f0(x),
        ref: v.any((x) => x > cfg.deltaAlertMv * 0.6) ? RefLine(cfg.deltaAlertMv, 'limit ${f0(cfg.deltaAlertMv)} mV') : null,
        read: (i) => '${dayLabel(dayFromKey(days[i]['day'] as String))}: ${f0(v[i])} mV',
      ),
    );
  }
}
