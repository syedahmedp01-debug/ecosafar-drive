import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_state.dart';
import '../../bms/bms_service.dart';
import '../../core/format.dart';
import '../../logic/battery_analysis.dart';
import '../../logic/engine.dart';
import '../../logic/insights.dart';
import '../drive/car_now.dart';
import '../drive/design.dart';
import '../drive/route.dart';
import '../drive/scene.dart';
import '../pages/energy_page.dart';
import '../pages/hud_page.dart';
import '../pages/insights_page.dart';
import '../pages/reach_page.dart';
import '../pages/share_page.dart';
import '../pages/status_page.dart';
import '../pages/trip_page.dart';
import '../widgets/common.dart' show AlertBanner, BrandWordmark;
import '../widgets/inbox_card.dart';
import '../widgets/news_card.dart';

/// The cockpit: the car in its place and time, what it is doing, and what matters today.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return _UnderBar(ListView(padding: EdgeInsets.zero, children: [
      const _Hero(),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListenableBuilder(
            listenable: Listenable.merge([a.inbox, a.remote]),
            builder: (context, _) => Column(children: [
              for (final m in a.inbox.unread.reversed.take(3)) MessageCard(m),
              if (a.remote.note != null) AlertBanner('EcoSafar', a.remote.note!, 1),
            ]),
          ),
          const _Alerts(),
          const NewsCard(),
          const _Now(),
          const _Doors(),
          LiveBuilder(also: a.engine, builder: (_) => _Trip(a.engine)),
          HistoryBuilder(builder: (_) => _Today(a.engine)),
          HistoryBuilder(builder: (_) => _Found(a.engine)),
          HistoryBuilder(builder: (_) => const _Where()),
          const _Footer(),
        ]),
      ),
    ]));
  }
}

/// The sky goes behind Android's status bar, with icons in a colour that shows on it. Once the sky
/// is scrolled away, the bar gets the page's own colour.
class _UnderBar extends StatefulWidget {
  final Widget child;
  const _UnderBar(this.child);
  @override
  State<_UnderBar> createState() => _UnderBarState();
}

class _UnderBarState extends State<_UnderBar> {
  bool _past = false;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: barStyle(_past ? C.dark : SkyLook.now().night),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          final past = n.metrics.axis == Axis.vertical && n.metrics.pixels > _skyHeight - 8;
          if (n.depth == 0 && past != _past) setState(() => _past = past);
          return false;
        },
        child: Stack(children: [
          widget.child,
          if (_past) Positioned(left: 0, right: 0, top: 0, height: top, child: ColoredBox(color: C.bg)),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- the scene with the main figures

const double _skyHeight = 408;

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    final top = MediaQuery.paddingOf(context).top;
    return LiveBuilder(
      also: Listenable.merge([a.bms, a.cloud, a.engine]),
      builder: (context) {
        final n = CarNow.read(), look = SkyLook.now();
        final driving = n.state == CarState.driving;
        return SizedBox(
          height: _skyHeight + top,
          child: Stack(children: [
            Positioned.fill(
              child: CarScene(
                  state: n.state,
                  speed: n.speed,
                  kw: n.kw,
                  soc: n.soc,
                  look: look,
                  cells: n.cells,
                  weak: (n.spread ?? 0) >= 8 ? n.low : null),
            ),
            Positioned(left: 18, right: 14, top: top + 12, child: _TopBar(n, look)),
            Positioned(
              left: 20,
              right: 20,
              top: top + 74,
              child: driving ? _DriveFigures(n, look) : _RestFigures(n, look),
            ),
          ]),
        );
      },
    );
  }
}

class _TopBar extends StatelessWidget {
  final CarNow n;
  final SkyLook look;
  const _TopBar(this.n, this.look);

