import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_state.dart';
import '../../bms/bms_service.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../logic/engine.dart';
import '../widgets/common.dart';
import '../widgets/pair_car.dart';
import 'trips_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: Listenable.merge([a.engine, a.bms, a.gps, a.uploader]),
      builder: (context, _) {
        final e = a.engine;
        return ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 24), children: [
          const _TopBar(),
          const SizedBox(height: 14),
          _Hero(e),
          for (final al in e.active) AlertBanner(al.title, al.body, al.level),
          const PairCarBanner(),
          _Now(e),
          _TripCard(e),
          _Today(e),
          _Styles(e),
          const _Footer(),
        ]);
      },
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar();
  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(listenable: a.bms, builder: (context, _) => _bar(a));
  }

  Widget _bar(AppState a) {
    final b = a.bms;
    final (txt, col, ic) = switch (b.state) {
      LinkState.connected => (b.streaming ? 'BMS live' : 'BMS connected', C.green, Icons.bluetooth_connected),
      LinkState.demo => ('Demo', C.blue, Icons.play_circle_outline),
      LinkState.connecting => ('Connecting', C.warn, Icons.bluetooth_searching),
      LinkState.scanning => ('Searching', C.warn, Icons.bluetooth_searching),
      LinkState.idle => ('BMS offline', C.muted, Icons.bluetooth_disabled),
    };
    return Row(children: [
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const BrandWordmark(size: 24),
        Text(a.cfg.displayName, style: tSmall),
      ]),
      const Spacer(),
      Pill(txt, color: col, icon: ic),
    ]);
  }
}

class _Hero extends StatelessWidget {
  final Engine e;
  const _Hero(this.e);

  @override
  Widget build(BuildContext context) {
    final d = e.d;
    final b = AppState.I.bms;
    if (d == null) {
      return Box(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [C.card2, C.card]),
        child: Row(children: [
          GaugeRing(value: 0, size: 120, child: Icon(Icons.bluetooth_searching, color: C.muted.withValues(alpha: 0.7), size: 34)),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Waiting for the battery', style: tTitle),
              const SizedBox(height: 6),
              Text(b.status, style: tSmall),
              const SizedBox(height: 6),
              Text(AppState.I.cfg.bmsId.isEmpty
                  ? 'No BMS paired yet. Ask EcoSafar to pair it (More › Admin).'
                  : 'The app connects by itself when the BMS is on and nearby.',
                  style: tSmall),
            ]),
          ),
        ]),
      );
    }
    final modeColor = switch (e.mode) {
      VehicleMode.charging => C.green,
      VehicleMode.driving => C.blue,
      VehicleMode.on => C.teal,
      VehicleMode.parked => C.muted,
    };
    return Box(
      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [C.card2, C.card]),
      child: Column(children: [
        Row(children: [
          GaugeRing(
            value: d.soc / 100,
            size: 150,
            color: d.soc <= 15 ? C.danger : null,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${d.soc}', style: numStyle(44, weight: FontWeight.w700)),
              Text('% battery', style: tSmall),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Range', style: tLabel),
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text(f0(e.rangeKm), style: numStyle(46, color: C.green, weight: FontWeight.w700)),
                const SizedBox(width: 4),
                const Text('km', style: tLabel),
              ]),
              Text(e.rangeBasis, style: tSmall),
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                Pill(e.modeLabel, color: modeColor),
                Pill('Full ≈ ${f0(e.fullRangeKm)} km', color: C.blue),
              ]),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        const Divider(height: 1, color: C.line),
        const SizedBox(height: 14),
        StatGrid([
          Stat('Voltage', f1(d.voltage), 'V', size: 20),
          Stat('Current', f1(d.current), 'A', size: 20, color: d.current >= 0 ? C.green : C.blue),
          Stat('Power', f1(d.powerKw.abs()), 'kW', size: 20),
        ]),
      ]),
    );
  }
}

class _Now extends StatelessWidget {
  final Engine e;
  const _Now(this.e);

  @override
  Widget build(BuildContext context) {
    final d = e.d;
    final gps = AppState.I.gps;
    final bt = d?.battTemp;
    final left = e.minutesLeftNow;
    return Box(
      title: 'Now',
      child: StatGrid([
        Stat('Speed', f0(gps.speedKmh), 'km/h', icon: Icons.speed),
        Stat('Energy left', f1(e.usableWh / 1000), 'kWh', icon: Icons.bolt),
        Stat('Battery', bt == null ? 'N/A' : f0(bt), bt == null ? '' : '°C',
            icon: Icons.thermostat, color: bt == null ? C.warn : (bt >= 45 ? C.danger : null)),
        Stat('Cell spread', d == null ? '—' : f0(d.deltaMv), 'mV',
            icon: Icons.align_vertical_center, color: d != null && d.deltaMv > 50 ? C.warn : null),
        Stat('Odometer', thousands(e.odoNowKm), 'km', icon: Icons.add_road),
        left != null
            ? Stat('At this power', left >= 90 ? f1(left / 60) : f0(left), left >= 90 ? 'h' : 'min', icon: Icons.timer_outlined)
            : Stat('Cycles', d == null ? '—' : '${d.cycles}', '', icon: Icons.loop),
      ]),
    );
  }
}

