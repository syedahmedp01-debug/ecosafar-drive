import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/format.dart';
import '../../logic/insights.dart';
import '../drive/design.dart';
import 'cells_page.dart';
import 'energy_page.dart';
import 'health_page.dart';
import 'impact_page.dart';
import 'status_page.dart';
import 'trip_page.dart';

(IconData, Color) _look(int level) => switch (level) {
      2 => (Icons.error_outline, Hue.mRed),
      1 => (Icons.visibility_outlined, Hue.mAmber),
      -1 => (Icons.check_circle_outline, Hue.mGreen),
      _ => (Icons.lightbulb_outline, Hue.mBlue),
    };

/// One finding in short.
class InsightLine extends StatelessWidget {
  final Insight i;
  const InsightLine(this.i, {super.key});
  @override
  Widget build(BuildContext context) {
    final (ic, col) = _look(i.level);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(top: 1), child: Icon(ic, color: col, size: 20)),
      const SizedBox(width: 11),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(i.title, style: dBody.copyWith(fontWeight: FontWeight.w600, height: 1.25)),
          const SizedBox(height: 3),
          Text(i.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: dSub),
        ]),
      ),
    ]);
  }
}

Widget? _target(Insight i) => switch (i.link) {
      InsightLink.status => const StatusPage(),
      InsightLink.cells => const CellsPage(),
      InsightLink.health => const HealthPage(),
      InsightLink.energy => const EnergyPage(),
      InsightLink.impact => const ImpactPage(),
      InsightLink.trip => i.trip == null ? null : TripPage(i.trip!),
      _ => null,
    };

const _go = {
  InsightLink.status: 'Fix it',
  InsightLink.cells: 'See the cells',
  InsightLink.health: 'Battery health',
  InsightLink.energy: 'Energy',
  InsightLink.impact: 'Money and air',
  InsightLink.trip: 'Open the trip',
};

/// Everything the app worked out by itself, with what each finding is based on.
class InsightsPage extends StatelessWidget {
  const InsightsPage({super.key});

  @override
  Widget build(BuildContext context) => HistoryBuilder(builder: (context) {
        final a = AppState.I, e = a.engine, book = e.book, b = book.now;
        final all = findInsights(e, a.cfg);
        return SubPage(title: 'Insights', children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  b == null
                      ? 'Reading the stored data…'
                      : '${thousands(b.rowCount)} battery steps, ${count(b.sessions.length, 'charge')} and ${count(e.trips.length, 'trip')}, worked through in ${math.max(1, book.took.inMilliseconds)} ms on this phone.',
                  style: dBody.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text('No internet and no guesswork: statistics from your own car. Each finding says what it is based on.', style: dSub),
              if (book.daysLeft > 0) ...[
                const SizedBox(height: 12),
                Text('Working through older days: ${book.daysLeft} left', style: dSub),
                const SizedBox(height: 6),
                LinearProgressIndicator(minHeight: 4, color: Hue.mBlue, backgroundColor: Hue.well),
              ],
            ]),
          ),
          if (all.isEmpty) const Panel(child: Blank(Icons.auto_awesome_outlined, 'The first findings appear after a few drives and charges.')),
          for (final i in all) _Card(i),
        ]);
      });
}

class _Card extends StatelessWidget {
  final Insight i;
  const _Card(this.i);

  @override
  Widget build(BuildContext context) {
    final (ic, col) = _look(i.level);
    final to = _target(i);
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ic, color: col, size: 23),
          const SizedBox(width: 11),
          Expanded(child: Text(i.title, style: dTitle)),
        ]),
        const SizedBox(height: 8),
        Text(i.body, style: dBody),
        if (i.evidence.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(color: Hue.well, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.basis, style: dTiny.copyWith(fontWeight: FontWeight.w700, color: C.text)),
              for (final s in i.evidence) Padding(padding: const EdgeInsets.only(top: 3), child: Text(s, style: dSub)),
            ]),
          ),
        ] else
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(i.basis, style: dTiny)),
        if (to != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 40)),
                onPressed: () => go(context, to),
                child: Text(_go[i.link] ?? 'Open')),
          ),
      ]),
    );
  }
}