  @override
  Widget build(BuildContext context) {
    final a = AppState.I, b = a.bms, e = a.engine;
    // the BMS is switched on and off with the car: BMS data = car on, no BMS = car off
    final (String txt, Color dot) = switch (b.state) {
      LinkState.demo => ('Demo', C.blue),
      _ when b.streaming => ('Connected', const Color(0xFF7ED321)),
      _ when e.tripActive || e.ignition || e.charging => ('Reconnecting', C.warn),
      LinkState.connected || LinkState.connecting => ('Connecting', C.warn),
      _ when n.fromCloud && n.live => ('Via cloud', C.blue),
      _ when a.cfg.bmsId.isEmpty => ('Not paired', const Color(0xFF8FA5B1)),
      _ => ('Not in the car', const Color(0xFF8FA5B1)),
    };
    final problem = e.phoneIssues.isNotEmpty || e.gpsProblem != null;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const BrandWordmark(size: 24),
          const SizedBox(height: 3),
          Text(a.cfg.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: dSub.copyWith(color: look.inkSoft)),
        ]),
      ),
      Semantics(
        button: true,
        label: 'Status: $txt',
        child: Material(
          color: look.night ? const Color(0x33FFFFFF) : const Color(0x99FFFFFF),
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => go(context, const StatusPage()),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 7, 11, 7),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Dot(dot),
                const SizedBox(width: 7),
                Text(txt, style: TextStyle(fontFamily: kFont, fontSize: 13, fontWeight: FontWeight.w600, color: look.ink)),
                if (problem) ...[const SizedBox(width: 7), Icon(Icons.error_outline, size: 16, color: look.night ? const Color(0xFFFFC357) : const Color(0xFF8F5B00))],
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

TextStyle _cap(SkyLook k) => TextStyle(fontFamily: kFont, fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w500, color: k.inkSoft);

/// "72 %" with a hint when the BMS shows something else.
class _Soc extends StatelessWidget {
  final CarNow n;
  final SkyLook k;
  final double size;
  const _Soc(this.n, this.k, this.size);
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Text(n.soc == null ? '—' : f0(n.soc!), style: dNum(size, color: k.ink, w: FontWeight.w600)),
        const SizedBox(width: 3),
        Text('%', style: dNum(size * 0.36, color: k.inkSoft)),
      ]);
}

class _RestFigures extends StatelessWidget {
  final CarNow n;
  final SkyLook k;
  const _RestFigures(this.n, this.k);

  @override
  Widget build(BuildContext context) {
    final charging = n.state == CarState.charging;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _Soc(n, k, 78))),
        const SizedBox(width: 12),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(charging && n.kw > 0 ? f1(n.kw) : (n.range == null ? '—' : f0(n.range!)), style: dNum(32, color: k.ink)),
              const SizedBox(width: 4),
              Text(charging && n.kw > 0 ? 'kW' : 'km', style: dNum(16, color: k.inkSoft)),
            ]),
            const SizedBox(height: 4),
            Text(charging && n.kw > 0 ? 'going in' : 'range left', style: _cap(k)),
          ]),
        ),
      ]),
      const SizedBox(height: 6),
      Text(n.label, style: TextStyle(fontFamily: kFont, fontSize: 16.5, fontWeight: FontWeight.w600, color: k.ink)),
      const SizedBox(height: 2),
      Text(n.note, maxLines: 2, overflow: TextOverflow.ellipsis, style: _cap(k)),
      if (n.corrected) _Corrected(n, k),
    ]);
  }
}

class _DriveFigures extends StatelessWidget {
  final CarNow n;
  final SkyLook k;
  const _DriveFigures(this.n, this.k);

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(f0(n.speed), style: dNum(78, color: k.ink)),
            const SizedBox(width: 5),
            Text('km/h', style: dNum(17, color: k.inkSoft)),
          ]),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              _Soc(n, k, 32),
              const SizedBox(height: 4),
              Text(n.range == null ? '' : '${f0(n.range!)} km left', style: _cap(k)),
            ]),
          ),
        ]),
        const SizedBox(height: 6),
        Text(n.label, style: TextStyle(fontFamily: kFont, fontSize: 16.5, fontWeight: FontWeight.w600, color: k.ink)),
        const SizedBox(height: 2),
        Text(n.note, maxLines: 1, overflow: TextOverflow.ellipsis, style: _cap(k)),
        if (n.corrected) _Corrected(n, k),
      ]);
}

/// The BMS shows more than the battery holds: say so, and explain it on a tap.
class _Corrected extends StatelessWidget {
  final CarNow n;
  final SkyLook k;
  const _Corrected(this.n, this.k);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 5),
        child: InkWell(
          onTap: () => explainSoc(context, n),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.verified_outlined, size: 15, color: k.ink),
            const SizedBox(width: 5),
            Text('Counted. The BMS shows ${n.shown}%', style: _cap(k).copyWith(color: k.ink, fontWeight: FontWeight.w600)),
            Icon(Icons.chevron_right, size: 16, color: k.inkSoft),
          ]),
        ),
      );
}

