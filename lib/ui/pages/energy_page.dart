import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/format.dart';
import '../../logic/battery_analysis.dart';
import '../../logic/engine.dart';
import '../drive/design.dart';
import '../drive/plots.dart';
import 'impact_page.dart';
import 'reach_page.dart';

/// Where the energy goes: the last kilometres, the days, the speeds and the hours.
class EnergyPage extends StatefulWidget {
  const EnergyPage({super.key});
  @override
  State<EnergyPage> createState() => _EnergyPageState();
}

class _EnergyPageState extends State<EnergyPage> {
  int km = 15, days = 14;

  @override
  Widget build(BuildContext context) => HistoryBuilder(builder: (context) {
        final a = AppState.I, e = a.engine;
        return SubPage(title: 'Energy', children: [
          LiveBuilder(builder: (_) => _recent(e)),
          _daily(e),
          _split(e),
          _speeds(e),
          _hours(e),
          _compare(e),
          Panel(
            title: 'Money and air',
            sub: 'What driving on electricity saves',
            onTap: () => go(context, const ImpactPage()),
            child: Builder(builder: (_) {
              final s = e.summarize(30);
              return Figs([
                Fig('Saved, 30 days', rs(math.max(0, s.saved)), size: 19),
                Fig('Petrol not burnt', f0(s.litres), unit: 'L', size: 19),
                Fig('CO₂ avoided', f0(math.max(0, s.co2SavedKg)), unit: 'kg', size: 19),
              ]);
            }),
          ),
        ]);
      });

  // ---------------------------------------------------------------- last kilometres

