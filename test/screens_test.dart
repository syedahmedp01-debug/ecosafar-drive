// Opens every screen of the app with a car that was driven and charged for nine days, on narrow and
// wide phones, with large text, light and dark. Anything that does not fit or throws fails here.
import 'package:ecosafar_drive/app_state.dart';
import 'package:ecosafar_drive/core/clock.dart';
import 'package:ecosafar_drive/core/theme.dart';
import 'package:ecosafar_drive/logic/engine.dart';
import 'package:ecosafar_drive/logic/insights.dart';
import 'package:ecosafar_drive/main.dart';
import 'package:ecosafar_drive/ui/pages/cells_page.dart';
import 'package:ecosafar_drive/ui/pages/energy_page.dart';
import 'package:ecosafar_drive/ui/pages/health_page.dart';
import 'package:ecosafar_drive/ui/pages/hud_page.dart';
import 'package:ecosafar_drive/ui/pages/impact_page.dart';
import 'package:ecosafar_drive/ui/pages/insights_page.dart';
import 'package:ecosafar_drive/ui/pages/reach_page.dart';
import 'package:ecosafar_drive/ui/pages/session_page.dart';
import 'package:ecosafar_drive/ui/pages/status_page.dart';
import 'package:ecosafar_drive/ui/pages/trip_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_rig.dart';
import 'car_sim.dart';

late AppState a;

/// What went wrong while drawing: every error with the line of the app that caused it.
final problems = <String>[];
void noDrawingErrors() {
  final all = problems.toSet().toList();
  problems.clear();
  expect(all, isEmpty, reason: all.join('\n'));
}

/// Lets the database answer and the screen draw.
Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

Widget tab(int i) {
  HomeShell.tab.value = i;
  return const HomeShell();
}

/// Shows [child] on a screen of [w] x [h] and fails on any error or overflow.
Future<void> show(WidgetTester t, String name, Widget Function() child,
    {double w = 390, double h = 3200, double text = 1, bool dark = false, int n = 8}) async {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  C.dark = dark;
  final before = FlutterError.onError;
  FlutterError.onError = (d) => problems.add('$name, $w wide, x$text: ${d.exceptionAsString().split('\n').first} '
      '${RegExp(r'lib/\S+:\d+').firstMatch(d.toString())?[0] ?? d.stack}');
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(),
    home: Builder(
      builder: (c) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(text)),
        child: PageBackground(child: child()),
      ),
    ),
  ));
  await settle(t, n);
  FlutterError.onError = before;
}

