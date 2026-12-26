import 'dart:async';

import 'package:flutter/material.dart';

import '../analysis.dart';
import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../stats.dart';
import '../ui/widgets/kit.dart';
import '../widgets/bits.dart';
import '../widgets/maps.dart';
import '../widgets/sections.dart';
import '../widgets/time_chart.dart';

String mins(Map<String, dynamic> x) {
  final s = asTime(x['start']), e = asTime(x['end']);
  return s == null || e == null ? '—' : dur(e.difference(s));
}

String whKm(Map<String, dynamic> t) {
  final km = n(t['km']) ?? 0, wh = n(t['wh']) ?? 0;
  return km > 0.2 && wh > 0 ? '${f0(wh / km)} Wh/km' : '';
}

/// A trip's route, or everything driven on one day: coloured by speed, with replay.
class RoutePage extends StatefulWidget {
  final String id;
  final Map<String, dynamic>? trip;
  final String? day;
  const RoutePage(this.id, {super.key, this.trip, this.day});
  @override
  State<RoutePage> createState() => _RoutePageState();
}

class _RoutePageState extends State<RoutePage> {
  Track? track;
  String? err;
  late String? day = widget.day;
  final at = ValueNotifier<int?>(null);
  final playing = ValueNotifier<bool>(false);
  Timer? _play;
  List<ChartLine> _speed = const [];
  List<({double from, double to, String why})> _gaps = const [];
  DriveStats? stats;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _play?.cancel();
    at.dispose();
    playing.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _stop();
    at.value = null;
    final mine = ++_asked;
    setState(() {
      track = null;
      err = null;
    });
    try {
      final t = await Api.I.track(widget.id, trip: widget.trip, day: day);
      debugPrint('ADMIN: route ${t.points.length} points');
      if (!mounted || mine != _asked) return;
      final parts = <List<(double, double)>>[];
      final gaps = <({double from, double to, String why})>[];
      for (var i = 0; i < t.points.length; i++) {
        if (i == 0 || t.breaks.contains(i)) {
          parts.add([]);
          if (i > 0) gaps.add((from: t.points[i - 1][0], to: t.points[i][0], why: 'no GPS'));
        }
        parts.last.add((t.points[i][0], t.points[i][3]));
      }
      setState(() {
        track = t;
        stats = DriveStats.of(t);
        _speed = [ChartLine('Speed', C.blue, parts)];
        _gaps = gaps;
      });
    } catch (e) {
      if (mounted && mine == _asked) setState(() => err = '$e');
    }
  }

  void _stop() {
    _play?.cancel();
    _play = null;
    playing.value = false;
  }

  /// The whole route in about 20 seconds.
  void _toggle() {
    if (_play != null) {
      _stop();
      return;
    }
    final len = track!.points.length;
    if ((at.value ?? 0) >= len - 1) at.value = 0;
    var pos = (at.value ?? 0).toDouble();
    playing.value = true;
    _play = Timer.periodic(const Duration(milliseconds: 40), (_) {
      pos += len / 500;
      at.value = pos.floor().clamp(0, len - 1);
      if (pos >= len - 1) _stop();
    });
  }

  void _seek(double? t) {
    if (t == null) return;
    _stop();
    final p = track!.points;
    var a = 0, b = p.length - 1;
    while (a < b) {
      final m = (a + b) ~/ 2;
      p[m][0] < t ? a = m + 1 : b = m;
    }
    at.value = a;
  }

  Future<void> _pick() async {
    final d = await showDatePicker(
        context: context, initialDate: dayFromKey(day!), firstDate: DateTime(2024), lastDate: DateTime.now());
    if (d == null || !mounted) return;
    day = dayKey(d);
    _load();
  }

  void _step(int days) {
    final d = dayFromKey(day!);
    day = dayKey(DateTime(d.year, d.month, d.day + days));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip, t = track;
    final loss = n(t?.raw['brake_loss_wh']) ?? n(trip?['brake_loss_wh']);
    return Scaffold(
      appBar: AppBar(title: Text(trip != null ? 'Trip · ${widget.id}' : 'Route · ${widget.id}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 24), children: [
        if (day != null)
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            IconButton(onPressed: () => _step(-1), icon: const Icon(Icons.chevron_left), tooltip: 'Day before'),
            TextButton.icon(onPressed: _pick, icon: const Icon(Icons.calendar_today, size: 16), label: Text('${dowLabel(dayFromKey(day!))}, ${dayLabel(dayFromKey(day!))}')),
            IconButton(
                onPressed: day == dayKey(DateTime.now()) ? null : () => _step(1), icon: const Icon(Icons.chevron_right), tooltip: 'Day after'),
          ]),
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: SizedBox(
            height: 420,
            child: err != null
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Hint(err!, color: C.warn),
                      TextButton(onPressed: _load, child: const Text('Try again')),
                    ]),
                  )
                : (t == null ? const Center(child: CircularProgressIndicator()) : Stack(children: [
                    RouteMap(t, at: at),
                    if (t.points.length > 1) Positioned(left: 12, top: 12, child: _Speedo(t, at)),
                  ])),
          ),
        ),
        const SizedBox(height: 10),
        const SpeedLegend(braking: true),
        if (t != null && t.points.length > 1) ...[
          const SizedBox(height: 6),
          _replay(t),
          Panel(child: TimeChart(_speed, gaps: _gaps, unit: 'km/h', decimals: 0, minY: 0, height: 150, onTime: _seek)),
        ],
        if (trip != null)
          Panel(
            child: StatGrid([
              Stat('Distance', f1(n(trip['km']) ?? 0), 'km'),
              Stat('Time', mins(trip), '', size: 18),
              Stat('Energy', f2((n(trip['wh']) ?? 0) / 1000), 'kWh'),
              Stat('Average', whKm(trip).isEmpty ? '—' : whKm(trip).replaceAll(' Wh/km', ''), 'Wh/km'),
              Stat('Top speed', f0(n(trip['max_spd']) ?? 0), 'km/h'),
              Stat('Avg speed', f0(n(trip['avg_spd']) ?? 0), 'km/h'),
              Stat('Battery', '${trip['soc_start'] ?? '—'}→${trip['soc_end'] ?? '—'}', '%', size: 18),
              Stat('Peak power', f1(n(trip['max_kw']) ?? 0), 'kW'),
              Stat('Regenerated', f0(n(trip['regen_wh']) ?? 0), 'Wh'),
              if (loss != null) Stat('Lost in brakes', f0(loss), 'Wh'),
              if (t != null) Stat('Hard braking', '${t.hardBraking().length}', 'times'),
              Stat('Hard accel.', f0(n(trip['harsh']) ?? 0), 'times'),
            ]),
          )
        else if (t != null && t.points.isNotEmpty)
          Panel(
            child: StatGrid([
              Stat('GPS distance', f1(t.km), 'km'),
              Stat('Top speed', f0(t.top), 'km/h'),
              Stat('Hard braking', '${t.hardBraking().length}', 'times'),
              if (loss != null) Stat('Lost in brakes', f0(loss), 'Wh'),
            ]),
          ),
        if (stats != null && stats!.moving.inSeconds > 30) _numbers(stats!),
        if (t != null && t.dropped > 0) Hint('${t.dropped} wrong GPS points were left out of this route.'),
      ]),
    );
  }

  Widget _numbers(DriveStats s) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Time at each speed', style: tTitle.copyWith(fontSize: 18)),
          const SizedBox(height: 14),
          SplitBar([
            for (final (i, b) in kSpeedBands.indexed)
              (label: '${b.$3} km/h', value: s.bands[i], color: b.$2, text: dur(Duration(seconds: s.bands[i].round()))),
          ]),
          const SizedBox(height: 16),
          StatGrid([
            Stat('Moving', dur(s.moving), '', size: 18),
            Stat('Standing', dur(s.standing), '', size: 18),
            Stat('Stops', '${s.stops}', '', size: 18),
            Stat('While moving', f0(s.avgMoving), 'km/h', size: 18),
            Stat('Hardest braking', f1(s.brake), 'm/s²', size: 18),
            Stat('Hardest accel.', f1(s.accel), 'm/s²', size: 18),
          ]),
        ]),
      );

  Widget _replay(Track t) => ListenableBuilder(
        listenable: Listenable.merge([at, playing]),
        builder: (context, _) {
          final i = (at.value ?? 0).clamp(0, t.points.length - 1);
          final p = t.points[i];
          return Row(children: [
            IconButton(
              onPressed: _toggle,
              icon: Icon(playing.value ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 34, color: C.blue),
              tooltip: playing.value ? 'Pause' : 'Replay the route',
            ),
            Expanded(
              child: Slider(
                value: i.toDouble(),
                max: (t.points.length - 1).toDouble(),
                onChanged: (v) {
                  _stop();
                  at.value = v.round();
                },
              ),
            ),
            SizedBox(
              width: 48,
              child: Text(hm(DateTime.fromMillisecondsSinceEpoch(p[0].toInt())),
                  textAlign: TextAlign.right, style: tSmall.copyWith(color: C.text)),
            ),
          ]);
        },
      );
}

/// Speed and time at the point the replay is at.
class _Speedo extends StatelessWidget {
  final Track t;
  final ValueNotifier<int?> at;
  const _Speedo(this.t, this.at);
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: at,
        builder: (context, i, _) {
          if (i == null) return const SizedBox();
          final p = t.points[i.clamp(0, t.points.length - 1)];
          return Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: BoxDecoration(color: const Color(0xE605080B), borderRadius: BorderRadius.circular(18)),
            child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              SizedBox(width: 46, child: Text(f0(p[3]), textAlign: TextAlign.right, style: numStyle(34, weight: FontWeight.w700, color: Color.lerp(kSpeedBands[speedBand(p[3])].$2, Colors.white, 0.35)))),
              const SizedBox(width: 4),
              Text('km/h', style: tSmall),
            ]),
          );
        },
      );
}
