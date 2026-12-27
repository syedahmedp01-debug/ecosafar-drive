// Opens every screen of the app with a car that was driven and charged for nine days, on narrow and
// wide phones, with large text, light and dark. Anything that does not fit or throws fails here.
import 'dart:convert';

import 'package:ecosafar_drive/app_state.dart';
import 'package:ecosafar_drive/cloud/uploader.dart' show kAppVersion;
import 'package:ecosafar_drive/core/clock.dart';
import 'package:ecosafar_drive/core/theme.dart';
import 'package:ecosafar_drive/data/config.dart';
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
import 'package:ecosafar_drive/ui/pages/share_page.dart';
import 'package:ecosafar_drive/ui/pages/status_page.dart';
import 'package:ecosafar_drive/ui/pages/trip_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    'share': () => const SharePage(),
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

  testWidgets('the widget on the home screen gets the figures of the Home tab, and only when they change', (t) async {
    final sent = <Map<Object?, Object?>>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('ecosafar/native'), (c) async {
      if (c.method != 'widget') return null;
      sent.add(c.arguments as Map);
      return 1;
    });
    addTearDown(quietNative);
    await t.runAsync(() async {
      await a.widget.send();
      await a.widget.send();
    });
    expect(sent.length, 1, reason: 'nothing changed');
    expect(a.widget.placed, 1);
    expect(sent.first['soc'], a.engine.soc!.round());
    expect(sent.first['km'], a.engine.rangeKm.round());
    expect(sent.first['at'], isA<int>());
    expect('${sent.first}', isNot(matches(RegExp(r'NaN|Infinity|null'))));
    await t.runAsync(a.startDemo);
    expect(a.widget.values(), isNull, reason: 'a demo is not the real car');
    await t.runAsync(a.stopDemo);
  });

  testWidgets('a new phone without any data shows every screen', (t) async {
    final full = a;
    await t.runAsync(() async => a = await openApp(Phone.tempPath()));
    for (final p in pages.entries) {
      if (p.key == 'trip' || p.key == 'session') continue;
      await show(t, 'empty ${p.key}', p.value, w: 340);
    }
    expect(a.widget.values(), isNull, reason: 'the widget keeps its last figures until something is read');
    await closeAll(t);
    a = full;
    await t.runAsync(() async => a = await openApp(full.db.db.path));
  });

  /// The phone as it is once the owner has connected the website.
  Future<void> website(bool on) async {
    a.cfg
      ..regState = on ? 'active' : ''
      ..regToken = on ? 'token' : ''
      ..vehicleId = on ? 'ES-01' : ''
      ..cloudUrl = on ? 'http://127.0.0.1:9/exec' : ''
      ..cloudKey = on ? 'test-key-123' : ''
      ..serverVersion = on ? 11 : 0
      ..consent = on
      ..cloudEnabled = on
      ..siteUrl = on ? 'https://ecosafar.pages.dev' : '';
    final now = DateTime.now().millisecondsSinceEpoch;
    await a.db.set('links', on
        ? jsonEncode({
            'shares': [
              {'id': 'a' * 24, 'name': 'On the way home to Rawalpindi', 'made': now - 60000, 'until': now + 7200000},
              {'id': 'b' * 24, 'name': '', 'made': now - 3600000, 'until': now + 86400000},
              {'id': 'c' * 24, 'name': 'over', 'made': now - 7200000, 'until': now - 1000},
            ],
            'passport': 'd' * 24
          })
        : '{"shares":[],"passport":""}');
    await a.links.load();
  }

  testWidgets('sharing: two links that work, the one that ended is gone, and the sheet to send one', (t) async {
    await t.runAsync(() => website(true));
    addTearDown(() => website(false));
    expect(a.links.ready, isTrue);
    for (final (w, text, dark) in [(320.0, 1.3, false), (390.0, 1.0, true)]) {
      await show(t, 'share', () => const SharePage(), w: w, text: text, dark: dark);
      expect(find.textContaining('Until '), findsNWidgets(2));
      expect(find.text('over'), findsNothing);
      expect(find.byType(QrView), findsNWidgets(2));
    }
    await show(t, 'share sheet', () => const SharePage(), h: 2400);
    await t.tap(find.byTooltip('Send again').first);
    await settle(t);
    expect(find.text('Send with WhatsApp'), findsOneWidget);
    await t.tap(find.text('Copy link'));
    await settle(t);
    expect(find.text('Copied'), findsOneWidget);
    await closeAll(t);
  });

  testWidgets('news after an update are shown once', (t) async {
    a.cfg.seenVersion = '';
    await show(t, 'news', () => tab(0), h: 1400);
    expect(find.text('New in this version'), findsOneWidget);
    await t.tap(find.text('Got it'));
    await settle(t);
    expect(find.text('New in this version'), findsNothing);
    final again = AppConfig(a.db);
    await t.runAsync(again.load);
    expect(again.seenVersion, kAppVersion, reason: 'not again after the next start');
    await closeAll(t);
  });

  testWidgets('a shortcut or the notification opens its page', (t) async {
    var page = 'share';
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('ecosafar/native'), (c) async {
      if (c.method != 'takePage') return null;
      final p = page;
      page = '';
      return p;
    });
    addTearDown(quietNative);
    await show(t, 'shortcut', () => tab(0));
    expect(find.byType(SharePage), findsOneWidget);
    page = 'charging';
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(t);
    expect(find.byType(SharePage), findsNothing);
    expect(HomeShell.tab.value, 3);
    HomeShell.tab.value = 0;
    await closeAll(t);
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
