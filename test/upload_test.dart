// The real uploader against the real server script (tool/ci/gs_fake.js runs cloud/EcoSafarFleet.gs):
// registers, sends nine days, nothing is missing or doubled, and a script pasted with a wrong key line
// does not stop it. Needs node, as on the build server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ecosafar_drive/cloud/links.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_rig.dart';
import 'car_sim.dart';

const _port = 8797, _url = 'http://127.0.0.1:$_port/exec';

Future<Map<String, dynamic>> _post(Map<String, Object?> body) async {
  final r = await (HttpClient().postUrl(Uri.parse(_url)).then((q) {
    q.write(jsonEncode(body));
    return q.close();
  }));
  return jsonDecode(await utf8.decodeStream(r)) as Map<String, dynamic>;
}

Future<Map<String, dynamic>> _get(String path) async {
  final r = await (await HttpClient().getUrl(Uri.parse('http://127.0.0.1:$_port$path'))).close();
  return jsonDecode(await utf8.decodeStream(r)) as Map<String, dynamic>;
}

Future<Map<String, dynamic>> _owner(String action, [Map<String, Object?> args = const {}]) =>
    _post({'action': action, 'password': 'Owner-Pass-1', ...args});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final node = Process.runSync('which', ['node']).exitCode == 0;
  Process? server;

  setUpAll(() async {
    useTestDb();
    quietNative();
    HttpOverrides.global = null;
    if (!node) return;
    server = await Process.start('node', ['tool/ci/gs_fake.js', 'serve', '$_port', 'test-key-123']);
    final up = Completer<void>();
    server!.stdout.transform(utf8.decoder).listen((l) {
      if (l.contains('server on port') && !up.isCompleted) up.complete();
    });
    await up.future;
  });
  tearDownAll(() => server?.kill());

  test('nine days reach the server once, with every cell at every percent', () async {
    final a = await openApp(Phone.tempPath());
    await liveWithCar(a);
    await _post({'action': 'setup', 'password': 'Owner-Pass-1'});
    final car = (await _owner('saveCustomer', {'customer': {'vehicle': 'ES-01', 'name': 'Test', 'phone': '0', 'cells': 24, 'ah': 305}}))['customers'][0] as Map;
    a.cfg
      ..deviceId = 'test-phone-12345678'
      ..cloudUrl = _url
      ..cloudKey = 'test-key-123'
      ..cloudEnabled = true
      ..consent = true;
    expect(await a.uploader.register('ES-01', '${car['key']}'), isNull);
    expect(await a.uploader.run(force: true), isNull);
    expect(a.uploader.lastOk, isNotNull, reason: a.uploader.status);
    expect(await a.uploader.run(force: true), isNull);
    expect(await a.db.count('samples'), 0, reason: 'all sent');
    expect(a.cfg.serverVersion, greaterThanOrEqualTo(10));

    final v = await _owner('vehicle', {'vehicle': 'ES-01'});
    expect((v['trips'] as List).length, a.engine.trips.length);
    expect((v['charges'] as List).length, a.engine.charges.length);
    final an = v['analysis'] as Map;
    expect((an['sessions'] as List).length, a.engine.book.now!.sessions.length, reason: 'phone and server count the same sessions');
    final m = await _owner('socMap', {'vehicle': 'ES-01'});
    final withCells = (m['rows'] as List).where((r) => (r as Map)['cells'] != null).length;
    expect(withCells, (await a.engine.book.cellsByPercent()).length, reason: 'percents with all cells');

    // the reply got lost: the same things again change nothing
    await a.db.set('cells_up', '0');
    await a.db.db.rawUpdate('UPDATE samples SET up = 0');
    await a.db.db.rawUpdate('UPDATE trips SET up = 0');
    expect(await a.uploader.run(force: true), isNull);
    final again = await _owner('vehicle', {'vehicle': 'ES-01'});
    expect((again['trips'] as List).length, a.engine.trips.length);
    expect(((again['analysis'] as Map)['sessions'] as List).length, (an['sessions'] as List).length);

    // a newer script is pasted and its key line is wrong, or still the placeholder: this phone goes on sending
    for (final key in ['Another-Key-1234567890', 'CHANGE-ME-to-a-long-secret&forget=1']) {
      await _get('/paste?key=$key');
      await a.db.insert('events', {'t': DateTime.now().millisecondsSinceEpoch, 'type': 'test', 'detail': key, 'up': 0});
      expect(await a.uploader.run(force: true), isNull, reason: key);
      expect(await a.db.count('events'), 0, reason: 'sent with $key');
    }
    expect((await _get('/exec?json=1'))['uploadKey'], 'set', reason: 'the phone brought the key back');
  }, skip: node ? false : 'node is not installed', timeout: const Timeout(Duration(minutes: 2)));

  test('links to the live trip and the battery passport, as strangers and the owner see them', () async {
    final a = await openApp(Phone.tempPath()), l = a.links;
    await _post({'action': 'setup', 'password': 'Owner-Pass-1'}); // refused when the test above has set it: fine
    final list = (await _owner('saveCustomer', {'customer': {'vehicle': 'ES-07', 'name': 'Secret Name', 'phone': '0', 'cells': 24, 'ah': 305}}))['customers'] as List;
    final key = list.firstWhere((c) => (c as Map)['vehicle'] == 'ES-07')['key'];
    a.cfg
      ..deviceId = 'test-phone-87654321'
      ..cloudUrl = _url
      ..cloudKey = 'test-key-123'
      ..cloudEnabled = true
      ..consent = true;
    expect(l.missing, contains('registered'));
    a.cfg.consent = false;
    expect(l.missing, contains('switched off'), reason: 'the customer did not agree to share: no links either');
    a.cfg.consent = true;
    expect(await a.uploader.register('ES-07', '$key'), isNull);
    expect(l.missing, contains('setting this up'), reason: 'the owner has not entered the address of the website');
    expect(await l.share(3, 'x'), isNotNull);

    await _owner('settings', {'settings': {'site': 'https://example.pages.dev'}});
    expect(await a.uploader.run(force: true), isNull);
    expect(a.cfg.siteUrl, 'https://example.pages.dev', reason: 'the address comes with the next upload');
    expect(l.ready, isTrue);

    expect(await l.share(3, ' On the way home '), isNull);
    final x = l.live.single;
    expect(x.name, 'On the way home');
    expect(x.until.difference(DateTime.now()).inMinutes, inInclusiveRange(178, 180));
    expect(l.liveUrl(x), 'https://example.pages.dev/live/#${x.id}');
    final seen = await _post({'web': 'view', 'id': x.id});
    expect(seen['ok'], isTrue);
    expect(jsonEncode(seen), isNot(anyOf(contains('Secret'), contains('ES-07'), contains('ES07'))));
    expect(await l.share(1, ''), isNull);
    expect(l.live.length, 2);
    expect(l.live.first.name, isEmpty, reason: 'the newest first');

    expect(await l.stop(x), isNull);
    expect([for (final y in l.live) y.id], isNot(contains(x.id)));
    expect((await _post({'web': 'view', 'id': x.id}))['ended'], isTrue);

    expect(await l.setPassport(true), isNull);
    expect(l.passUrl, matches(RegExp(r'^https://example\.pages\.dev/passport/#[0-9a-f]{24}$')));
    final id = l.passport;
    expect(jsonEncode(await _post({'web': 'pass', 'id': id})), isNot(anyOf(contains('Secret'), contains('ES-07'), contains('ES07'))));

    // without internet the page still shows what the server said last
    final later = Links(a.db, a.cfg, a.uploader);
    await later.load();
    expect((later.live.length, later.passport), (1, id));
    expect(await later.refresh(), isNull);
    expect((later.live.length, later.passport), (1, id));

    expect(await l.setPassport(false), isNull);
    expect(l.passUrl, isEmpty);
    expect((await _post({'web': 'pass', 'id': id}))['ended'], isTrue);
    expect(l.myUrl, 'https://example.pages.dev/my/#car=ES-07');
  }, skip: node ? false : 'node is not installed');
}