void explainSoc(BuildContext context, CarNow n) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: Hue.panel,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 34),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Why ${f0(n.soc!)}% and not ${n.shown}%', style: dTitle.copyWith(fontSize: 19)),
          const SizedBox(height: 10),
          Text(
              'The BMS jumps to 100% as soon as one of the 24 cells reaches its top voltage, even if the other cells still have room. '
              'This app adds up every ampere that really went in and out, and shows that.\n\n'
              'After one complete charge, when all cells are full, both numbers are the same again.',
              style: dBody),
        ]),
      ),
    );

// ---------------------------------------------------------------- live figures

class _Alerts extends StatelessWidget {
  const _Alerts();
  @override
  Widget build(BuildContext context) => LiveBuilder(
      also: AppState.I.engine,
      builder: (_) => Column(children: [for (final al in AppState.I.engine.active) AlertBanner(al.title, al.body, al.level)]));
}

class _Now extends StatelessWidget {
  const _Now();

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return LiveBuilder(
      also: Listenable.merge([a.bms, a.cloud]),
      builder: (context) {
        final e = a.engine, n = CarNow.read();
        String v(double? x, String Function(num) f) => x == null ? '—' : f(x);
        final left = n.fromCloud ? null : e.minutesLeftNow;
        final charging = n.state == CarState.charging;
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (n.live) ...[PowerBar(n.kw), const SizedBox(height: 18)],
            Figs([
              Fig('Energy left', n.fromCloud || n.soc == null ? '—' : f1(e.usableWh / 1000), unit: 'kWh'),
              charging
                  ? Fig('Added', f1(e.chgAh), unit: 'Ah')
                  : (left != null
                      ? Fig('At this power', left >= 90 ? f1(left / 60) : f0(left), unit: left >= 90 ? 'h' : 'min')
                      : Fig('Full range', v(n.fullRange, f0), unit: 'km')),
              Fig('Current', v(n.amps, (x) => f1(x.abs())), unit: 'A'),
              Fig('Voltage', v(n.volts, f1), unit: 'V'),
              Fig('Battery', v(n.temp, f0), unit: '°C', mark: (n.temp ?? 0) >= 45 ? Hue.mRed : null),
              Fig('Cell spread', v(n.spread, f0), unit: 'mV', mark: (n.spread ?? 0) > 50 ? Hue.mAmber : null),
            ]),
          ]),
        );
      },
    );
  }
}

/// Power from the middle: to the right out of the battery, to the left back into it.
class PowerBar extends StatelessWidget {
  final double kw; // + into the battery
  final double out, back;
  const PowerBar(this.kw, {super.key, this.out = 40, this.back = 15});

  @override
  Widget build(BuildContext context) {
    final into = kw > 0.05;
    return Semantics(
      label: '${f1(kw.abs())} kilowatt ${into ? 'into the battery' : 'out of the battery'}',
      child: Column(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('Into the battery', style: dTiny.copyWith(color: into ? C.text : C.muted)),
          Expanded(
            child: Text.rich(
              TextSpan(children: [TextSpan(text: f1(kw.abs()), style: dNum(22)), TextSpan(text: ' kW', style: dTiny.copyWith(fontSize: 13))]),
              textAlign: TextAlign.center,
            ),
          ),
          Text('To the motor', style: dTiny.copyWith(color: !into && kw < -0.05 ? C.text : C.muted)),
        ]),
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(
          tween: Tween(end: kw),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
          builder: (_, v, __) => CustomPaint(size: const Size(double.infinity, 12), painter: _PowerPainter(v, out, back, C.dark)),
        ),
      ]),
    );
  }
}

