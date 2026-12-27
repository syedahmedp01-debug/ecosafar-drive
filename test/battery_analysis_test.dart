import 'dart:convert';
import 'dart:io';

import 'package:ecosafar_drive/logic/battery_analysis.dart';
import 'package:ecosafar_drive/logic/track.dart';
import 'package:flutter_test/flutter_test.dart';

/// The same made-up logs through the phone's analysis and the server's (tool/ci/parity_fixture.js):
/// a customer must see the same capacity, percentages and charging sessions everywhere.
void main() {
  final j = jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map<String, dynamic>;
  final byDay = <String, DayDeriver>{};
  final samples = <Smp>[];
  for (final s in (j['segments'] as List).cast<List>()) {
    final x = [for (final v in s) (v as num).toDouble()];
    final n = x[1] ~/ x[2];
    for (var k = 0; k <= n; k++) {
      final soc = (x[4] + (x[5] - x[4]) * k / n + 0.5).floor();
      samples.add(Smp((x[0] + k * x[2] * 1000).toInt(), double.parse(((x[6] + x[7]) * 12).toStringAsFixed(2)), x[3], soc, x[6], x[7],
          temp: 25, spd: x[8], lat: x[9], lon: x[10]));
    }
  }
  samples.sort((a, b) => a.t.compareTo(b.t));
  for (final s in samples) {
    final day = DateTime.fromMillisecondsSinceEpoch(s.t, isUtc: true).toIso8601String().substring(0, 10);
    (byDay[day] ??= DayDeriver()).add(s);
  }
  final days = {for (final e in byDay.entries) e.key: e.value.snapshot().encode()};
  final a = analyse(AnalysisInput(
      days: days, nominalAh: (j['nominal'] as num).toDouble(), claimedAh: 305, now: samples.last.t, shownSoc: 60));

  test('real capacity: counted from an honest 100% to nearly empty', () {
    expect([a.capacity.realAh, a.capacity.minAh, a.capacity.confidence, a.capacity.tests.length], j['capacity']);
    expect(a.health.measured, (276 / 305 * 100).round());
  });

  test('false 100%: a jump and a slow creep are both found, like on the server', () {
    expect([for (final f in a.soc.falseFull) [f.t, f.shown, f.real]], j['false_full']);
    expect(a.soc.fulls.length, j['fulls']);
    expect(a.soc.off.length, (j['off'] as List).length);
    for (var i = 0; i < a.soc.off.length; i++) {
      expect(a.soc.off[i].$1, j['off'][i][0]);
      expect(a.soc.off[i].$2, closeTo((j['off'][i][1] as num).toDouble(), 0.011));
    }
    // right after the jump the app shows about 79 %, not 100 %
    final f = a.soc.falseFull.first;
    expect(a.soc.real(100, f.t).round(), 79);
  });

  test('charging sessions are joined across gaps and marked full only when really full', () {
    final want = (j['sessions'] as List).cast<List>();
    expect(a.sessions.length, want.length);
    for (var i = 0; i < want.length; i++) {
      final s = a.sessions[i];
      final got = [s.start, s.end, s.socStart, s.socEnd, s.socRealEnd, s.ah, s.wh, s.estAh, s.parts, s.gapMs, s.full, s.falseFull != null];
      for (var k = 0; k < got.length; k++) {
        if (got[k] is num) {
          expect((got[k] as num).toDouble(), closeTo((want[i][k] as num).toDouble(), k < 2 || k == 9 ? 2 : (k == 6 ? 1.01 : 0.011)),
              reason: 'session $i, value $k');
        } else {
          expect(got[k], want[i][k], reason: 'session $i, value $k');
        }
      }
    }
    // the charge no phone saw is there, and says that it is an estimate
    expect(a.sessions.where((s) => s.estimated).length, 1);
  });

  test('daily percentages, places and the next charge', () {
    expect([for (final d in a.days.reversed) [d.day, d.used, d.charged, d.start, d.end, d.min, d.max]], j['daily']);
    expect([for (final p in a.places) [p.n, p.share]], [for (final p in j['places'] as List) [p[0], p[1]]]);
    expect([a.next!.usualSoc, a.next!.socPerDay, a.next!.hours], j['next']);
  });

  test('the live day can be read while it is still being recorded', () {
    final d = DayDeriver();
    for (final s in samples.take(300)) {
      d.add(s);
    }
    final half = d.snapshot();
    for (final s in samples.skip(300).take(300)) {
      d.add(s);
    }
    expect(half.rows.last.t, samples[299].t);
    expect(d.snapshot().rows.length, greaterThan(half.rows.length));
    expect(DayDerived.decode(half.encode())!.rows.length, half.rows.length);
  });

  group('GPS track', () {
    final t = j['track'] as Map<String, dynamic>;
    final pts = [
      for (final p in (t['points'] as List).cast<List>())
        TrackPoint((p[0] as num).toInt(), (p[1] as num).toDouble(), (p[2] as num).toDouble(), (p[3] as num).toDouble(), 5)
    ];

    test('jumps are removed like on the server', () {
      final c = cleanTrack(pts), s = trackStats(c);
      expect(s.km, closeTo((t['km'] as num).toDouble(), 0.02));
      expect(s.brakeWh, closeTo((t['brake_wh'] as num).toDouble(), 1));
      expect(s.maxSpd, t['max_spd']);
      expect(c.dropped, t['dropped']);
      expect(c.breaks.length, t['breaks']);
      expect(s.bands.reduce((a, b) => a + b), closeTo(s.km, 0.001));
    });

    test('live: a jump is held back, adds no distance, and the track goes on', () {
      final f = LiveTrackFilter();
      var shown = 0, away = 0;
      TrackPoint? g;
      var m = 0.0;
      for (final p in pts.take(300)) {
        final v = f.add(p);
        if (v == FixVerdict.good) m += trackMetres(g!, p);
        if (v == FixVerdict.jump) {
          away++;
        } else {
          g = p;
          shown++;
        }
      }
      expect(away, 4); // the first fix waits for a second one, and the three wrong ones
      expect(shown, 296);
      expect(m / 1000, closeTo(10.9, 0.4)); // 300 fixes, 2 s apart, up to 70 km/h: without the 20 km of the jump
    });

    test('live: when the phone settles somewhere else, a new piece starts without distance', () {
      final f = LiveTrackFilter();
      final r = <FixVerdict>[];
      for (var i = 0; i < 40; i++) {
        final far = i >= 20;
        r.add(f.add(TrackPoint(i * 3000, far ? 12 : 10, 20, 0, 5)));
      }
      expect(r.where((v) => v == FixVerdict.restart).length, 2); // the start, and the new place
      expect(r.last, FixVerdict.good);
      expect(r.sublist(20, 26).every((v) => v == FixVerdict.jump), isTrue);
    });
  });
}
