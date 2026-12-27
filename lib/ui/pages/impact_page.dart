import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/format.dart';
import '../../logic/battery_analysis.dart' show kGridCo2, kPetrolCo2;
import '../../logic/engine.dart';
import '../drive/design.dart';
import '../drive/plots.dart';

/// Money and air: what this car saves against the petrol car it was, with every assumption shown.
class ImpactPage extends StatelessWidget {
  const ImpactPage({super.key});

  @override
  Widget build(BuildContext context) => HistoryBuilder(builder: (context) {
        final a = AppState.I, e = a.engine, cfg = a.cfg;
        final all = e.summarize(0), months = e.months(6);
        final co2 = math.max(0.0, all.co2SavedKg);
        final days = all.days;
        final pay = e.paybackMonths;
        final done = cfg.conversionCost > 0 ? all.saved / cfg.conversionCost : null;
        return SubPage(title: 'Money and air', children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Saved since this phone records', style: dSub),
              const SizedBox(height: 8),
              FittedBox(child: Text(rs(math.max(0, all.saved)), style: dNum(46))),
              const SizedBox(height: 8),
              Text(
                  all.km < 1
                      ? 'Drive a little: the comparison needs kilometres.'
                      : '${thousands(all.km)} km cost ${rs(all.cost)} in electricity. The petrol car would have needed ${rs(all.petrolCost)}.',
                  style: dBody),
              if (done != null) ...[
                const SizedBox(height: 18),
                Row(children: [
                  Expanded(child: Text('Conversion paid back', style: dBody.copyWith(fontWeight: FontWeight.w600))),
                  Text('${f0(math.max(0, done) * 100)}%', style: dNum(17)),
                ]),
                const SizedBox(height: 8),
                Bar(done, color: Hue.mGreen, height: 12),
                const SizedBox(height: 7),
                Text(
                    pay == null
                        ? 'Of ${rs(cfg.conversionCost)}. The forecast needs a few days of driving.'
                        : 'Of ${rs(cfg.conversionCost)}. At your pace: ${f0(pay)} months in total.',
                    style: dSub),
              ],
            ]),
          ),
          Panel(
            title: 'Saved per month',
            child: Bars(
              up: [for (final m in months) math.max(0, m.$2.saved)],
              labels: [for (final m in months) monthLabel(m.$1).substring(0, 3)],
              names: [for (final m in months) monthLabel(m.$1)],
              color: Hue.mGreen,
              fmt: (v) => v >= 1000 ? '${f1(v / 1000)}k' : f0(v),
              read: (i) => '${monthLabel(months[i].$1)}: ${rs(math.max(0, months[i].$2.saved))}, ${thousands(months[i].$2.km)} km',
            ),
          ),
          Panel(
            title: 'Cleaner air',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Figs(cols: 2, [
                Fig('CO₂ avoided', co2 >= 1000 ? f2(co2 / 1000) : f0(co2), unit: co2 >= 1000 ? 'tonnes' : 'kg', size: 30),
                Fig('Petrol not burnt', f0(all.litres), unit: 'litres', size: 30),
              ]),
              const SizedBox(height: 16),
              _Trees(co2, days),
              const SizedBox(height: 14),
              SplitBar([
                ('Still made in power stations', all.gridKwh * kGridCo2, Hue.mGrey),
                ('Avoided', co2, Hue.mGreen),
              ], fmt: (v) => '${f0(v)} kg'),
              const Note('And nothing at all comes out of the car itself in the streets you drive through.'),
            ]),
          ),
          Panel(
            title: 'How this is worked out',
            fold: 'impact_how',
            open: false,
            child: Column(children: [
              Line('Electricity', '${f0(cfg.kwhPrice)} Rs per unit'),
              Line('Petrol', '${f0(cfg.petrolPrice)} Rs per litre'),
              Line('Petrol car', '${f1(cfg.petrolKmL)} km per litre'),
              Line('Charger', '${f0(cfg.chargerEff * 100)}% of the mains power reaches the battery'),
              const Line('CO₂ of petrol', '2.31 kg per litre'),
              const Line('CO₂ of the grid in Pakistan', 'about 0.45 kg per unit'),
              const Note('EcoSafar can change the prices: More, EcoSafar admin, Alerts and prices.'),
            ]),
          ),
        ]);
      });

  static double petrolKg(double litres) => litres * kPetrolCo2;
}

/// The same CO₂ as so many grown trees take up in the same time.
class _Trees extends StatelessWidget {
  final double kg;
  final int days;
  const _Trees(this.kg, this.days);
  @override
  Widget build(BuildContext context) {
    if (days < 3 || kg < 1) return const SizedBox();
    final n = kg / (21.0 / 365 * days); // a grown tree takes up about 21 kg a year
    final show = math.min(24, math.max(1, n.round()));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 3, runSpacing: 3, children: [for (var i = 0; i < show; i++) Icon(Icons.park, size: 22, color: Hue.mGreen)]),
      const SizedBox(height: 6),
      Text('As much as ${n < 1.5 ? 'one grown tree takes' : '${f0(n)} grown trees take'} up in the same $days days (21 kg a year each).', style: dSub),
    ]);
  }
}