class _PowerPainter extends CustomPainter {
  final double kw, out, back;
  final bool dark;
  _PowerPainter(this.kw, this.out, this.back, this.dark);
  @override
  void paint(Canvas canvas, Size size) {
    final zero = size.width * back / (back + out);
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = Hue.well);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, r));
    if (kw > 0.05) {
      canvas.drawRect(Rect.fromLTRB(zero - zero * (kw / back).clamp(0.02, 1.0), 0, zero, size.height), Paint()..color = Hue.mGreen);
    } else if (kw < -0.05) {
      canvas.drawRect(Rect.fromLTRB(zero, 0, zero + (size.width - zero) * (-kw / out).clamp(0.01, 1.0), size.height), Paint()..color = Hue.mBlue);
    }
    canvas.restore();
    canvas.drawRect(Rect.fromLTWH(zero - 1, -3, 2, size.height + 6), Paint()..color = C.text);
  }

  @override
  bool shouldRepaint(_PowerPainter o) => o.kw != kw || o.dark != dark;
}

// ---------------------------------------------------------------- ways into the app

class _Doors extends StatelessWidget {
  const _Doors();
  @override
  Widget build(BuildContext context) {
    Widget door(IconData ic, String name, Widget Function() page) => Expanded(
          child: Material(
            color: Hue.panel,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Hue.rim)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => go(context, page()),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 13, 4, 11),
                child: Column(children: [
                  Icon(ic, size: 24, color: Hue.blue),
                  const SizedBox(height: 7),
                  Text(name, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: dTiny.copyWith(fontSize: 12.5, color: C.text, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        door(Icons.speed, 'Drive view', HudPage.new),
        const SizedBox(width: 8),
        door(Icons.near_me_outlined, 'Can I reach', ReachPage.new),
        const SizedBox(width: 8),
        door(Icons.share_location, 'Share', SharePage.new),
        const SizedBox(width: 8),
        door(Icons.auto_awesome_outlined, 'Insights', InsightsPage.new),
      ]),
    );
  }
}

// ---------------------------------------------------------------- trip, today, insights, place

class _Trip extends StatelessWidget {
  final Engine e;
  const _Trip(this.e);

  @override
  Widget build(BuildContext context) {
    if (e.tripActive) {
      final w = e.tripWhKm;
      return Panel(
        title: 'This trip',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (AppState.I.links.ready) ...[Tag('Share', icon: Icons.ios_share, color: Hue.mBlue, onTap: () => go(context, const SharePage())), const SizedBox(width: 8)],
          Tag(dur(e.tripDuration), color: C.blue),
        ]),
        edge: C.blue.withValues(alpha: 0.6),
        onTap: () => go(context, const LiveTripPage()),
        child: Figs([
          Fig('Distance', f1(e.tripKm), unit: 'km'),
          Fig('Used', f2(e.tripNetWh / 1000), unit: 'kWh'),
          Fig('Average', w == null ? '—' : f0(w), unit: 'Wh/km'),
        ]),
      );
    }
    final t = [for (final x in e.trips.take(12)) if (x['ghost'] != 1) x].firstOrNull;
    if (t == null) {
      return const Panel(title: 'Trips', child: Blank(Icons.route_outlined, 'Trips are recorded by themselves when the car moves.'));
    }
    final km = Engine.kmOf(t), wh = ((t['wh'] as num?) ?? 0).toDouble();
    final start = DateTime.fromMillisecondsSinceEpoch(t['start_t'] as int), end = DateTime.fromMillisecondsSinceEpoch(t['end_t'] as int);
    return Panel(
      onTap: () => go(context, TripPage(t)),
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        RouteThumb(t, size: 76),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Last trip', style: dTitle),
            const SizedBox(height: 2),
            Text('${dateTimeLabel(start)}, ${dur(end.difference(start))}', style: dSub),
            const SizedBox(height: 9),
            Wrap(spacing: 16, runSpacing: 2, children: [
              Text('${f1(km)} km', style: dNum(17)),
              Text(km > 0.2 && wh > 0 ? '${f0(wh / km)} Wh/km' : '—', style: dNum(17)),
            ]),
          ]),
        ),
        Icon(Icons.chevron_right, color: C.faint),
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
    final days = e.book.now?.days ?? const <SocDay>[];
    final by = {for (final d in days) d.day: d};
    final now = DateTime.now();
    final last = [for (var i = 6; i >= 0; i--) DateTime(now.year, now.month, now.day - i)];
    final today = by[dayKey(now)];
    return Panel(
      title: 'Today',
      onTap: () => go(context, const EnergyPage()),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 6,
          child: Figs(cols: 2, [
            Fig('Driven', f1(s.km), unit: 'km'),
            Fig('Battery used', '${today?.used ?? 0}', unit: '%'),
            Fig('Electricity', rs(s.cost), size: 18),
            // savings compare per km driven: meaningless before the car has moved
            Fig('Saved', s.km >= 0.5 ? rs(s.saved) : '—', size: 18),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          flex: 5,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Used per day, 7 days', style: dTiny.copyWith(fontSize: 12)),
            const SizedBox(height: 8),
            _WeekBars([for (final d in last) (by[dayKey(d)]?.used ?? 0).toDouble()], [for (final d in last) dowLabel(d).substring(0, 1)]),
          ]),
        ),
      ]),
    );
  }
}

