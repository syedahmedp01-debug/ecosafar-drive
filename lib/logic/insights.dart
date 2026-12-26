import 'dart:math' as math;

import '../core/format.dart';
import '../core/mathx.dart';
import '../data/config.dart';
import 'engine.dart';

/// Where a tap on an insight leads.
enum InsightLink { none, status, cells, health, charging, energy, trip, impact }

/// Something the app found out by itself from this car's own readings. Plain statistics on the
/// phone: each one says what it is based on, so that anybody can check it.
class Insight {
  final String id, title, body;
  final int level; // -1 good news, 0 to know, 1 to watch, 2 to act on
  final List<String> evidence;
  final InsightLink link;
  final Map<String, Object?>? trip;

  /// How sure: "Measured", "Learned from 17 charges", "Estimate".
  final String basis;
  const Insight(this.id, this.level, this.title, this.body,
      {this.evidence = const [], this.link = InsightLink.none, this.basis = 'Measured', this.trip});
}

/// A cell whose resistance stands out: above 3 mΩ and more than 30 % above the others.
bool isHighIr(double r, double med) => r > 3 && r > med * 1.3;

/// All findings, the most useful first.
List<Insight> findInsights(Engine e, AppConfig cfg, {DateTime? at}) {
  final now = at ?? DateTime.now(), nowMs = now.millisecondsSinceEpoch;
  final out = <Insight>[];
  final b = e.book.now;
  final day = 86400000;

  // ---------------------------------------------------------------- recording
  final week = [for (final g in e.book.stops) if (nowMs - g.to < 7 * day) g];
  if (week.isNotEmpty) {
    final lost = week.fold<int>(0, (a, g) => a + g.ms);
    final why = <String, int>{};
    for (var i = 0; i < e.book.stops.length && i < e.book.stopWhy.length; i++) {
      if (nowMs - e.book.stops[i].to >= 7 * day) continue;
      final w = e.book.stopWhy[i], k = w.isEmpty ? e.book.stops[i].why : w;
      why[k] = (why[k] ?? 0) + 1;
    }
    final top = why.isEmpty ? 'not known' : (why.entries.toList()..sort((x, y) => y.value.compareTo(x.value))).first.key;
    out.add(Insight(
        'stops',
        lost > 3 * 3600000 || week.length > 5 ? 2 : 1,
        week.length == 1 ? 'The phone stopped the recording once this week' : 'The phone stopped the recording ${week.length} times this week',
        'Together ${dur(Duration(milliseconds: lost))}. Reason${why.length > 1 ? ', most often' : ''}: $top. Energy and charging in these times are '
            'filled in from the BMS counter, only the route is lost.',
        evidence: [for (final g in week.take(5)) '${dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(g.from))}: ${dur(Duration(milliseconds: g.ms))}'],
        link: InsightLink.status,
        basis: 'From Android\'s own record'));
  }

  if (b != null) {
    // -------------------------------------------------------------- the false 100 %
    final ff = b.lastFalseFull;
    if (ff != null && nowMs - ff.t < 45 * day) {
      final n = b.soc.falseFull.length;
      out.add(Insight(
          'false_full',
          1,
          'The ${ff.shown}% on ${dayLabel(DateTime.fromMillisecondsSinceEpoch(ff.t))} was really about ${ff.real}%',
          'One cell reached the top before the others, so the BMS stopped the charger and showed ${ff.shown}%. '
              'This app counts what really went in and shows that number instead.',
          evidence: [
            if (ff.cellMax > 0) 'Highest cell ${f3(ff.cellMax)} V, lowest ${f3(ff.cellMin)} V at that moment',
            '${n == 1 ? 'Once' : '$n times'} in ${b.rowCount > 0 ? dur(Duration(milliseconds: nowMs - b.from)) : 'the stored data'}',
          ],
          link: InsightLink.cells));
    }
    final full = [for (final s in b.sessions) if (s.full) s.end];
    if (b.sessions.length >= 4 && (full.isEmpty || nowMs - full.first > 21 * day)) {
      out.add(Insight(
          'full_charge',
          1,
          'Give the battery one complete charge',
          'Leave the charger connected until the current stops by itself. At the top the BMS balances the 24 cells and sets '
              'its percentage right again. Once every two or three weeks is enough.',
          evidence: [
            full.isEmpty
                ? 'No complete charge in ${b.sessions.length} recorded sessions'
                : 'Last complete charge: ${dayLabel(DateTime.fromMillisecondsSinceEpoch(full.first))}',
          ],
          link: InsightLink.charging,
          basis: 'From ${b.sessions.length} sessions'));
    }

    // -------------------------------------------------------------- capacity and health
    final cap = b.capacity;
    if (cap.realAh != null) {
      final soh = cap.realAh! / cfg.ratedAh * 100;
      final bms = b.health.bms;
      out.add(Insight(
          'capacity',
          soh >= 90 ? -1 : (soh >= 80 ? 0 : 1),
          'Your battery really holds ${cap.realAh} Ah',
          'That is ${f0(soh)}% of the ${f0(cfg.ratedAh)} Ah it was sold with'
              '${bms != null && bms > soh + 2 ? '. The BMS itself says $bms% health: it does not measure, it only counts cycles' : ''}.',
          evidence: [
            for (final t in cap.tests.reversed.take(3))
              '${dayLabel(DateTime.fromMillisecondsSinceEpoch(t.to))}: ${f0(t.minAh)} Ah counted from full down to ${t.socEnd}%',
          ],
          link: InsightLink.health,
          basis: cap.confidence == 'high' ? 'Measured, high confidence' : 'Measured, medium confidence'));
    } else if (b.rowCount > 200) {
      out.add(Insight(
          'capacity_open',
          0,
          'The real capacity is not measured yet',
          'It needs one complete charge and then normal driving down to about 15%, on one charge. Nothing else to do: '
              'the app notices it by itself.',
          evidence: [if (cap.deepest != null) 'Deepest so far after a complete charge: ${cap.deepest}%'],
          link: InsightLink.health,
          basis: 'Not measured'));
    }
    final h = b.health;
    if (h.yearsLeft != null && h.measured != null) {
      out.add(Insight(
          'life',
          -1,
          h.yearsLeft! >= 15 ? 'The battery outlasts the car at your pace' : 'About ${f0(h.yearsLeft!)} more years above 80% health',
          'You use about ${h.usedPerDay}% a day. ${h.expected == null ? '' : 'For its age and use, ${f0(h.expected!)}% health is expected; yours is ${h.measured}%.'}',
          evidence: [
            if (h.cycles != null) '${f0(h.cycles!)} full cycles so far, rated for ${f0(cfg.ratedCycles)}',
            if (h.ageYears != null) 'In use for ${h.ageYears! < 1 ? '${f0(h.ageYears! * 12)} months' : '${f1(h.ageYears!)} years'}',
          ],
          link: InsightLink.health,
          basis: 'Estimate'));
    }

    // -------------------------------------------------------------- charging habits
    final nx = b.next;
    if (nx != null && !e.charging) {
      final t = now.add(Duration(hours: nx.hours));
      final when = nx.hours <= 3
          ? 'soon'
          : (t.day == now.day && nx.hours < 24
              ? 'today around ${two(t.hour)}:00'
              : '${dowLabel(t)} ${t.hour < 5 ? 'night' : (t.hour < 12 ? 'morning' : (t.hour < 17 ? 'afternoon' : 'evening'))}');
      out.add(Insight(
          'next_charge',
          0,
          'You will probably charge $when',
          'You use about ${nx.socPerDay}% a day and usually plug in at about ${nx.usualSoc}%.'
              '${nx.share != null && nx.share! >= 50 ? ' ${nx.share}% of your charging is at one place.' : ''}',
          evidence: ['Usual start: the middle of the last ${math.min(15, nx.sessions)} sessions', 'Daily use: the last 7 days'],
          link: InsightLink.charging,
          basis: 'Learned from ${nx.sessions} charges'));
    }
    final amps = [for (final s in b.sessions) if (s.ah > 15 && !s.estimated && s.gapMs < 1800000) s];
    if (amps.length >= 5) {
      final last = amps.first, med = median([for (final s in amps.skip(1).take(12)) s.maxA]);
      if (med > 5 && last.maxA < med * 0.72) {
        out.add(Insight(
            'slow_charge',
            1,
            'The last charge was slower than usual',
            'It peaked at ${f0(last.maxA)} A, normally it is about ${f0(med)} A. Low mains voltage, a long extension lead or a '
                'loose plug are the usual reasons.',
            evidence: ['${dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(last.start))}, ${f0(last.ah)} Ah in ${dur(last.length)}'],
            link: InsightLink.charging));
      }
    }
    final low = b.days.take(30).where((d) => d.min <= 8).length;
    if (low >= 3) {
      out.add(Insight('deep', 1, 'The battery was nearly empty on $low of the last ${math.min(30, b.days.length)} days',
          'LiFePO4 cells last longest between about 15% and 90%. Plugging in a little earlier costs nothing.',
          evidence: ['Lowest: ${b.days.take(30).map((d) => d.min).reduce(math.min)}%'], link: InsightLink.health));
    }

    // -------------------------------------------------------------- when the car is used
    final slots = <(double, int, int)>[];
    for (var d = 0; d < 7; d++) {
      for (var hr = 0; hr < 24; hr++) {
        slots.add((b.useByHour[d][hr], d, hr));
      }
    }
    final all = slots.fold<double>(0, (a, s) => a + s.$1);
    if (all > 5 && b.days.length >= 7) {
      final byHour = List<double>.generate(24, (hr) => [for (var d = 0; d < 7; d++) b.useByHour[d][hr]].reduce((x, y) => x + y));
      final best = List.generate(24, (i) => i)..sort((x, y) => byHour[y].compareTo(byHour[x]));
      final a1 = best.first, a2 = best.firstWhere((x) => (x - a1).abs() > 2, orElse: () => a1);
      final share = (byHour[a1] + byHour[a2]) / all * 100;
      if (share > 20 && a1 != a2) {
        final p = [a1, a2]..sort();
        out.add(Insight('hours', 0, 'Most energy is used around ${two(p[0])}:00 and ${two(p[1])}:00',
            '${f0(share)}% of the week\'s energy goes out in these two hours. Charging that ends before ${two(p[0])}:00 fits your day best.',
            evidence: ['${b.days.length} days of readings'], link: InsightLink.energy, basis: 'Learned from ${b.days.length} days'));
      }
    }
  }

  // ---------------------------------------------------------------- cells
  final weak = e.weakestCell;
  if (weak != null) {
    out.add(Insight(
        'weak_cell',
        e.weakestShare > 0.7 ? 1 : 0,
        'Cell ${weak + 1} is the first to get low',
        'When the battery is below 30%, this cell is the lowest ${f0(e.weakestShare * 100)}% of the time. It decides when the car stops, '
            'so it is the one to watch.',
        evidence: ['${e.lowCellCount.fold<int>(0, (a, x) => a + x)} readings below 30% under load'],
        link: InsightLink.cells));
  }
  final ir = e.cellIrMilli;
  if (ir.length > 3) {
    final m = median(ir);
    final bad = [for (var i = 0; i < ir.length; i++) if (isHighIr(ir[i], m)) i];
    if (bad.isNotEmpty) {
      out.add(Insight('cell_ir', 2, 'Cell ${bad.map((i) => i + 1).join(', ')} has a high resistance',
          'More than 30% above the others. Most often it is a loose or dirty busbar, not the cell. Ask EcoSafar to check the bolts.',
          evidence: [for (final i in bad.take(4)) 'Cell ${i + 1}: ${f2(ir[i])} mΩ, the middle of all cells is ${f2(m)} mΩ'],
          link: InsightLink.cells,
          basis: 'From ${e.ir.length} load steps'));
    }
  }

  // ---------------------------------------------------------------- driving
  final real = [
    for (final t in e.trips)
      if (Engine.kmOf(t) >= 3 && ((t['wh'] as num?) ?? 0) > 0) t
  ];
  double use(Map<String, Object?> t) => (t['wh'] as num).toDouble() / Engine.kmOf(t);
  if (real.length >= 8) {
    final last = real.first, base = [for (final t in real.skip(1).take(40)) use(t)];
    final m = median(base), mad = median([for (final x in base) (x - m).abs()]) * 1.4826;
    final up = use(last) / m - 1;
    if (up > 0.15 && use(last) - m > 2 * math.max(mad, m * 0.05)) {
      final v = ((last['avg_spd'] as num?) ?? 0).toDouble();
      final vm = median([for (final t in real.skip(1).take(40)) ((t['avg_spd'] as num?) ?? 0).toDouble()]);
      out.add(Insight(
          'more_use',
          1,
          'The last trip used ${f0(up * 100)}% more than usual',
          '${f0(use(last))} Wh/km, normally ${f0(m)}. '
              '${v > vm * 1.25 ? 'You were faster than usual (${f0(v)} instead of ${f0(vm)} km/h on average).' : (v < vm * 0.7 ? 'Slow traffic is the likely reason (${f0(v)} km/h on average).' : 'If it stays like this, check the tyre pressure and for a dragging brake.')}',
          evidence: ['Compared with your last ${base.length} trips over 3 km'],
          link: InsightLink.trip,
          trip: last));
    }
  }
  int? fast, calm;
  for (var i = 4; i >= 0; i--) {
    if (e.binWhKm(i) != null) {
      fast ??= i;
      if (i < fast && i >= 1) {
        calm = i;
        break;
      }
    }
  }
  if (fast != null && fast >= 3 && calm != null) {
    final f = e.binWhKm(fast)!, c = e.binWhKm(calm)!;
    if (f > c * 1.08) {
      out.add(Insight(
          'speed',
          0,
          '${Engine.binLabels[calm]} instead of ${Engine.binLabels[fast]} km/h gives ${f0((f / c - 1) * 100)}% more range',
          'On a full battery that is about ${f0(e.effCapacity * (1 - cfg.reservePct / 100) * cfg.nominalPackV * (1 / c - 1 / f))} km. Air drag grows with the square of the speed.',
          evidence: [
            for (final i in [calm, fast]) '${Engine.binLabels[i]} km/h: ${f0(e.binWhKm(i)!)} Wh/km over ${f0(e.speedBins[i]![0])} km',
          ],
          link: InsightLink.energy,
          basis: 'Measured on this car'));
    }
  }
  final m30 = e.summarize(30);
  final bp = m30.brakePct;
  if (bp != null && bp >= 6 && m30.km > 20) {
    final rsLost = m30.brakeWh / 1000 / cfg.chargerEff * cfg.kwhPrice;
    out.add(Insight(
        'brakes',
        bp > 18 ? 1 : 0,
        'About ${f0(bp)}% of the energy ends in the brakes',
        'That is ${f1(m30.brakeWh / 1000)} kWh (${rs(rsLost)}) in 30 days. ${m30.regenWh < m30.brakeWh * 0.15 ? 'The motor gives almost nothing back while braking (${f1(m30.regenWh / 1000)} kWh), so letting the car roll out early before a stop saves the most. '
            'EcoSafar can check the regen setting of the motor controller.' : 'The motor won back ${f1(m30.regenWh / 1000)} kWh. Lifting off earlier before a stop gets more of it.'}',
        evidence: [
          'Worked out from every slowing down in your trips, less what air and tyres take',
          'Car and driver taken as 900 kg',
        ],
        link: InsightLink.energy,
        basis: 'Estimate'));
  }
  final jumps = [
    for (final t in e.trips)
      if (nowMs - (t['start_t'] as int) < 14 * day && ((t['dropped'] as num?) ?? 0) > 0) t
  ];
  final ghosts = [for (final t in e.trips) if (nowMs - (t['start_t'] as int) < 30 * day && t['ghost'] == 1) t];
  if (jumps.isNotEmpty || ghosts.isNotEmpty) {
    final pts = jumps.fold<int>(0, (a, t) => a + (t['dropped'] as num).toInt());
    final km = ghosts.fold<double>(0, (a, t) => a + ((t['km'] as num?) ?? 0).toDouble());
    out.add(Insight(
        'gps',
        0,
        ghosts.isEmpty ? '$pts false GPS points were taken out' : '${f0(km)} km that the GPS made up do not count',
        'The phone\'s GPS jumped to places no car could have reached in that time'
            '${ghosts.isEmpty ? '' : ', or reported a drive while the battery gave no energy'}. Routes, distance and costs are worked out without them.',
        evidence: [
          if (jumps.isNotEmpty) '${jumps.length} trip${jumps.length == 1 ? '' : 's'} in 14 days',
          if (ghosts.isNotEmpty) '${ghosts.length} trip${ghosts.length == 1 ? '' : 's'} without energy in 30 days',
        ],
        link: InsightLink.none));
  }

  // ---------------------------------------------------------------- money
  if (m30.km > 30 && m30.saved > 0) {
    final pay = e.paybackMonths;
    out.add(Insight(
        'money',
        -1,
        '${rs(m30.saved)} less than petrol in 30 days',
        'You paid about ${rs(m30.cost)} for electricity; the same ${f0(m30.km)} km would have cost ${rs(m30.petrolCost)} in petrol.'
            '${pay != null ? ' At this pace the conversion has paid for itself in ${f0(pay)} months.' : ''}',
        evidence: [
          '${f0(cfg.kwhPrice)} Rs per unit, ${f0(cfg.petrolPrice)} Rs per litre, ${f1(cfg.petrolKmL)} km per litre',
        ],
        link: InsightLink.impact,
        basis: 'Worked out from your prices'));
  }

  // problems first, then the freshest kind of news, good news in between
  const rank = {2: 0, 1: 1, 0: 2, -1: 2};
  final i = {for (var k = 0; k < out.length; k++) out[k]: k};
  out.sort((x, y) {
    final c = rank[x.level]!.compareTo(rank[y.level]!);
    return c != 0 ? c : i[x]!.compareTo(i[y]!);
  });
  return out;
}
