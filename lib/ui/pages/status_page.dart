import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../bms/bms_service.dart';
import '../../core/format.dart';
import '../../logic/battery_analysis.dart';
import '../drive/design.dart';
import '../screens/more_screen.dart' show BackgroundPage;
import '../widgets/common.dart' show toast;

/// Is everything being recorded and sent? What stops it, and how to fix it.
class StatusPage extends StatelessWidget {
  const StatusPage({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return LiveBuilder(
      also: Listenable.merge([a.bms, a.gps, a.uploader, a.engine]),
      builder: (context) {
        final e = a.engine, b = a.bms;
        final issues = e.phoneIssues.isEmpty ? const <String>[] : e.phoneIssues.split('; ');
        final demo = b.state == LinkState.demo;
        return SubPage(title: 'Status', children: [
          Panel(
            child: Column(children: [
              _Check(
                  b.streaming || demo ? 1 : (e.carOff ? 0 : -1),
                  'Battery',
                  demo
                      ? 'Demo: a simulated car'
                      : (b.streaming ? 'Live, last reading ${ago(b.lastFrameAt)}' : (a.cfg.bmsId.isEmpty ? 'No BMS paired yet' : 'Car off. Last reading ${ago(b.lastFrameAt ?? e.d?.t)}'))),
              _Check(e.gpsProblem != null ? -1 : (a.gps.hasFix ? 1 : 0), 'Location',
                  e.gpsProblem ?? (a.gps.last == null ? a.gps.status : '${a.gps.status}, ${ago(a.gps.last!.t)}${a.gps.jumps > 0 ? '. ${a.gps.jumps} false points held back' : ''}')),
              _Check(!a.cfg.cloudReady ? 0 : (a.uploader.pending > 2000 ? -1 : 1), 'EcoSafar cloud', a.uploader.summary),
              _Check(issues.isEmpty ? 1 : -1, 'Phone settings', issues.isEmpty ? 'All good: the app may run in the background' : issues.join('\n')),
              const SizedBox(height: 10),
              Row(children: [
                if (issues.isNotEmpty) ...[
                  Expanded(child: FilledButton(onPressed: () => go(context, const BackgroundPage()), child: const Text('Fix phone settings'))),
                  const SizedBox(width: 10),
                ],
                if (a.cfg.cloudReady)
                  Expanded(
                    child: OutlinedButton(
                        onPressed: a.uploader.busy
                            ? null
                            : () async {
                                final r = await a.uploader.run(force: true);
                                if (context.mounted) toast(context, r ?? 'All data sent');
                              },
                        child: Text(a.uploader.busy ? 'Sending…' : 'Send now')),
                  ),
              ]),
            ]),
          ),
          HistoryBuilder(builder: (_) => const _Week()),
          HistoryBuilder(builder: (_) => const _Stops()),
        ]);
      },
    );
  }
}

class _Check extends StatelessWidget {
  final int ok; // 1 good, 0 neutral, -1 problem
  final String name, text;
  const _Check(this.ok, this.name, this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ok == 1 ? Icons.check_circle : (ok == 0 ? Icons.remove_circle_outline : Icons.error),
              size: 21, color: ok == 1 ? Hue.mGreen : (ok == 0 ? C.faint : Hue.mAmber)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: dBody.copyWith(fontWeight: FontWeight.w600)),
              Text(text, style: dSub),
            ]),
          ),
        ]),
      );
}

/// Seven days as strips of 24 hours: recorded, car off, phone stopped the app.
class _Week extends StatelessWidget {
  const _Week();
  @override
  Widget build(BuildContext context) {
    final book = AppState.I.engine.book;
    final now = DateTime.now();
    final days = [for (var i = 0; i < 7; i++) DateTime(now.year, now.month, now.day - i)];
    return Panel(
      title: 'What was recorded, 7 days',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final d in days)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(width: 62, child: Text(d == days.first ? 'Today' : '${dowLabel(d)} ${d.day}', style: dSub)),
              Expanded(child: CustomPaint(size: const Size(double.infinity, 18), painter: _DayStrip(d, book.recorded(dayKey(d)), book.stops, C.dark))),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.only(left: 62, top: 2),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (final h in ['00', '06', '12', '18', '24']) Text(h, style: dTiny)]),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 16, runSpacing: 6, children: [
          for (final (c, t) in [(Hue.mGreen, 'Car on, recorded'), (Hue.well, 'Car off'), (Hue.mRed, 'Phone stopped the app')])
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 14, height: 9, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2), border: Border.all(color: Hue.rim))),
              const SizedBox(width: 6),
              Text(t, style: dTiny),
            ]),
        ]),
      ]),
    );
  }
}

class _DayStrip extends CustomPainter {
  final DateTime day;
  final List<(int, int)> rec;
  final List<Gap> stops;
  final bool dark;
  _DayStrip(this.day, this.rec, this.stops, this.dark);
  @override
  void paint(Canvas canvas, Size size) {
    final a = day.millisecondsSinceEpoch, z = DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch;
    double x(int t) => ((t - a) / (z - a)).clamp(0.0, 1.0) * size.width;
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)));
    canvas.drawRect(Offset.zero & size, Paint()..color = Hue.well);
    for (final g in stops) {
      if (g.to < a || g.from > z) continue;
      canvas.drawRect(Rect.fromLTRB(x(g.from), 0, x(g.to), size.height), Paint()..color = Hue.mRed.withValues(alpha: 0.75));
    }
    for (final r in rec) {
      final l = x(r.$1);
      canvas.drawRect(Rect.fromLTRB(l, 0, x(r.$2) < l + 1.2 ? l + 1.2 : x(r.$2), size.height), Paint()..color = Hue.mGreen);
    }
    final p = Paint()..color = Hue.panel;
    for (final h in [6, 12, 18]) {
      canvas.drawRect(Rect.fromLTWH(size.width * h / 24, 0, 1, size.height), p);
    }
  }

  @override
  bool shouldRepaint(_DayStrip o) => true;
}

class _Stops extends StatelessWidget {
  const _Stops();
  @override
  Widget build(BuildContext context) {
    final b = AppState.I.engine.book;
    return Panel(
      title: 'When the phone stopped the app',
      sub: 'From Android\'s own record',
      child: b.stops.isEmpty
          ? const Blank(Icons.verified_outlined, 'Never so far. The app keeps running by itself.')
          : Column(children: [
              for (var i = 0; i < b.stops.length && i < 12; i++)
                Line(dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(b.stops[i].from)), dur(Duration(milliseconds: b.stops[i].ms)),
                    sub: i < b.stopWhy.length && b.stopWhy[i].isNotEmpty ? b.stopWhy[i] : b.stops[i].why),
              const Note('Trips and charges that were running are picked up again. Energy in between comes from the BMS counter, only the route has a hole.'),
              Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => unawaited(go(context, const BackgroundPage())),
                      child: const Text('How to stop the phone from doing this'))),
            ]),
    );
  }
}