class _WeekBars extends StatelessWidget {
  final List<double> v;
  final List<String> names;
  const _WeekBars(this.v, this.names);
  @override
  Widget build(BuildContext context) {
    final top = v.fold<double>(1, (a, b) => a > b ? a : b);
    return SizedBox(
      height: 54 + MediaQuery.textScalerOf(context).scale(30),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < v.length; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (v[i] > 0) Text(f0(v[i]), softWrap: false, overflow: TextOverflow.visible, style: dTiny.copyWith(fontSize: 10.5, color: i == v.length - 1 ? C.text : C.muted)),
              const SizedBox(height: 2),
              Container(
                height: v[i] <= 0 ? 2 : 4 + 46 * v[i] / top,
                decoration: BoxDecoration(
                    color: v[i] <= 0 ? Hue.rim : (i == v.length - 1 ? Hue.mBlue : Hue.mBlue.withValues(alpha: 0.5)),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3))),
              ),
              const SizedBox(height: 4),
              Text(names[i], style: dTiny.copyWith(fontSize: 10.5)),
            ]),
          ),
        ],
      ]),
    );
  }
}

class _Found extends StatelessWidget {
  final Engine e;
  const _Found(this.e);
  @override
  Widget build(BuildContext context) {
    final all = findInsights(e, AppState.I.cfg);
    if (all.isEmpty) return const SizedBox();
    return Panel(
      title: 'What the app found out',
      onTap: () => go(context, const InsightsPage()),
      trailing: Tag('All ${all.length}', color: C.blue),
      child: Column(children: [
        for (var i = 0; i < all.length && i < 2; i++) ...[
          if (i > 0) Divider(height: 22, color: Hue.rim),
          InsightLine(all[i]),
        ],
      ]),
    );
  }
}

class _Where extends StatelessWidget {
  const _Where();
  @override
  Widget build(BuildContext context) {
    final n = CarNow.read();
    if (n.lat == null || n.lon == null || n.state == CarState.driving && !n.fromCloud) return const SizedBox();
    return Panel(
      title: 'Where the car is',
      sub: n.placeAt == null ? null : (n.fromCloud ? 'Reported ${ago(n.placeAt)}' : 'Last seen by this phone ${ago(n.placeAt)}'),
      trailing: IconButton.filledTonal(
        tooltip: 'Open in Google Maps',
        onPressed: () => launchUrl(Uri.parse('https://maps.google.com/?q=${n.lat},${n.lon}'), mode: LaunchMode.externalApplication),
        icon: const Icon(Icons.directions, size: 20),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 14),
      child: Padding(padding: const EdgeInsets.only(right: 4), child: PlaceMap(n.lat!, n.lon!)),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();
  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    final phone = a.cfg.supportPhone.replaceAll(' ', '');
    return Column(children: [
      ListenableBuilder(
        listenable: a.uploader,
        builder: (context, _) => InkWell(
          onTap: () => unawaited(go(context, const StatusPage())),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(children: [
              Icon(a.cfg.cloudReady ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, size: 17, color: C.muted),
              const SizedBox(width: 7),
              Expanded(child: Text(a.uploader.summary, style: dSub)),
              Icon(Icons.chevron_right, size: 18, color: C.faint),
            ]),
          ),
        ),
      ),
      if (phone.isNotEmpty) ...[
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse('tel:$phone')), icon: const Icon(Icons.call_outlined, size: 18), label: const Text('Call EcoSafar')),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse('https://wa.me/${phone.replaceAll('+', '')}'), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.chat_outlined, size: 18),
                label: const Text('WhatsApp')),
          ),
        ]),
      ],
    ]);
  }
}
