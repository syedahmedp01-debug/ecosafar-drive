import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../logic/engine.dart';
import '../../core/format.dart';
import '../../logic/battery_analysis.dart';
import '../drive/design.dart';
import '../drive/plots.dart';
import '../drive/route.dart';

/// The curves of one charging session, joined across interruptions. Times without data are hatched
/// and named; the line is never drawn through them.
class SessionCurves extends StatelessWidget {
  final List<Smp> s;
  final List<Gap> gaps;
  final double Function(num shown, int t) real;
  final bool live;
  const SessionCurves(this.s, this.gaps, this.real, {super.key, this.live = false});

  @override
  Widget build(BuildContext context) {
    if (s.length < 2) {
      return Blank(Icons.show_chart, live ? 'The curves start a minute after the charger is connected.' : 'No readings were stored for this session, only its beginning and end.');
    }
    final x = [for (final p in s) p.t.toDouble()];
    final brk = <int>{for (var i = 1; i < s.length; i++) if (s[i].t - s[i - 1].t > 10 * 60000) i};
    final bands = [for (final g in gaps) Band(g.from.toDouble(), g.to.toDouble(), label: g.ms > 8 * 60000 ? 'no data ${dur(Duration(milliseconds: g.ms))}' : '')];
    final shown = [for (final p in s) p.soc.toDouble()], counted = [for (final p in s) real(p.soc, p.t)];
    var off = false;
    for (var i = 0; i < s.length; i++) {
      if (shown[i] - counted[i] >= 2) off = true;
    }
    return _Linked(builder: (cursor) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Charge', style: dBody.copyWith(fontWeight: FontWeight.w600)),
          Plot(
            series: [
              Serie(off ? 'Counted' : '%', Hue.mGreen, x, counted, breaks: brk, fill: true, width: 2.4),
              if (off) Serie('BMS showed', Hue.mGrey, x, shown, breaks: brk, dashed: true, width: 1.8),
            ],
            clock: true,
            minY: 0,
            maxY: 100,
            fy: (v) => '${f0(v)}%',
            bands: bands,
            cursor: cursor,
            idle: off ? null : 'Percent of the real capacity',
            height: 170,
          ),
          const SizedBox(height: 16),
          Text('Current', style: dBody.copyWith(fontWeight: FontWeight.w600)),
          Plot(
            series: [Serie('A', Hue.mBlue, x, [for (final p in s) p.a], breaks: brk, fill: true)],
            clock: true,
            zero: true,
            fy: (v) => '${f0(v)} A',
            bands: [for (final b in bands) Band(b.from, b.to)],
            cursor: cursor,
            idle: 'Falls at the end when the charger holds the voltage',
            height: 130,
          ),
          const SizedBox(height: 16),
          Text('Highest and lowest cell', style: dBody.copyWith(fontWeight: FontWeight.w600)),
          Plot(
            series: [
              Serie('Highest', Hue.mAmber, x, [for (final p in s) p.hi], breaks: brk),
              Serie('Lowest', Hue.mBlue, x, [for (final p in s) p.lo], breaks: brk),
            ],
            clock: true,
            fy: f2,
            bands: [for (final b in bands) Band(b.from, b.to)],
            cursor: cursor,
            height: 150,
          ),
          if (s.any((p) => p.temp != null)) ...[
            const SizedBox(height: 16),
            Text('Battery temperature', style: dBody.copyWith(fontWeight: FontWeight.w600)),
            Plot(
              series: [Serie('°C', Hue.mViolet, x, [for (final p in s) p.temp ?? double.nan], breaks: brk)],
              clock: true,
              fy: (v) => '${f0(v)}°',
              bands: [for (final b in bands) Band(b.from, b.to)],
              cursor: cursor,
              idle: '°C',
              height: 110,
            ),
          ],
        ]));
  }
}

/// One cursor for several charts.
class _Linked extends StatefulWidget {
  final Widget Function(ValueNotifier<double?> cursor) builder;
  const _Linked({required this.builder});
  @override
  State<_Linked> createState() => _LinkedState();
}

