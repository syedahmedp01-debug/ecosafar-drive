// The real uploader against the real server script (tool/ci/gs_fake.js runs cloud/EcoSafarFleet.gs):
// registers, sends nine days, nothing is missing or doubled, and a script pasted with a wrong key line
// does not stop it. Needs node, as on the build server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
}
