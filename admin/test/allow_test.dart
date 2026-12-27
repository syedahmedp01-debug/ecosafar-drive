// Google's permission for the internet, from the real server script (tool/ci/gs_fake.js runs cloud/EcoSafarFleet.gs):
// the app says what is missing, opens Google's page, and goes on by itself. Needs node, as on the build server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ecosafar_admin/api.dart';
import 'package:ecosafar_admin/core/theme.dart';
import 'package:ecosafar_admin/screens/ask.dart';
import 'package:ecosafar_admin/screens/insights_panel.dart';
import 'package:ecosafar_admin/screens/settings.dart';
import 'package:ecosafar_admin/widgets/allow_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _port = 8798, _site = 'http://127.0.0.1:$_port';

Future<void> _get(String path) async => (await (await HttpClient().getUrl(Uri.parse('$_site$path'))).close()).drain<void>();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final opened = <String>[];
  late Process server;

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), (c) async {
      opened.add('${(c.arguments as Map)['url']}');
      return true;
    });
    server = await Process.start('node', ['../tool/ci/gs_fake.js', 'serve', '$_port', 'test-key-123']);
    final up = Completer<void>();
    server.stdout.transform(utf8.decoder).listen((l) {
      if (l.contains('server on port') && !up.isCompleted) up.complete();
    });
    await up.future;
    Api.I.server = '$_site/exec';
    await Api.I.setup('Owner-Pass-1');
    await Api.I.saveCustomer({'vehicle': 'ES-01', 'name': 'Test', 'phone': '0', 'cells': 24, 'ah': 305});
    // the car must have reported once
    final key = (await Api.I.customers()).customers.first.key;
    final post = await HttpClient().postUrl(Uri.parse('$_site/exec'));
    post.write(jsonEncode({'key': 'test-key-123', 'reg': 'register', 'vehicle': 'ES-01', 'code': key, 'dev': {'id': 'test-phone-12345678', 'app': '3.0.0'}}));
    final token = (jsonDecode(await utf8.decodeStream(await post.close())) as Map)['token'];
    final up1 = await HttpClient().postUrl(Uri.parse('$_site/exec'));
    final data = {'device': {'id': 'test-phone-12345678', 'app': '3.0.0'}, 'status': {'t': DateTime.now().millisecondsSinceEpoch, 'soc': 60, 'bms': 'live'}};
    up1.write(jsonEncode({'key': 'test-key-123', 'dev': 'test-phone-12345678', 'tok': token, 'z': base64Encode(gzip.encode(utf8.encode(jsonEncode(data))))}));
    await (await up1.close()).drain<void>();
    await Api.I.saveAiKey('AQ.Ab8${'x' * 40}');
  });
  tearDownAll(() => server.kill());
  setUp(() async {
    opened.clear();
    await _get('/internet?allowed=0');
  });

  Future<void> show(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.6;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: w));
  }

  /// Lets the requests to the server run until [f] is on screen.
  Future<void> wait(WidgetTester t, Finder f) async {
    for (var i = 0; i < 200 && f.evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(f, findsOneWidget);
  }

  /// Lets idle connections and messages run out: a test must not leave timers behind.
  Future<void> rest(WidgetTester t) => t.pumpAndSettle(const Duration(seconds: 20));

  /// The owner taps the button, does as Google's page says ([allow]), and comes back.
  Future<void> google(WidgetTester t, {required bool allow}) async {
    await t.tap(find.text('Allow on Google'));
    await t.pump();
    expect(opened.removeLast(), '$_site/allow');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    if (allow) await t.runAsync(() => _get('/allow'));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  testWidgets('Ask AI says it before the first question, and answers once Google allows it', (t) async {
    await show(t, const AskPage(vehicle: 'ES-01'));
    await wait(t, find.byType(AllowCard));
    expect(find.textContaining('owner@example.com'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'Is it healthy?');
    await t.pump();
    await t.tap(find.byTooltip('Ask'));
    await t.pump();
    expect(find.byType(AllowCard), findsNothing, reason: 'asking');
    await wait(t, find.byType(AllowCard));
    expect(find.text('Is it healthy?'), findsOneWidget, reason: 'the question is not lost');

    expect(find.text('Open the script'), findsNothing);
    await google(t, allow: false);
    await wait(t, find.textContaining('Still not allowed'));
    await t.tap(find.text('Open the script')); // the second way
    expect(opened.removeLast(), 'https://script.google.com/d/SCRIPT-1/edit');
    await google(t, allow: true);
    await wait(t, find.text('ES-01 is healthy.'));
    expect(find.byType(AllowCard), findsNothing);
    expect(find.text('19 of 20 questions left today'), findsOneWidget, reason: 'refused questions do not count');
    await rest(t);
  });

  testWidgets('the AI view of a car goes on by itself', (t) async {
    await show(t, const Scaffold(body: SingleChildScrollView(child: InsightsPanel(vehicle: 'ES-01', version: 10, findings: []))));
    await t.tap(find.text('Ask AI'));
    await wait(t, find.byType(AllowCard));
    await google(t, allow: true);
    await wait(t, find.text('The battery is healthy.'));
    expect(find.byType(AllowCard), findsNothing);
    await rest(t);
  });

  testWidgets('Settings show it next to the key', (t) async {
    await show(t, const Scaffold(body: SingleChildScrollView(child: AiBox())));
    await wait(t, find.text('Not allowed yet'));
    await google(t, allow: true);
    await wait(t, find.text('On'));
    expect(find.byType(AllowCard), findsNothing);
    // the page stays open behind the others: it follows what they find out
    await t.runAsync(() async {
      await _get('/internet?allowed=0');
      await Api.I.aiStatus();
    });
    await wait(t, find.text('Not allowed yet'));
    await rest(t);
  });

  testWidgets('without a page from Google the button opens the script', (t) async {
    await show(t, Scaffold(body: AllowCard(NetBlock.from({'needAllow': true, 'allowUrl': '', 'account': 'owner@example.com', 'script': 'https://script.google.com/d/S1/edit'}), onAllowed: () {})));
    await t.tap(find.text('Open the script'));
    await t.pump();
    expect(opened, ['https://script.google.com/d/S1/edit']);
    expect(find.textContaining('allowInternet'), findsOneWidget);
  });

  testWidgets('a server before version 10.1 can only be replaced', (t) async {
    final old = NetBlock.of({'ok': false, 'error': 'Google has not allowed the script to use the internet yet. Open the script, deploy it again and tap Allow.'})!;
    expect(old.old, isTrue);
    expect(NetBlock.of({'ok': false, 'error': 'The AI is busy. Try again in a minute.'}), isNull);
    await show(t, Scaffold(body: AllowCard(old, onAllowed: () {})));
    expect(find.textContaining('version 10.1'), findsOneWidget);
    expect(find.text('Allow on Google'), findsNothing);
  });
}
