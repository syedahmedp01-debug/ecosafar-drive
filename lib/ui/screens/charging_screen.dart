import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../bms/bms_service.dart';
import '../../core/format.dart';
import '../../logic/battery_analysis.dart';
import '../../logic/engine.dart';
import '../drive/design.dart';
import '../drive/plots.dart';
import '../drive/route.dart';
import '../pages/session_page.dart';

/// Charging tab: what goes in now, the last session's curves, every session put together across
/// interruptions, the places, and the next charge.
class ChargingScreen extends StatefulWidget {
  const ChargingScreen({super.key});
  @override
  State<ChargingScreen> createState() => _ChargingScreenState();
}

class _ChargingScreenState extends State<ChargingScreen> {
  int show = 12;

  @override
  Widget build(BuildContext context) => HistoryBuilder(builder: (context) {
        final a = AppState.I, e = a.engine, b = e.book.now;
        final sessions = b?.sessions ?? const <ChargeSession>[];
        final now = e.carTime.millisecondsSinceEpoch;
        // the session that is running stands at the top by itself
        final done = [for (final s in sessions) if (!(e.charging && now - s.end < 30 * 60000)) s];
        return ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
          const TabHead('Charging'),
          const _NowPanel(),
          if (!e.charging && b?.next != null) _Next(b!),
          if (done.isNotEmpty) _Last(done.first),
          if (sessions.isNotEmpty) _Totals(sessions),
          if (b != null && b.places.isNotEmpty) _Places(b.places),
          Panel(
            title: 'All sessions',
            sub: done.isEmpty ? null : 'Interrupted charges are one session',
            child: done.isEmpty
                ? Blank(Icons.ev_station_outlined,
                    e.charging ? 'The first session is running, it stands above.' : e.book.daysLeft > 0 ? 'Reading the stored data, ${e.book.daysLeft} days left.' : 'No charging yet. Sessions are recorded by themselves.')
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final s in done.take(show)) _Row(s),
                    if (done.length > show) TextButton(onPressed: () => setState(() => show += 30), child: Text('Show older (${done.length - show})')),
                  ]),
          ),
          if (a.cloud.otherCharges.isNotEmpty) const _Others(),
        ]);
      });
}

double _units(num wh) => wh / 1000 / AppState.I.cfg.chargerEff;

// ---------------------------------------------------------------- now

