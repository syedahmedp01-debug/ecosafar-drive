import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_state.dart';
import '../../bms/bms_service.dart';
import '../../cloud/cloud_car.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../logic/engine.dart';
import '../widgets/car_dash.dart';
import '../widgets/common.dart';
import '../widgets/inbox_card.dart';
import 'trips_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: Listenable.merge([a.engine, a.bms, a.gps, a.uploader, a.cloud, a.remote, a.inbox]),
      builder: (context, _) {
        final e = a.engine;
        // this phone is not with the car: show the car as the phone that is with it reports it
        // (or, if this phone never saw the car, as the cloud last knew it)
        final fromCloud = a.cloud.hasCar && ((e.carOff && a.cloud.liveElsewhere) || e.d == null);
        final unread = a.inbox.unread.reversed.take(3);
        return ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 24), children: [
          const _TopBar(),
          const SizedBox(height: 14),
          for (final m in unread) MessageCard(m),
          if (a.remote.note != null) AlertBanner('EcoSafar', a.remote.note!, 1),
          fromCloud ? _CloudHero(a.cloud) : _Hero(e),
          for (final al in e.active) AlertBanner(al.title, al.body, al.level),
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
    return ListenableBuilder(listenable: Listenable.merge([a.bms, a.engine, a.cloud]), builder: (context, _) => _bar(a));
  }

  Widget _bar(AppState a) {
    final b = a.bms;
    final e = a.engine;
    // the BMS is switched on and off with the car: BMS data = car on, no BMS = car off
    // (unless another phone of this car is with it and reports it on)
    final elsewhere = a.cloud.liveElsewhere ? '${a.cloud.status?['mode'] ?? ''}' : '';
    final (String txt, Color col, IconData ic) = switch (b.state) {
      LinkState.demo => ('Demo', C.blue, Icons.play_circle_outline),
      _ when b.streaming => ('Car on', C.green, Icons.power_settings_new),
      _ when e.tripActive || e.ignition || e.charging => ('Reconnecting', C.warn, Icons.bluetooth_searching),
      LinkState.connected || LinkState.connecting => ('Connecting', C.warn, Icons.bluetooth_searching),
      _ when elsewhere.isNotEmpty =>
        (elsewhere == 'Parked' ? 'Car on' : elsewhere, C.blue, Icons.cloud_outlined),
      _ when a.cfg.bmsId.isEmpty => ('No BMS paired', C.muted, Icons.bluetooth_disabled),
      _ => ('Car off', C.muted, Icons.power_settings_new),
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

String _carTitle() {
  final c = AppState.I.cfg;
  return [c.vehicleModel, c.displayName].where((x) => x.trim().isNotEmpty).join(' · ');
}

/// This phone's car, live: the animated car with speedometer and power meter.
class _Hero extends StatelessWidget {
  final Engine e;
  const _Hero(this.e);

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    final d = e.d;
    final off = e.carOff;
    final demo = a.bms.state == LinkState.demo;
    final live = a.bms.streaming || demo;
    final mode = off
        ? CarDashMode.off
        : switch (e.mode) {
            VehicleMode.charging => CarDashMode.charging,
            VehicleMode.driving => CarDashMode.driving,
            _ => CarDashMode.on,
          };
    final last = a.bms.lastFrameAt;
    final String caption;
    if (a.cfg.bmsId.isEmpty && !demo) {
      caption = 'No BMS paired yet. Ask EcoSafar to pair it (More › EcoSafar admin).';
    } else if (off) {
      caption = last == null
          ? 'Car off. The app connects by itself when you switch the car on.'
          : 'Car switched off ${ago(last)}. The app connects by itself when you switch it on.';
    } else if (!live) {
      caption = 'Reconnecting to the car…';
    } else {
      caption = e.rangeBasis;
    }
    return CarDash(
      mode: mode,
      soc: d?.soc,
      speedKmh: off || !a.gps.hasFix ? 0 : a.gps.speedKmh,
      powerKw: !live || d == null ? 0 : d.powerKw,
      rangeKm: d == null ? null : e.rangeKm,
      fullRangeKm: d == null ? null : e.fullRangeKm,
      title: _carTitle(),
      caption: caption,
    );
  }
}

/// The car as the phone that is with it reports it (this phone is not connected to the car).
class _CloudHero extends StatelessWidget {
  final CloudCar c;
  const _CloudHero(this.c);

  static CarDashMode modeOf(CloudCar c) {
    if (!c.liveElsewhere) return CarDashMode.off;
    return switch ('${c.status?['mode'] ?? ''}') {
      'Driving' => CarDashMode.driving,
      'Charging' => CarDashMode.charging,
      _ => CarDashMode.on,
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = c.status!;
    num? n(String k) => s[k] is num ? s[k] as num : null;
    String v(String k, String Function(num) f) => n(k) == null ? '—' : f(n(k)!);
    final soc = n('soc');
    final mode = modeOf(c);
    final lat = n('lat'), lon = n('lon');
    final gpsT = n('gps_t');
    final volt = n('voltage'), amp = n('current');
    final markColor = mode == CarDashMode.off ? C.blue : CarDash.colorOf(mode);
    final live = mode != CarDashMode.off;
    return Column(children: [
      CarDash(
        mode: mode,
        soc: soc?.round(),
        speedKmh: live ? (n('spd') ?? 0).toDouble() : 0,
        powerKw: live && volt != null && amp != null ? volt * amp / 1000 : 0,
        rangeKm: n('range_km')?.toDouble(),
        title: _carTitle(),
        caption: live
            ? 'Live from ${c.via}, which is with the car · ${ago(c.seen)}'
            : 'Car off. Last report ${ago(c.seen)}${c.fromOtherPhone ? ' from ${c.via}' : ''}.',
      ),
      Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          StatGrid([
            Stat('Today', v('today_km', f1), 'km', color: C.blue),
            Stat('Odometer', v('odo_km', thousands), 'km'),
            Stat('Battery', v('batt_temp', f0), '°C'),
            Stat('Voltage', v('voltage', f1), 'V'),
            Stat('Current', v('current', f1), 'A'),
            Stat('Cell spread', v('delta_mv', f0), 'mV'),
          ]),
          const Hint('This phone is not connected to the car. These are the car\'s latest figures from EcoSafar.'),
        ]),
      ),
      if (lat != null && lon != null && lat != 0)
        Box(
          title: 'Where the car is',
          trailing: gpsT == null ? null : Text(ago(DateTime.fromMillisecondsSinceEpoch(gpsT.toInt())), style: tSmall),
          child: Column(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 190,
                child: FlutterMap(
                  key: ValueKey('$lat,$lon'),
                  options: MapOptions(
                    initialCenter: LatLng(lat.toDouble(), lon.toDouble()),
                    initialZoom: 15,
                    backgroundColor: C.bg2,
                    interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'pk.ecosafar.ecosafar_drive',
                      tileBuilder: darkModeTileBuilder,
                    ),
                    MarkerLayer(markers: [
                      Marker(
                        point: LatLng(lat.toDouble(), lon.toDouble()),
                        width: 22,
                        height: 22,
                        child: Container(
                          decoration: BoxDecoration(
                              color: markColor, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                        ),
                      ),
                    ]),
                    const SimpleAttributionWidget(source: Text('OpenStreetMap contributors')),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse('https://maps.google.com/?q=$lat,$lon'), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.place_outlined, size: 18),
                label: const Text('Open in Google Maps'),
              ),
            ),
          ]),
        ),
    ]);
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
        Stat('Voltage', d == null ? '—' : f1(d.voltage), 'V', icon: Icons.electric_bolt),
        Stat('Current', d == null ? '—' : f1(d.current), 'A',
            icon: Icons.swap_vert, color: d == null ? null : (d.current >= 0 ? C.green : C.blue)),
        Stat('Energy left', f1(e.usableWh / 1000), 'kWh', icon: Icons.bolt),
        Stat('Battery', bt == null ? 'N/A' : f0(bt), bt == null ? '' : '°C',
            icon: Icons.thermostat, color: bt == null ? C.warn : (bt >= 45 ? C.danger : null)),
        Stat('Cell spread', d == null ? '—' : f0(d.deltaMv), 'mV',
            icon: Icons.align_vertical_center, color: d != null && d.deltaMv > 50 ? C.warn : null),
        Stat('Odometer', thousands(e.odoNowKm), 'km', icon: Icons.add_road),
        Stat('Speed', f0(gps.hasFix ? gps.speedKmh : 0), 'km/h', icon: Icons.speed),
        left != null
            ? Stat('At this power', left >= 90 ? f1(left / 60) : f0(left), left >= 90 ? 'h' : 'min', icon: Icons.timer_outlined)
            : const Stat('At this power', '—', '', icon: Icons.timer_outlined),
        Stat('Cycles', d == null ? '—' : '${d.cycles}', '', icon: Icons.loop),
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