class _TripCard extends StatelessWidget {
  final Engine e;
  const _TripCard(this.e);

  @override
  Widget build(BuildContext context) {
    if (e.tripActive) {
      final w = e.tripWhKm, k = e.tripKmAh;
      return Box(
        title: 'Trip in progress',
        accent: C.blue,
        trailing: Pill(dur(e.tripDuration), color: C.blue, icon: Icons.timer_outlined),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TripDetailPage(live: true))),
        child: StatGrid([
          Stat('Distance', f1(e.tripKm), 'km', color: C.blue),
          Stat('Used', f2(e.tripNetWh / 1000), 'kWh'),
          Stat('Regen', f2(e.tripRegenWh / 1000), 'kWh', color: C.green),
          Stat('Wh/km', w == null ? '—' : f0(w), ''),
          Stat('km per Ah', k == null ? '—' : f2(k), ''),
          Stat('Top speed', f0(e.tripMaxSpd), 'km/h'),
        ]),
      );
    }
    if (e.trips.isEmpty) {
      return const Box(
        title: 'Trips',
        child: EmptyNote(Icons.route_outlined, 'Trips are recorded automatically when the car moves.'),
      );
    }
    final t = e.trips.first;
    final km = (t['km'] as num).toDouble(), wh = (t['wh'] as num).toDouble();
    final start = DateTime.fromMillisecondsSinceEpoch(t['start_t'] as int);
    final end = DateTime.fromMillisecondsSinceEpoch(t['end_t'] as int);
    final score = t['score'] as int?;
    return Box(
      title: 'Last trip · ${dateTimeLabel(start)}',
      trailing: score == null ? null : Pill('Score $score', color: score >= 80 ? C.green : (score >= 60 ? C.warn : C.danger)),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TripDetailPage(trip: t))),
      child: StatGrid([
        Stat('Distance', f1(km), 'km'),
        Stat('Time', dur(end.difference(start)), ''),
        Stat('Wh/km', km > 0.2 ? f0(wh / km) : '—', ''),
      ]),
    );
  }
}

class _Today extends StatelessWidget {
  final Engine e;
  const _Today(this.e);

  @override
  Widget build(BuildContext context) {
    final s = e.summarize(1);
    return Box(
      title: 'Today',
      child: StatGrid([
        Stat('Driven', f1(s.km), 'km'),
        Stat('Energy', f1(s.kwh), 'kWh'),
        Stat('Cost', rs(s.cost), ''),
        // savings compare per km driven: meaningless before the car has moved
        Stat('Saved vs petrol', s.km >= 0.5 ? rs(s.saved) : '—', '', color: C.green),
        Stat('CO₂ avoided', s.km >= 0.5 ? f1(s.co2SavedKg) : '—', 'kg', color: C.teal),
        Stat('Avg', s.km > 0.5 ? f0(s.whPerKm) : '—', 'Wh/km'),
      ]),
    );
  }
}

class _Styles extends StatelessWidget {
  final Engine e;
  const _Styles(this.e);

  @override
  Widget build(BuildContext context) {
    final city = e.rangeAtBin(1), road = e.rangeAtBin(3), slow = e.rangeAtBin(0);
    if (city == null && road == null && slow == null) {
      return const Box(
        title: 'Range by driving style',
        child: Hint('After a few drives, the app shows your range in traffic, in the city and on the highway.'),
      );
    }
    Widget row(String label, double? km, IconData ic) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Icon(ic, color: C.muted, size: 18),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: tBody)),
            Text(km == null ? 'learning…' : '${f0(km)} km', style: numStyle(17, color: km == null ? C.faint : C.text)),
          ]),
        );
    return Box(
      title: 'Range by driving style',
      child: Column(children: [
        row('Traffic (0–20 km/h)', slow, Icons.traffic_outlined),
        row('City (20–40 km/h)', city, Icons.location_city_outlined),
        row('Highway (60–80 km/h)', road, Icons.add_road),
      ]),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();
  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(listenable: a.uploader, builder: (context, _) => _body(a));
  }

  Widget _body(AppState a) {
    final phone = a.cfg.supportPhone.replaceAll(' ', '');
    return Column(children: [
      Row(children: [
        Icon(a.cfg.cloudReady ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, size: 16, color: C.muted),
        const SizedBox(width: 6),
        Expanded(child: Text(a.uploader.summary, style: tSmall)),
      ]),
      const SizedBox(height: 12),
      if (phone.isNotEmpty)
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse('tel:$phone')),
              icon: const Icon(Icons.call_outlined, size: 18),
              label: const Text('Call EcoSafar'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse('https://wa.me/${phone.replaceAll('+', '')}'),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.chat_outlined, size: 18),
              label: const Text('WhatsApp'),
            ),
          ),
        ]),
    ]);
  }
}
