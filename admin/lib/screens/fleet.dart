import 'package:flutter/material.dart';

import '../analysis.dart';
import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../fleet.dart';
import '../live.dart';
import '../store.dart';
import '../ui/widgets/kit.dart';
import '../widgets/bits.dart';
import '../widgets/car_bits.dart';
import '../widgets/sections.dart';
import 'ask.dart';
import 'control_panel.dart';
import 'insights_panel.dart';
import 'reports.dart';
import 'vehicle.dart';

void openCar(BuildContext context, String id) => Navigator.push(context, MaterialPageRoute(builder: (_) => VehiclePage(id)));

class FleetScreen extends StatefulWidget {
  const FleetScreen({super.key});
  @override
  State<FleetScreen> createState() => _FleetScreenState();
}

class _FleetScreenState extends State<FleetScreen> {
  String filter = 'all';
  String search = '';

  static final _filters = <String, (String, bool Function(Car))>{
    'all': ('All', (c) => true),
    'online': ('Online', (c) => c.online),
    'driving': ('Driving', (c) => c.driving),
    'charging': ('Charging', (c) => c.charging),
    'problem': ('Needs attention', (c) => c.problem),
    'offline': ('Offline', (c) => !c.online),
  };

  @override
  Widget build(BuildContext context) {
    final f = Fleet.I;
    final layout = Layout.of('fleet');
    return ListenableBuilder(
      listenable: f,
      builder: (context, _) {
        final cars = f.cars;
        final sections = [
          Section('today', 'Today', Icons.today_outlined, (_) => _today(cars)),
          Section('attention', 'Needs attention', Icons.warning_amber_rounded, (_) => _attention(cars)),
          Section('totals', 'Fleet totals and CO₂', Icons.eco_outlined, (_) => _totals(cars)),
          Section('compare', 'Compare cars', Icons.leaderboard_outlined, (_) => _Compare(cars), open: false),
        ];
        return SectionList(
          layout: layout,
          sections: sections,
          onRefresh: f.refresh,
          header: [
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Row(children: [
                const BrandMark(size: 34),
                const SizedBox(width: 8),
                const Expanded(child: Align(alignment: Alignment.centerLeft, child: BrandWordmark(size: 22))),
                IconButton(onPressed: () => messageAll(context), icon: Icon(Icons.campaign_outlined, color: C.muted), tooltip: 'Message all customers'),
                ValueListenableBuilder(
                  valueListenable: f.busy,
                  builder: (context, busy, _) => busy
                      ? const SizedBox(width: 48, height: 48, child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))))
                      : IconButton(onPressed: f.refresh, icon: Icon(Icons.refresh, color: C.muted), tooltip: 'Refresh'),
                ),
              ]),
            ),
            _Headline(f),
            if (f.error != null)
              Panel(child: Hint(cars.isEmpty ? f.error! : '${f.error} Showing the last known data.', color: C.warn, icon: Icons.cloud_off_outlined)),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(children: [
                Expanded(child: _BigButton(Icons.auto_awesome, 'Ask AI', 'about all cars', C.blue, () => askAi(context))),
                const SizedBox(width: 10),
                Expanded(child: _BigButton(Icons.insert_chart_outlined, 'Reports', 'month by month', C.green, () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportsPage())))),
              ]),
            ),
            _cars(f),
          ],
        );
      },
    );
  }

  Widget _today(List<Car> cars) {
    int count(bool Function(Car) t) => cars.where(t).length;
    final km = cars.fold<double>(0, (a, c) => a + (_seenToday(c) ? (c.todayKm ?? 0) : 0));
    final problems = count((c) => checks(c, fleet: cars).any((f) => f.level != Level.good));
    return StatGrid([
      Stat('Online', '${count((c) => c.online)}', 'of ${cars.length}', icon: Icons.wifi_tethering),
      Stat('Driving', '${count((c) => c.driving)}', '', icon: Icons.directions_car),
      Stat('Charging', '${count((c) => c.charging)}', '', icon: Icons.ev_station),
      Stat('Driven', f1(km), 'km', icon: Icons.route),
      Stat('Battery avg.', _avg(cars), '%', icon: Icons.battery_5_bar),
      Stat('Attention', '$problems', '', color: problems > 0 ? C.warn : null, icon: Icons.warning_amber_rounded),
    ]);
  }

  static String _avg(List<Car> cars) {
    final l = [for (final c in cars) if (c.soc != null) c.soc!];
    return l.isEmpty ? '—' : f0(l.reduce((a, b) => a + b) / l.length);
  }

  Widget _cars(Fleet f) {
    final q = search.trim().toLowerCase();
    final list = f.cars.where(_filters[filter]!.$2).where((c) => q.isEmpty || '${c.id} ${c.customer} ${c.phone}'.toLowerCase().contains(q)).toList();
    return Column(children: [
      if (f.cars.length > 1) ...[
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final e in _filters.entries)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                    label: Text('${e.value.$1} ${f.cars.where(e.value.$2).length}'), selected: filter == e.key, onSelected: (_) => setState(() => filter = e.key)),
              ),
          ]),
        ),
        const SizedBox(height: 10),
      ],
      if (f.cars.length > 5)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            onChanged: (s) => setState(() => search = s),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Car number, customer or phone', isDense: true),
          ),
        ),
      if (f.cars.isEmpty && f.updated != null && f.error == null)
        const Panel(
          child: EmptyNote(Icons.directions_car_outlined,
              'No cars yet. A car appears here a few minutes after its customer registers in EcoSafar Drive (Customers tab).'),
        )
      else if (f.cars.isEmpty && f.error == null)
        const Skeleton(heights: [190, 190])
      else if (list.isEmpty && f.cars.isNotEmpty)
        const Panel(child: EmptyNote(Icons.filter_alt_off_outlined, 'No car matches.')),
      for (final c in list) LiveCarCard(c, key: ValueKey(c.id), onTap: () => openCar(context, c.id)),
    ]);
  }

  Widget _attention(List<Car> cars) {
    final all = [
      for (final c in cars)
        for (final x in checks(c, fleet: cars))
          if (x.level != Level.good) (c, x)
    ]..sort((a, b) => a.$2.level.index.compareTo(b.$2.level.index));
    if (all.isEmpty) return const EmptyNote(Icons.check_circle_outline, 'All cars are fine in their last report.');
    return MoreList(all, (x) => FindingTile(x.$2, car: x.$1.id, onTap: () => openCar(context, x.$1.id)), key: ValueKey(all.length), step: 5);
  }

  Widget _totals(List<Car> cars) {
    final l = [for (final c in _oncePerBattery(cars)) if (lifetime(c) case final x?) x];
    final km = l.fold<double>(0, (a, x) => a + x.km), kwh = l.fold<double>(0, (a, x) => a + x.kwh), co2 = l.fold<double>(0, (a, x) => a + x.co2);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      StatGrid([
        Stat('CO₂ avoided', l.isEmpty ? '—' : thousands(co2), 'kg', color: C.green),
        Stat('Petrol not burnt', l.isEmpty ? '—' : thousands(km / 14), 'L'),
        Stat('Electric km', l.isEmpty ? '—' : thousands(km), 'km'),
        Stat('Energy used', l.isEmpty ? '—' : thousands(kwh), 'kWh'),
      ], cols: 2),
      const Hint('Estimate since each app began recording, against a petrol Mehran with 14 km per litre. A battery that appears in two entries counts once.'),
    ]);
  }

  static List<Car> _oncePerBattery(List<Car> cars) {
    final seen = <String>{};
    return [
      for (final c in cars)
        if ('${c.device['bms_id'] ?? ''}'.trim().isEmpty || seen.add('${c.device['bms_id']}'.trim())) c
    ];
  }

  static bool _seenToday(Car c) => c.seen != null && dayKey(c.seen!) == dayKey(DateTime.now());
}