class _NowPanel extends StatelessWidget {
  const _NowPanel();
  @override
  Widget build(BuildContext context) {
    final a = AppState.I, e = a.engine;
    return LiveBuilder(
      also: Listenable.merge([a.bms, a.cloud, a.engine]),
      builder: (context) {
        final d = e.d, away = e.awaySoc;
        if (e.charging && d != null) return _charging(e);
        if (away != null) {
          return Panel(
            edge: Hue.mGreen,
            title: 'Probably about ${f0(away)}% now',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Bar(away / 100, color: Hue.mGreen, height: 11),
              Note('The car was charging with ${f0(e.away!.amps)} A at ${f0(e.away!.soc)}% when this phone left it ${ago(e.away!.since)}. '
                  'The exact figure comes when the phone is back at the car.'),
            ]),
          );
        }
        final cloudCharging = a.cloud.hasCar && a.cloud.status?['mode'] == 'Charging';
        if (cloudCharging) {
          final soc = a.cloud.status?['soc'];
          return Panel(
            edge: Hue.mGreen,
            title: 'The car is charging',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (soc is num) ...[Text('${soc.round()}%', style: dNum(44)), const SizedBox(height: 10), Bar(soc / 100, color: Hue.mGreen, height: 11)],
              Note('Reported ${ago(a.cloud.seen)}${a.cloud.via.isEmpty ? '' : ' by ${a.cloud.via}'}.', icon: Icons.cloud_outlined),
            ]),
          );
        }
        return Panel(
          child: Blank(
              Icons.power_outlined,
              a.bms.streaming || a.bms.state == LinkState.demo
                  ? 'Not charging. Plug in and the session is recorded by itself.'
                  : 'This phone is not in the car. If the car charges now, the app adds what went in from the BMS counter at the next start.'),
        );
      },
    );
  }

  Widget _charging(Engine e) {
    final d = e.d!, cfg = AppState.I.cfg, soc = e.soc ?? d.soc.toDouble();
    final eta = e.etaMin, start = e.chgStart;
    String at(double m) => hm(e.carTime.add(Duration(minutes: m.round())));
    return Panel(
      edge: Hue.mGreen,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(f0(soc), style: dNum(58)),
          Padding(padding: const EdgeInsets.only(left: 3, bottom: 5), child: Text('%', style: dNum(23, color: C.muted))),
          const SizedBox(width: 16),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(eta == null || eta < 1 ? 'Topping up' : 'Full in ${dur(Duration(minutes: eta.round()))}', style: dTitle),
                if (eta != null && eta >= 1) Text('at about ${at(eta)}', style: dSub),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        _Fill(from: e.book.real(e.chgSoc0) / 100, now: soc / 100),
        const SizedBox(height: 7),
        Text(
            start == null
                ? ''
                : 'Started ${hm(start)} at ${f0(e.book.real(e.chgSoc0))}%'
                    '${soc < 78 && e.etaTo(80) != null ? '. 80% at about ${at(e.etaTo(80)!)}' : ''}',
            style: dSub),
        const SizedBox(height: 18),
        Figs([
          Fig('Current', f1(d.current), unit: 'A'),
          Fig('Power', f2(d.powerKw), unit: 'kW'),
          Fig('Went in', f1(e.chgAh), unit: 'Ah'),
          Fig('Still fits', f0(e.toFullAh), unit: 'Ah', size: 18),
          Fig('Range added', f0(e.whPerKm > 0 ? e.chgWh / e.whPerKm : 0), unit: 'km', size: 18),
          Fig('Cost so far', rs(_units(e.chgWh) * cfg.kwhPrice), size: 18),
          Fig('Voltage', f1(d.voltage), unit: 'V', size: 18),
          Fig('Cells apart', f0(d.deltaMv), unit: 'mV', size: 18),
          Fig('Battery', d.battTemp == null ? '—' : f0(d.battTemp!), unit: d.battTemp == null ? '' : '°C', size: 18),
        ]),
        if (e.socCorrected) Note('The BMS shows ${d.soc}%. Counted, ${f0(soc)}% is in the battery.', icon: Icons.report_outlined, color: Hue.mAmber),
        if (e.chgGapS > 120)
          Note('${dur(Duration(seconds: e.chgGapS.round()))} of this session had no connection. What went in then is taken from the BMS counter.', icon: Icons.link_off),
        if (start != null) ...[const SizedBox(height: 16), _LiveCurves(start.millisecondsSinceEpoch)],
      ]),
    );
  }
}

/// The battery filling up: where it started, where it is.
class _Fill extends StatelessWidget {
  final double from, now;
  const _Fill({required this.from, required this.now});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 14,
        child: CustomPaint(painter: _FillPainter(from.clamp(0, 1), now.clamp(0, 1), C.dark)),
      );
}

class _FillPainter extends CustomPainter {
  final double from, now;
  final bool dark;
  _FillPainter(this.from, this.now, this.dark);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(7)));
    canvas.drawRect(Offset.zero & size, Paint()..color = Hue.well);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width * from, size.height), Paint()..color = Hue.mGreen.withValues(alpha: 0.45));
    canvas.drawRect(Rect.fromLTRB(size.width * from + 1.5, 0, math.max(size.width * from + 3, size.width * now), size.height), Paint()..color = Hue.mGreen);
  }

  @override
  bool shouldRepaint(_FillPainter o) => o.from != from || o.now != now || o.dark != dark;
}

/// The running session's curves, read again once a minute.
class _LiveCurves extends StatefulWidget {
  final int from;
  const _LiveCurves(this.from);
  @override
  State<_LiveCurves> createState() => _LiveCurvesState();
}

class _LiveCurvesState extends State<_LiveCurves> {
  List<Smp> s = const [];
  DateTime? _at;
  bool _busy = false;