Future<void> closeAll(WidgetTester t) async {
  noDrawingErrors();
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(minutes: 2));
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    useTestDb();
    quietNative();
    await loadFonts();
    a = await openApp(Phone.tempPath());
    a.cfg.bmsId = 'C8:47:80:00:00:00';
    await liveWithCar(a);
  });

  final pages = <String, Widget Function()>{
    'home': () => tab(0),
    'battery': () => tab(1),
    'trips': () => tab(2),
    'charging': () => tab(3),
    'more': () => tab(4),
    'trip': () => TripPage(a.engine.trips.first),
    'session': () => SessionPage(a.engine.book.now!.sessions.firstWhere((s) => s.gapMs > 30 * 60000)),
    'cells': () => const CellsPage(),
    'health': () => const HealthPage(),
    'energy': () => const EnergyPage(),
    'impact': () => const ImpactPage(),
    'insights': () => const InsightsPage(),
    'reach': () => const ReachPage(),
    'status': () => const StatusPage(),
  };

  test('nine days with the car are in the books', () {
    final b = a.engine.book.now!;
    expect(a.engine.trips.length, 18);
    expect(b.sessions.length, 9);
    expect(b.sessions.where((s) => s.gapMs > 30 * 60000).length, 1, reason: 'the charge with 40 minutes without data');
    expect(b.places, isNotEmpty);
    for (final trip in a.engine.trips) {
      expect(trip['wh'] as double, greaterThan(500));
    }
  });

  test('insights come with their evidence', () {
    final all = findInsights(a.engine, a.cfg);
    expect(all, isNotEmpty);
    for (final i in all) {
      expect(i.title.trim(), isNotEmpty);
      expect(i.basis.trim(), isNotEmpty, reason: i.id);
      expect('${i.title} ${i.body} ${i.evidence}', isNot(matches(RegExp(r'NaN|Infinity|null'))), reason: i.id);
    }
    expect({for (final i in all) i.id}.length, all.length);
  });

  for (final (w, text, dark) in [(320.0, 1.3, false), (360.0, 1.0, true), (412.0, 1.15, false)]) {
    testWidgets('every screen fits $w wide, text x$text, ${dark ? 'dark' : 'light'}', (t) async {
      for (final p in pages.entries) {
        await show(t, p.key, p.value, w: w, text: text, dark: dark);
      }
      await show(t, 'hud', () => const HudPage(), w: 640, h: w, text: text, dark: dark);
      await closeAll(t);
    });
  }

  testWidgets('a new phone without any data shows every screen', (t) async {
    final full = a;
    await t.runAsync(() async => a = await openApp(Phone.tempPath()));
    for (final p in pages.entries) {
      if (p.key == 'trip' || p.key == 'session') continue;
      await show(t, 'empty ${p.key}', p.value, w: 340);
    }
    await closeAll(t);
    a = full;
    await t.runAsync(() async => a = await openApp(full.db.db.path));
  });

  testWidgets('the tabs and links lead where they say', (t) async {
    await show(t, 'home', () => tab(0), h: 1400);
    Future<void> tap(String text) async {
      await t.tap(find.text(text).hitTestable().last);
      await settle(t);
      expect(t.takeException(), isNull, reason: 'after "$text"');
    }

    await tap('Battery');
    for (final x in ['Every percent', 'Health', 'BMS settings', 'Live']) {
      await tap(x);
    }
    await tap('Trips');
    await tap('7 d');
    await tap('Charging');
    await tap('More');
    await tap('Insights');
    expect(find.byType(InsightsPage), findsOneWidget);
    await t.pageBack();
    await settle(t);
    await tap('Home');
    await tap('Can I reach');
    expect(find.byType(ReachPage), findsOneWidget);
    await t.pageBack();
    await settle(t);
    await closeAll(t);
  });

  testWidgets('driving and charging, live', (t) async {
    final base = DateTime.now(), f0 = t.binding.clock.now();
    clockNow = () => base.add(t.binding.clock.now().difference(f0));
    addTearDown(() => clockNow = DateTime.now);
    await a.startDemo();
    Future<void> until(String what, bool Function() ok) async {
      for (var i = 0; i < 20000 && !ok(); i++) {
        await t.pump(const Duration(milliseconds: 100));
        if (i % 20 == 0) a.engine.tickNow();
      }
      expect(ok(), isTrue, reason: what);
    }

    Future<void> live(String name, Widget Function() child, {double w = 360, double h = 2600}) =>
        show(t, name, child, w: w, h: h, text: 1.15);

    await until('driving', () => a.engine.tripActive && a.engine.tripKm > 2);
    await live('driving: home', () => tab(0));
    await live('driving: hud', () => const HudPage(), w: 700, h: 340);
    await live('driving: trip', () => const LiveTripPage());
    await live('driving: battery', () => tab(1));
    await until('charging', () => a.engine.charging && a.engine.chgAh > 20);
    await live('charging: home', () => tab(0));
    expect(find.textContaining('Full around'), findsOneWidget);
    await live('charging: tab', () => tab(3));
    await live('charging: cells', () => const CellsPage());
    expect((await a.engine.book.cellsByPercent()).length, greaterThan(20), reason: 'all cells are stored at every percent');
    expect(await a.engine.irByPercent(), isNotEmpty, reason: 'the resistance too');
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async {
      await a.stopDemo();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await closeAll(t);
  });
}