/// One sentence on the whole fleet.
class _Headline extends StatelessWidget {
  final Fleet f;
  const _Headline(this.f);
  @override
  Widget build(BuildContext context) {
    final cars = f.cars;
    int count(bool Function(Car) t) => cars.where(t).length;
    final d = count((c) => c.driving), ch = count((c) => c.charging), acts = cars.where((c) => checks(c, fleet: cars).any((x) => x.level == Level.act)).length;
    final parts = [if (d > 0) '$d driving', if (ch > 0) '$ch charging'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(cars.isEmpty ? 'Your fleet' : (parts.isEmpty ? 'All cars are parked' : parts.join(', ')), style: tHeader.copyWith(fontSize: 30, height: 1.1)),
        const SizedBox(height: 6),
        Row(children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: f.error != null ? C.warn : (acts > 0 ? C.danger : C.green))),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
                [
                  if (acts > 0) '$acts need${acts == 1 ? 's' : ''} you now' else if (cars.isNotEmpty) 'nothing urgent',
                  f.updated == null ? 'last known data' : 'updated ${hm(f.updated!)}, keeps itself up to date',
                ].join(' · '),
                style: tBody.copyWith(color: C.muted)),
          ),
        ]),
      ]),
    );
  }
}

class _BigButton extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final Color color;
  final VoidCallback onTap;
  const _BigButton(this.icon, this.title, this.sub, this.color, this.onTap);
  @override
  Widget build(BuildContext context) => Material(
        color: C.card,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: tBody.copyWith(fontWeight: FontWeight.w600)),
                  Text(sub, style: tSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ]),
          ),
        ),
      );
}

