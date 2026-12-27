// The Admin app against the real server script (tool/ci/gs_fake.js runs cloud/EcoSafarFleet.gs): enquiries
// from the website, the battery passport, the website address, and the phone that cannot be locked out.
// Needs node, as on the build server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ecosafar_admin/api.dart';
import 'package:ecosafar_admin/book.dart';
import 'package:ecosafar_admin/core/theme.dart';
import 'package:ecosafar_admin/fleet.dart';
import 'package:ecosafar_admin/screens/customers.dart';
import 'package:ecosafar_admin/screens/enquiries.dart';
import 'package:ecosafar_admin/screens/passport_panel.dart';
import 'package:ecosafar_admin/screens/settings.dart';
import 'package:ecosafar_admin/stats.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _port = 8799, _url = 'http://127.0.0.1:$_port/exec';

Future<Map<String, dynamic>> _post(Map<String, Object?> body) async {
  final r = await (HttpClient().postUrl(Uri.parse(_url)).then((q) {
    q.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
    q.write(jsonEncode(body));
    return q.close();
  }));
  return jsonDecode(await utf8.decodeStream(r)) as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final node = Process.runSync('which', ['node']).exitCode == 0;
  final skip = node ? null : 'node is not installed';
  Process? server;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    HttpOverrides.global = null;
    if (!node) return;
    server = await Process.start('node', ['../tool/ci/gs_fake.js', 'serve', '$_port', 'test-key-123']);
    final up = Completer<void>();
    server!.stdout.transform(utf8.decoder).listen((l) {
      if (l.contains('server on port') && !up.isCompleted) up.complete();
    });
    await up.future;
    await Api.I.load();
    Api.I.server = _url;
    await Api.I.setup('Owner-Pass-1');
    await Api.I.saveCustomer({'vehicle': 'ES-01', 'name': 'Test', 'phone': '03000000000', 'cells': 24, 'ah': 305});
  });
  tearDownAll(() => server?.kill());

  test('wrong passwords typed by strangers do not lock the owner\'s phone out', () async {
    expect(Api.I.trust, isNotEmpty);
    for (var i = 0; i < 40; i++) {
      await _post({'action': 'login', 'password': 'guess-$i'});
    }
    expect((await _post({'action': 'login', 'password': 'Owner-Pass-1'}))['ok'], isNot(true), reason: 'an unknown phone has to wait');
    expect((await Api.I.fleet()).version, greaterThanOrEqualTo(11));
    final p = await SharedPreferences.getInstance();
    expect(p.getString('trust'), Api.I.trust, reason: 'kept for the next start');
  }, skip: skip);

  test('an enquiry from the website: badge, answer, note, customer, deleted', () async {
    for (final l in [
      {'name': 'Kamran', 'phone': '0300 5550001', 'city': 'Lahore', 'car': 'Mehran 2015', 'km': 2400, 'text': 'How long does it take?', 'lang': 'en'},
      {'name': 'نادیہ', 'phone': '0300 5550002', 'city': 'راولپنڈی', 'car': 'مہران', 'text': 'کیا میرے سولر سے چارج ہو جائے گی؟', 'lang': 'ur'},
    ]) {
      expect((await _post({'web': 'lead', ...l}))['ok'], isTrue);
    }
    await Fleet.I.refresh();
    expect(Fleet.I.leads, 2);
    expect(await Leads.I.refresh(), isNull);
    final kamran = Leads.I.all.firstWhere((x) => x.name == 'Kamran');
    expect((kamran.phone, kamran.km, kamran.status, kamran.open), ('0300 5550001', 2400, 'new', true));
    expect(Leads.I.all.firstWhere((x) => x.urdu).text, contains('سولر'));
    expect(await Leads.I.save(kamran.id, status: 'contacted', note: 'Comes on Sunday'), isNull);
    expect(Fleet.I.leads, 1, reason: 'the badge follows at once');
    expect(Leads.I.all.firstWhere((x) => x.id == kamran.id).note, 'Comes on Sunday');
    expect(await Leads.I.delete(kamran.id), isNull);
    expect(Leads.I.all.length, 1);
  }, skip: skip);

  test('website address and battery passport', () async {
    await Customers.I.refresh();
    expect(await Customers.I.change(() => Api.I.saveSettings({'site': 'https://example.pages.dev'})), isNull);
    expect(Customers.I.settings.site, 'https://example.pages.dev');
    final id = await Api.I.passport('ES-01', true);
    expect(id, matches(RegExp(r'^[0-9a-f]{24}$')));
    expect(await Api.I.passport('ES-01', true), id, reason: 'the printed code stays the same');
    expect(await Api.I.passport('ES-01', false), isEmpty);
  }, skip: skip);

  test('a new enquiry is told once', () {
    final now = DateTime(2026, 12, 27, 12), on = {for (final k in kNoticeKinds) k.$1};
    final was = noticeState([], 0, now, leads: 1);
    expect(notices(was, [], 0, now, on, leads: 1), isEmpty);
    expect(notices(was, [], 0, now, on, leads: 3).single.title, 'New enquiry from the website');
    expect(notices(was, [], 0, now, on, leads: 0), isEmpty, reason: 'answered');
    expect(notices(was, [], 0, now, {'alarm'}, leads: 3), isEmpty);
  });

  for (final (w, text) in [(320.0, 1.3), (400.0, 1.0)]) {
    testWidgets('the new screens fit $w wide, text x$text', (t) async {
      final wrong = <String>[];
      final before = FlutterError.onError;
      FlutterError.onError = (d) => wrong.add('${d.exceptionAsString().split('\n').first} ${RegExp(r'lib/\S+:\d+').firstMatch(d.toString())?[0] ?? ''}');
      ThemeCtl.mode.value = 2;
      ThemeCtl.resolve(Brightness.dark);
      t.view
        ..physicalSize = Size(w, 2200)
        ..devicePixelRatio = 1;
      final lead = Lead({'id': 'x', 'name': 'A customer with quite a long name', 'phone': '0300 5550001', 'city': 'Rawalpindi', 'car': 'Suzuki Mehran VXR 2015', 'km': 2400, 't': 1.79e12, 'status': 'new',
        'text': 'I drive for a ride app and would like to know how long the conversion takes.', 'note': 'Called, comes on Sunday', 'lang': 'en'});
      Fleet.I
        ..version = 11
        ..leads = 1;
      Leads.I
        ..all = [lead, Lead({...lead.m, 'id': 'y', 'status': 'won', 'text': 'کیا میرے سولر سے چارج ہو جائے گی؟', 'lang': 'ur'})]
        ..loaded = true;
      Future<void> show(Widget child) async {
        await t.pumpWidget(MaterialApp(
            theme: buildTheme(),
            home: Builder(builder: (c) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(text)), child: child))));
        await t.pump(const Duration(milliseconds: 300));
      }

      await show(const Scaffold(body: CustomersScreen()));
      expect(find.text('Enquiries from the website'), findsOneWidget);
      await show(const EnquiriesPage());
      expect(find.text('Make customer'), findsOneWidget, reason: 'the one who is a customer is under "Customers"');
      await t.tap(find.text('Note and state'));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Delete enquiry'), findsOneWidget);
      await show(CustomerForm(from: lead));
      expect(find.text('Suzuki Mehran VXR 2015'), findsOneWidget);
      await show(const Scaffold(body: SingleChildScrollView(child: WebsiteBox())));
      for (final id in ['', 'a' * 24]) {
        await show(Scaffold(body: SingleChildScrollView(child: PassportPanel(vehicle: 'ES-01', version: 11, id: id, phone: '0300', onChanged: () async {}))));
      }
      FlutterError.onError = before;
      expect(wrong, isEmpty);
    });
  }
}