class _LinkedState extends State<_Linked> {
  final c = ValueNotifier<double?>(null);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(c);
}

class SessionPage extends StatefulWidget {
  final ChargeSession s;
  const SessionPage(this.s, {super.key});
  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> {
  late final Future<List<Smp>> _f = AppState.I.engine.samplesBetween(widget.s.start - 60000, widget.s.end + 60000);

  @override
  Widget build(BuildContext context) {
    final s = widget.s, a = AppState.I, cfg = a.cfg;
    final grid = s.wh / 1000 / cfg.chargerEff;
    final start = DateTime.fromMillisecondsSinceEpoch(s.start), end = DateTime.fromMillisecondsSinceEpoch(s.end);
    final km = a.engine.whPerKm > 0 ? s.wh / a.engine.whPerKm : 0;
    final chk = a.engine.book.now?.soc;
    return SubPage(title: '${dateTimeLabel(start)}–${hm(end)}', children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SidePair(
            FromTo(s.socRealStart, s.socRealEnd, 44),
            s.full
                ? Tag('Complete charge', color: Hue.mGreen)
                : s.falseFull != null
                    ? Tag('BMS showed ${s.falseFull!.shown}%', color: Hue.mAmber)
                    : const SizedBox(),
          ),
          const SizedBox(height: 18),
          Figs([
            Fig('Went in', f0(s.ah), unit: 'Ah'),
            Fig('Energy', f1(s.wh / 1000), unit: 'kWh'),
            Fig('Range added', f0(km), unit: 'km'),
            Fig('Time', dur(s.length), size: 18),
            Fig('Fastest', f0(s.maxA), unit: 'A', size: 18),
            Fig('Cost', rs(grid * cfg.kwhPrice), size: 18),
          ]),
          if (s.gaps.isNotEmpty)
            Note(
                '${s.gaps.length == 1 ? 'One interruption' : '${s.gaps.length} interruptions'}, ${dur(Duration(milliseconds: s.gapMs))} without data. '
                '${s.estAh > 1 ? '${f0(s.estAh)} Ah of this charge are from the BMS counter.' : 'The charge itself went on.'}',
                icon: Icons.link_off,
                color: Hue.mAmber),
          if (s.falseFull != null)
            Note('The BMS jumped to ${s.falseFull!.shown}% when one cell was at ${f2(s.falseFull!.cellMax)} V. Counted, the battery was at ${s.falseFull!.real}%.',
                icon: Icons.report_outlined, color: Hue.mAmber),
        ]),
      ),
      Panel(
        child: FutureBuilder<List<Smp>>(
          future: _f,
          builder: (context, snap) => !snap.hasData
              ? const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()))
              : SessionCurves(snap.data!, s.gaps, chk?.real ?? (v, t) => v.toDouble()),
        ),
      ),
      if (s.gaps.isNotEmpty)
        Panel(
          title: 'Interruptions',
          child: Column(children: [
            for (final g in s.gaps)
              Line('${hm(DateTime.fromMillisecondsSinceEpoch(g.from))}–${hm(DateTime.fromMillisecondsSinceEpoch(g.to))}', dur(Duration(milliseconds: g.ms)), sub: g.why),
          ]),
        ),
      if (s.lat != null && s.lon != null) Panel(title: 'Charged here', child: PlaceMap(s.lat!, s.lon!, color: Hue.mGreen)),
      Panel(
        title: 'More figures',
        child: Column(children: [
          Line('Average current', '${f0(s.avgA)} A'),
          Line('From the mains', '${f1(grid)} units'),
          if (s.spreadMv != null) Line('Cells apart at the top', '${s.spreadMv} mV'),
          if (s.maxTemp != null) Line('Warmest', '${f0(s.maxTemp!)} °C'),
          Line('Share of the battery', '${f0(math.min(100, s.ah / a.engine.effCapacity * 100))}%'),
        ]),
      ),
    ]);
  }
}