/// The car's card, moved by the live readings when there are any.
class LiveCarCard extends StatelessWidget {
  final Car c;
  final VoidCallback onTap;
  const LiveCarCard(this.c, {super.key, required this.onTap});
  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: LiveFleet.I, builder: (context, _) => CarCard(c, live: LiveFleet.I.of(c.id), onTap: onTap));
}

class _Compare extends StatefulWidget {
  final List<Car> cars;
  const _Compare(this.cars);
  @override
  State<_Compare> createState() => _CompareState();
}

class _CompareState extends State<_Compare> {
  int what = 0;
  // label, status field, unit, decimals, lower is better
  static const _by = [
    ('Efficiency', 'wh_km', 'Wh/km', 0, true),
    ('Health', 'soh', '%', 0, false),
    ('Cell spread', 'delta_mv', 'mV', 0, true),
    ('Battery', 'soc', '%', 0, false),
    ('Odometer', 'odo_km', 'km', 0, false),
  ];

  @override
  Widget build(BuildContext context) {
    final (_, key, unit, dec, low) = _by[what];
    final l = [for (final c in widget.cars) if (n(c.status[key]) != null) (c, n(c.status[key])!)]
      ..sort((a, b) => low ? a.$2.compareTo(b.$2) : b.$2.compareTo(a.$2));
    final top = l.fold<double>(1, (a, x) => x.$2 > a ? x.$2 : a);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (var i = 0; i < _by.length; i++)
            Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: Text(_by[i].$1), selected: what == i, onSelected: (_) => setState(() => what = i))),
        ]),
      ),
      const SizedBox(height: 8),
      if (l.isEmpty) const EmptyNote(Icons.leaderboard_outlined, 'No car has reported this yet.'),
      for (final (c, v) in l)
        InkWell(
          onTap: () => openCar(context, c.id),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(children: [
              Row(children: [
                Expanded(child: Text('${c.id} · ${c.customer}', style: tSmall.copyWith(color: C.text), overflow: TextOverflow.ellipsis)),
                Text('${v.toStringAsFixed(dec)} $unit', style: numStyle(14)),
              ]),
              const SizedBox(height: 4),
              Meter(v / top, color: C.blue, height: 6),
            ]),
          ),
        ),
      Text(low ? 'Best (lowest) first' : 'Highest first', style: tSmall),
    ]);
  }
}