  Future<void> _load() async {
    _busy = true;
    try {
      final r = await AppState.I.engine.samplesBetween(widget.from - 60000, AppState.I.engine.carTime.millisecondsSinceEpoch, max: 700);
      if (mounted) setState(() => s = r);
    } finally {
      _busy = false;
      _at = DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) {
    final demo = AppState.I.bms.state == LinkState.demo;
    if (!_busy && (_at == null || DateTime.now().difference(_at!).inSeconds >= (demo ? 4 : 60))) _load();
    final e = AppState.I.engine;
    ChargeSession? now;
    for (final x in e.book.now?.sessions ?? const <ChargeSession>[]) {
      if (x.end >= widget.from) now = x;
    }
    return SessionCurves(s, now?.gaps ?? const [], e.book.now?.soc.real ?? (v, t) => e.book.real(v), live: true);
  }
}

// ---------------------------------------------------------------- the next one, the last one

class _Next extends StatelessWidget {
  final BatteryAnalysis b;
  const _Next(this.b);
  @override
  Widget build(BuildContext context) {
    final n = b.next!, t = DateTime.now().add(Duration(hours: n.hours));
    final when = n.hours <= 3 ? 'soon' : '${n.hours < 24 && t.day == DateTime.now().day ? 'today' : dowLabel(t)} around ${hm(DateTime(t.year, t.month, t.day, t.hour))}';
    return Panel(
      title: 'Next charge: $when',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Figs([
          Fig('You use', '${b.usePerDay}', unit: '% a day'),
          Fig('You plug in at', '${n.usualSoc}', unit: '%'),
          Fig('Usual place', n.share == null ? '—' : '${n.share}', unit: '% there'),
        ]),
        Note('Learned on this phone from your last ${n.sessions} charges.'),
      ]),
    );
  }
}

class _Last extends StatelessWidget {
  final ChargeSession s;
  const _Last(this.s);
  @override
  Widget build(BuildContext context) {
    final start = DateTime.fromMillisecondsSinceEpoch(s.start), end = DateTime.fromMillisecondsSinceEpoch(s.end);
    return Panel(
      title: 'Last charge',
      sub: '${dateTimeLabel(start)}–${hm(end)}, ${dur(s.length)}',
      onTap: () => go(context, SessionPage(s)),
      trailing: Icon(Icons.chevron_right, color: C.faint, size: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SidePair(
          FromTo(s.socRealStart, s.socRealEnd, 34),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text('${f0(s.ah)} Ah', style: dNum(19)),
            const SizedBox(width: 14),
            Text(rs(_units(s.wh) * AppState.I.cfg.kwhPrice), style: dNum(19)),
          ]),
        ),
        _Marks(s),
        const SizedBox(height: 14),
        _LastCurve(s, key: ValueKey('${s.start}/${s.end}')),
      ]),
    );
  }
}

/// What was special about a session: complete, false 100 %, interrupted, from the counter.
class _Marks extends StatelessWidget {
  final ChargeSession s;
  const _Marks(this.s);
  @override
  Widget build(BuildContext context) {
    final m = [
      if (s.full) Tag('Complete', color: Hue.mGreen),
      if (s.falseFull != null) Tag('BMS showed ${s.falseFull!.shown}%', color: Hue.mAmber),
      if (s.estimated) Tag('From the BMS counter', color: Hue.mBlue) else if (s.gaps.isNotEmpty) Tag('${dur(Duration(milliseconds: s.gapMs))} without data', color: Hue.mGrey),
    ];
    return m.isEmpty ? const SizedBox() : Padding(padding: const EdgeInsets.only(top: 9), child: Wrap(spacing: 6, runSpacing: 6, children: m));
  }
}

/// Percent over time of one session, small.
class _LastCurve extends StatefulWidget {
  final ChargeSession s;
  const _LastCurve(this.s, {super.key});
  @override
  State<_LastCurve> createState() => _LastCurveState();
}

class _LastCurveState extends State<_LastCurve> {
  late final Future<List<Smp>> _f = AppState.I.engine.samplesBetween(widget.s.start - 60000, widget.s.end + 60000, max: 500);
  @override
  Widget build(BuildContext context) => FutureBuilder<List<Smp>>(
        future: _f,
        builder: (context, snap) {
          if (!snap.hasData) return const SizedBox(height: 190);
          final s = snap.data!, chk = AppState.I.engine.book.now?.soc;
          if (s.length < 2) return const Blank(Icons.show_chart, 'Charged while this phone was away: beginning and end are known, not the curve.');
          return Plot(
            series: [
              Serie('A', Hue.mBlue, [for (final p in s) p.t.toDouble()], [for (final p in s) p.a],
                  breaks: {for (var i = 1; i < s.length; i++) if (s[i].t - s[i - 1].t > 10 * 60000) i}, fill: true)
            ],
            clock: true,
            zero: true,
            fy: (v) => '${f0(v)} A',
            bands: [for (final g in widget.s.gaps) Band(g.from.toDouble(), g.to.toDouble(), label: g.ms > 15 * 60000 ? 'no data' : '')],
            marks: [
              if (widget.s.falseFull != null && chk != null) Mark(widget.s.falseFull!.t.toDouble(), 0, Hue.mAmber, 'false ${widget.s.falseFull!.shown}%'),
            ],
            idle: 'Charging current',
            height: 150,
          );
        },
      );
}