  Widget _recent(Engine e) {
    final n = math.min(e.recentUse.length, km * 2);
    final use = e.recentUse.sublist(e.recentUse.length - n);
    final avg = n < 4 ? null : use.reduce((x, y) => x + y) / n;
    final range = avg == null || avg <= 0 ? null : e.usableWh / avg;
    return Panel(
      title: 'The last kilometres',
      trailing: Choice<int>(items: const {5: '5', 15: '15', 50: '50 km'}, value: km, onChanged: (v) => setState(() => km = v)),
      child: n < 4
          ? const Blank(Icons.show_chart, 'The curve starts after 2 km of driving.')
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Figs([
                Fig('Average', f0(avg!), unit: 'Wh/km'),
                Fig('Range at this use', range == null ? '—' : f0(range), unit: 'km'),
                Fig('Compared to usual', e.whKmMeasured ? '${avg >= e.whPerKm ? '+' : '−'}${f0((avg / e.whPerKm - 1).abs() * 100)}' : '—', unit: '%'),
              ]),
              const SizedBox(height: 14),
              Plot(
                series: [
                  Serie('Wh per km', Hue.mBlue, [for (var i = 0; i < n; i++) (i + 1 - n) * 0.5], use, fill: true)
                ],
                height: 180,
                zero: true,
                fx: (v) => v == 0 ? 'now' : '${f1(v.abs()).replaceAll('.0', '')} km',
                readX: (v) => v > -0.3 ? 'now' : '${f1(-v)} km ago',
                fy: f0,
                idle: 'Wh per km, each half kilometre',
                refs: [RefLine(avg, 'average ${f0(avg)}')],
              ),
              if (use.any((v) => v < 0)) const Note('Below zero the car gave energy back: downhill or braking with the motor.'),
            ]),
    );
  }

  // ---------------------------------------------------------------- per day

  Widget _daily(Engine e) {
    final all = e.book.now?.days ?? const <SocDay>[];
    final by = {for (final d in all) d.day: d};
    final t = DateTime.now();
    final list = [for (var i = days - 1; i >= 0; i--) DateTime(t.year, t.month, t.day - i)];
    final used = [for (final d in list) (by[dayKey(d)]?.used ?? 0).toDouble()];
    final got = [for (final d in list) (by[dayKey(d)]?.charged ?? 0).toDouble()];
    final active = [for (final v in used.take(used.length - 1)) if (v > 0) v];
    return Panel(
      title: 'Battery used per day',
      sub: active.isEmpty ? null : 'On a normal day ${f0(active.reduce((x, y) => x + y) / active.length)}% of the battery',
      trailing: Choice<int>(items: const {14: '14', 30: '30 days'}, value: days, onChanged: (v) => setState(() => days = v)),
      child: Bars(
        key: ValueKey(days),
        up: used,
        down: got,
        upName: 'Used',
        downName: 'Charged',
        color: Hue.mBlue,
        downColor: Hue.mGreen,
        labels: [for (final d in list) days > 14 ? '${d.day}' : dowLabel(d).substring(0, 2)],
        names: [for (final d in list) '${dowLabel(d)} ${dayLabel(d)}'],
        fmt: (v) => '${f0(v)}%',
        height: 170,
      ),
    );
  }

  // ---------------------------------------------------------------- where it went

  Widget _split(Engine e) {
    final s = e.energySplit(30);
    return Panel(
      title: 'Where the energy went',
      sub: 'Trips of the last 30 days',
      child: s.all <= 0
          ? const Blank(Icons.donut_large, 'Shown after the first trips with a GPS route.')
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SplitBar([
                ('Rolling on the tyres', s.tyres, Hue.mBlue),
                ('Pushing the air', s.air, Hue.mViolet),
                ('Lost in the brakes', s.brakes, Hue.mAmber),
                ('Standing with the car on', s.standing, Hue.mRed),
                ('Motor, gearbox, hills', s.rest, Hue.mGrey),
              ], fmt: (v) => v >= 1000 ? '${f1(v / 1000)} kWh' : '${f0(v)} Wh'),
              const SizedBox(height: 6),
              Line('Won back by the motor', '${f1(s.regen / 1000)} kWh, ${f0(s.regen / (s.all + s.regen) * 100)}%', mark: Hue.mGreen),
              const Note('The total and the standing part are measured. Tyres, air and brakes are worked out from the speed '
                  'for a car of 900 kg with driver, the grey part is what remains.'),
            ]),
    );
  }

  // ---------------------------------------------------------------- by speed

  Widget _speeds(Engine e) {
    final rows = [for (var i = 0; i < 5; i++) (i, e.binWhKm(i), e.rangeAtBin(i))];
    final top = rows.fold<double>(1, (m, r) => math.max(m, r.$2 ?? 0));
    final known = rows.where((r) => r.$2 != null).toList();
    int? best;
    for (final r in known) {
      if (best == null || r.$2! < rows[best].$2!) best = r.$1;
    }
    return Panel(
      title: 'Use and range by speed',
      trailing: Tag('Can I reach it?', icon: Icons.near_me_outlined, color: C.blue, onTap: () => go(context, const ReachPage())),
      child: known.isEmpty
          ? const Blank(Icons.speed, 'After 3 km at a speed, its real consumption shows here.')
          : Column(children: [
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    SizedBox(width: 74, child: Text('${Engine.binLabels[r.$1]} km/h', style: dSub.copyWith(color: C.text))),
                    Expanded(child: r.$2 == null ? Text('learning', style: dSub.copyWith(color: C.faint)) : Bar(r.$2! / top, color: r.$1 == best ? Hue.mGreen : Hue.mBlue, height: 12)),
                    SizedBox(width: 74, child: Text(r.$2 == null ? '' : '${f0(r.$2!)} Wh/km', textAlign: TextAlign.right, style: dSub)),
                    SizedBox(width: 62, child: Text(r.$3 == null ? '' : '${f0(r.$3!)} km', textAlign: TextAlign.right, style: dNum(15.5))),
                  ]),
                ),
              const Note('Measured on this car. The distance is what today\'s charge gives at that speed; green is the most economical.'),
            ]),
    );
  }

  // ---------------------------------------------------------------- when

  (int, int)? _slot;
  Widget _hours(Engine e) {
    final u = e.book.now?.useByHour;
    var top = 0.0;
    for (final d in u ?? const <List<double>>[]) {
      for (final v in d) {
        top = math.max(top, v);
      }
    }
    if (u == null || top <= 0) return const SizedBox();
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final s = _slot;
    return Panel(
      title: 'When the car uses energy',
      sub: s == null
          ? 'Average % of the battery per hour of the week'
          : '${names[s.$1]} ${two(s.$2)}:00–${two((s.$2 + 1) % 24)}:00: ${f1(u[s.$1][s.$2])}% of the battery',
      child: HeatGrid(
        rows: 7,
        cols: 24,
        rowHeight: 20,
        left: 34,
        selected: s,
        rowName: (r) => names[r],
        colName: (c) => c % 6 == 0 ? '${two(c)}:00' : null,
        color: (r, c) => u[r][c] <= 0 ? null : Color.lerp(Hue.mBlue.withValues(alpha: 0.18), Hue.mBlue, math.sqrt(u[r][c] / top)),
        onTap: (r, c) => setState(() => _slot = (r, c)),
      ),
    );
  }

  // ---------------------------------------------------------------- then and now

  Widget _compare(Engine e) {
    final now = e.summarize(30), old = e.summarize(30, skip: 30);
    if (now.km < 1) return const SizedBox();
    String diff(double a, double b) => b < 1 ? '' : '${a >= b ? '+' : '−'}${f0((a / b - 1).abs() * 100)}% to the 30 days before';
    return Panel(
      title: 'Last 30 days',
      child: Figs(cols: 2, [
        Fig('Driven', thousands(now.km), unit: 'km', note: diff(now.km, old.km)),
        Fig('Energy', f1(now.kwh), unit: 'kWh', note: diff(now.kwh, old.kwh)),
        Fig('Average use', now.km > 0.5 ? f0(now.whPerKm) : '—', unit: 'Wh/km', note: old.km > 5 ? diff(now.whPerKm, old.whPerKm) : ''),
        Fig('Cost per km', now.km > 0.5 ? f2(now.rsPerKm) : '—', unit: 'Rs'),
      ]),
    );
  }
}
