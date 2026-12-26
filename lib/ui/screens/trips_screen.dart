import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../cloud/cloud_car.dart';
import '../../core/format.dart';
import '../../logic/engine.dart';
import '../drive/design.dart';
import '../drive/plots.dart';
import '../drive/route.dart';
import '../pages/energy_page.dart';
import '../pages/impact_page.dart';
import '../pages/trip_page.dart';

/// Trips tab: totals, kilometres per day, and every trip with a small drawing of its route.
class TripsScreen extends StatefulWidget {
  const TripsScreen({super.key});
  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  int days = 30;

  @override
  Widget build(BuildContext context) => HistoryBuilder(builder: (context) {
        final a = AppState.I, e = a.engine;
        // trips the car's other phones recorded (not on this phone), together with the own ones
        final own = {for (final t in e.trips) ((t['start_t'] as num?) ?? 0).toInt() ~/ 60000};
        final others = [
          for (final t in a.cloud.otherTrips)
            if (!own.contains(((t['start'] as num?) ?? 0).toInt() ~/ 60000)) CloudCar.asLocalTrip(t)
        ];
        final all = [...e.trips, ...others]..sort((x, y) => ((y['start_t'] as num?) ?? 0).compareTo((x['start_t'] as num?) ?? 0));
        // one row per day head and per trip, built only when scrolled to
        final rows = <Object>[];
        String? day;
        for (final t in all) {
          final k = dayKey(DateTime.fromMillisecondsSinceEpoch((t['start_t'] as num).toInt()));
          if (k != day) rows.add(k);
          day = k;
          rows.add(t);
        }
        final otherKm = others.fold<double>(0, (k, t) => k + Engine.kmOf(t));
        final head = [
          TabHead('Trips',
              right: Choice<int>(items: const {7: '7 d', 30: '30 d', 365: '1 yr'}, value: days, onChanged: (v) => setState(() => days = v))),
          _Totals(e, days),
          _Distance(e, days),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _Door(Icons.bolt_outlined, 'Energy', 'Speeds, brakes, hours', () => go(context, const EnergyPage()))),
            const SizedBox(width: 12),
            Expanded(child: _Door(Icons.eco_outlined, 'Money and air', 'Savings, CO₂, payback', () => go(context, const ImpactPage()))),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Row(children: [
              Expanded(child: Text('All trips', style: dTitle.copyWith(fontSize: 19))),
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < 4; i++) ...[
                  Container(width: 11, height: 4, decoration: BoxDecoration(color: kSpeedColors[i], borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 3),
                  Text(kSpeedNames[i], style: dTiny.copyWith(fontSize: 10.5)),
                  if (i < 3) const SizedBox(width: 7),
                ],
              ]),
            ]),
          ),
          if (others.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Note('${others.length} ${others.length == 1 ? 'trip' : 'trips'} (${f1(otherKm)} km) recorded by the car\'s other phones are in the list. '
                  'The totals above count this phone.', icon: Icons.cloud_outlined),
            ),
          if (all.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Panel(child: Blank(Icons.route_outlined, 'No trips yet. They are recorded by themselves as soon as the car drives.')),
            ),
        ];
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
          itemCount: head.length + rows.length,
          itemBuilder: (context, i) {
            if (i < head.length) return head[i];
            final r = rows[i - head.length];
            if (r is String) return _DayHead(r, e);
            final t = r as Map<String, Object?>;
            return _TripRow(t, key: ValueKey('${t['id']}/${t['start_t']}'));
          },
        );
      });
}

class _Totals extends StatelessWidget {
  final Engine e;
  final int days;
  const _Totals(this.e, this.days);
  @override
  Widget build(BuildContext context) {
    final s = e.summarize(days);
    final ok = s.km >= 0.5;
    final p = days >= 365 ? null : e.summarize(days, skip: days);
    final diff = p == null || p.km < 5 ? null : (s.km / p.km - 1) * 100;
    return Panel(
      title: days == 365 ? 'Last 12 months' : 'Last $days days',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(thousands(s.km), style: dNum(42)),
          Padding(padding: const EdgeInsets.only(left: 5, bottom: 4), child: Text('km', style: dNum(17, color: C.muted))),
          const Spacer(),
          if (diff != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text('${diff >= 0 ? '+' : '−'}${f0(diff.abs())}% against the $days days before', style: dTiny)),
        ]),
        const SizedBox(height: 18),
        Figs([
          Fig('Energy', f1(s.kwh), unit: 'kWh'),
          Fig('Average use', ok ? f0(s.whPerKm) : '—', unit: 'Wh/km'),
          Fig('Per km', ok ? 'Rs ${f1(s.rsPerKm)}' : '—'),
          Fig('Electricity', rs(s.cost), size: 18),
          Fig('Saved', ok ? rs(math.max(0, s.saved)) : '—', size: 18),
          Fig('Won back', f1(s.regenWh / 1000), unit: 'kWh', size: 18),
          Fig('Trips', '${s.trips}', size: 18),
          Fig('Car on', f0(s.driveS / 3600), unit: 'h', size: 18),
          Fig('Lost in brakes', s.brakePct == null ? '—' : f0(s.brakePct!), unit: '%', size: 18),
        ]),
      ]),
    );
  }
}