// ---------------------------------------------------------------- totals, places, list

class _Totals extends StatelessWidget {
  final List<ChargeSession> all;
  const _Totals(this.all);
  @override
  Widget build(BuildContext context) {
    final cfg = AppState.I.cfg, from = DateTime.now().millisecondsSinceEpoch - 30 * 86400000;
    final m = [for (final s in all) if (s.end >= from) s];
    final wh = m.fold<double>(0, (a, s) => a + s.wh);
    final last = all.take(14).toList().reversed.toList();
    return Panel(
      title: 'Last 30 days',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Figs([
          Fig('Charges', '${m.length}'),
          Fig('From the mains', f0(_units(wh)), unit: 'units'),
          Fig('Cost', rs(_units(wh) * cfg.kwhPrice)),
        ]),
        if (last.length > 2) ...[
          const SizedBox(height: 18),
          Bars(
            up: [for (final s in last) s.ah],
            labels: [for (final s in last) '${DateTime.fromMillisecondsSinceEpoch(s.start).day}'],
            names: [for (final s in last) dayLabel(DateTime.fromMillisecondsSinceEpoch(s.start))],
            color: Hue.mGreen,
            height: 130,
            fmt: f0,
            read: (i) => '${dayLabel(DateTime.fromMillisecondsSinceEpoch(last[i].start))}: ${f0(last[i].ah)} Ah, ${last[i].socRealStart} to ${last[i].socRealEnd}%, ${dur(last[i].length)}',
          ),
          Padding(padding: const EdgeInsets.only(top: 4), child: Text('Ah of the last ${last.length} charges', style: dTiny)),
        ],
      ]),
    );
  }
}

class _Places extends StatelessWidget {
  final List<ChargePlace> places;
  const _Places(this.places);
  @override
  Widget build(BuildContext context) {
    final top = places.first;
    return Panel(
      title: 'Where you charge',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PlaceMap(top.lat, top.lon, color: Hue.mGreen, height: 150),
        const SizedBox(height: 8),
        for (final p in places.take(5))
          Line(p.label.isEmpty ? 'Place ${places.indexOf(p) + 1}' : p.label, '${p.share}%',
              sub: '${p.n} ${p.n == 1 ? 'charge' : 'charges'}, ${f0(p.kwh)} kWh, about ${f0(p.ahPerH)} A${p.night > p.n / 2 && !p.label.contains('night') ? ', mostly at night' : ''}',
              onTap: () => go(
                  context,
                  SubPage(title: p.label.isEmpty ? 'Charging place' : p.label, children: [
                    PlaceMap(p.lat, p.lon, color: Hue.mGreen, height: 320),
                    const SizedBox(height: 12),
                    Panel(
                      child: Column(children: [
                        Line('Charges here', '${p.n}, ${p.share}% of all'),
                        Line('Energy', '${f0(p.kwh)} kWh'),
                        Line('Usual current', '${f0(p.ahPerH)} A'),
                        Line('Usually plugged in at', '${p.socStart}%'),
                        Line('Last time', dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(p.last))),
                      ]),
                    ),
                  ]))),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  final ChargeSession s;
  const _Row(this.s);
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => go(context, SessionPage(s)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(s.start)), style: dBody.copyWith(fontWeight: FontWeight.w600)),
                Text('${s.socRealStart} to ${s.socRealEnd}% in ${dur(s.length)}', style: dSub),
                _Marks(s),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${f0(s.ah)} Ah', style: dNum(17)),
              const SizedBox(height: 5),
              Text(rs(_units(s.wh) * AppState.I.cfg.kwhPrice), style: dSub),
            ]),
            Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.chevron_right, color: C.faint, size: 20)),
          ]),
        ),
      );
}

class _Others extends StatelessWidget {
  const _Others();
  @override
  Widget build(BuildContext context) => Panel(
        title: 'Recorded by the car\'s other phones',
        fold: 'other_charges',
        child: Column(children: [
          for (final c in AppState.I.cloud.otherCharges.take(30))
            Line(dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(((c['start'] as num?) ?? 0).toInt())), '${f0(((c['ah'] as num?) ?? 0).toDouble())} Ah',
                sub: '${c['soc_start'] ?? '—'} to ${c['soc_end'] ?? '—'}%${'${c['via'] ?? ''}'.isEmpty ? '' : ', by ${c['via']}'}'),
        ]),
      );
}