class _Distance extends StatelessWidget {
  final Engine e;
  final int days;
  const _Distance(this.e, this.days);
  @override
  Widget build(BuildContext context) {
    if (days >= 365) {
      final m = e.months(12);
      return Panel(
        title: 'Kilometres per month',
        child: Bars(
          key: const ValueKey('km-m'),
          up: [for (final x in m) x.$2.km],
          labels: [for (final x in m) monthLabel(x.$1).substring(0, 3)],
          names: [for (final x in m) monthLabel(x.$1)],
          color: Hue.mBlue,
          read: (i) => '${monthLabel(m[i].$1)}: ${thousands(m[i].$2.km)} km${m[i].$2.km > 1 ? ', ${f0(m[i].$2.whPerKm)} Wh/km' : ''}',
        ),
      );
    }
    final t = DateTime.now(), n = days == 7 ? 7 : 30;
    final list = [for (var i = n - 1; i >= 0; i--) DateTime(t.year, t.month, t.day - i)];
    final by = {for (final r in e.daily) r['day'] as String: r};
    // kilometres the GPS made up are not shown
    final ghost = <String, double>{};
    for (final x in e.trips) {
      if (x['ghost'] != 1) continue;
      final k = dayKey(DateTime.fromMillisecondsSinceEpoch((x['start_t'] as num).toInt()));
      ghost[k] = (ghost[k] ?? 0) + ((x['km'] as num?) ?? 0).toDouble();
    }
    final km = [for (final d in list) math.max(0.0, ((by[dayKey(d)]?['km'] as num?) ?? 0).toDouble() - (ghost[dayKey(d)] ?? 0))];
    return Panel(
      title: 'Kilometres per day',
      child: Bars(
        key: ValueKey('km-$n'),
        up: km,
        labels: [for (final d in list) n == 7 ? dowLabel(d) : '${d.day}'],
        color: Hue.mBlue,
        read: (i) {
          final wh = ((by[dayKey(list[i])]?['out_wh'] as num?) ?? 0).toDouble();
          return '${dowLabel(list[i])} ${dayLabel(list[i])}: ${f1(km[i])} km${km[i] > 1 && wh > 0 ? ', ${f1(wh / 1000)} kWh' : ''}';
        },
      ),
    );
  }
}

class _Door extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  const _Door(this.icon, this.title, this.sub, this.onTap);
  @override
  Widget build(BuildContext context) => Panel(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
        child: Row(children: [
          Icon(icon, size: 23, color: C.text),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: dBody.copyWith(fontWeight: FontWeight.w600)),
              Text(sub, style: dTiny, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ]),
      );
}

class _DayHead extends StatelessWidget {
  final String day;
  final Engine e;
  const _DayHead(this.day, this.e);
  @override
  Widget build(BuildContext context) {
    final d = dayFromKey(day), t = DateTime.now();
    final ago = DateTime(t.year, t.month, t.day).difference(DateTime(d.year, d.month, d.day)).inHours;
    final name = ago < 12 ? 'Today' : (ago < 36 ? 'Yesterday' : '${dowLabel(d)} ${dayLabel(d)}');
    var km = 0.0;
    for (final x in e.trips) {
      if (dayKey(DateTime.fromMillisecondsSinceEpoch((x['start_t'] as num).toInt())) == day) km += Engine.kmOf(x);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 7),
      child: Row(children: [
        Expanded(child: Text(name, style: dSub.copyWith(fontWeight: FontWeight.w600, color: C.text))),
        if (km > 0) Text('${f1(km)} km', style: dSub),
      ]),
    );
  }
}

class _TripRow extends StatelessWidget {
  final Map<String, Object?> t;
  const _TripRow(this.t, {super.key});

  @override
  Widget build(BuildContext context) {
    final start = DateTime.fromMillisecondsSinceEpoch((t['start_t'] as num).toInt());
    final end = DateTime.fromMillisecondsSinceEpoch((t['end_t'] as num).toInt());
    final km = Engine.kmOf(t), wh = ((t['wh'] as num?) ?? 0).toDouble(), ghost = t['ghost'] == 1;
    final e = AppState.I.engine, a0 = t['soc_start'], a1 = t['soc_end'];
    final soc = a0 is num && a1 is num
        ? ', battery ${e.realSocAt(a0, start.millisecondsSinceEpoch)} to ${e.realSocAt(a1, end.millisecondsSinceEpoch)}%'
        : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Hue.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Hue.rim)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => go(context, TripPage(t)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
            child: Row(children: [
              RouteThumb(t),
              const SizedBox(width: 13),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${hm(start)}–${hm(end)}', style: dBody.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                      ghost
                          ? 'GPS error, not counted'
                          : '${dur(end.difference(start))}$soc',
                      style: dTiny.copyWith(fontSize: 12.5)),
                  if (t['remote'] == true)
                    Text('by ${'${t['via']}'.isEmpty ? 'another phone' : t['via']}', style: dTiny, maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(ghost ? '0 km' : '${f1(km)} km', style: dNum(17, color: ghost ? C.faint : null)),
                const SizedBox(height: 5),
                Text(km > 0.2 && wh > 0 && !ghost ? '${f0(wh / km)} Wh/km' : '', style: dTiny.copyWith(fontSize: 12.5)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
