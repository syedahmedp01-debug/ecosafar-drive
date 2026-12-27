import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'analysis.dart';
import 'store.dart';

/// The EcoSafar Fleet server, built into the app from a private GitHub secret.
const String kBuiltInServer = String.fromEnvironment('ECOSAFAR_CLOUD_URL');

/// Google does not let the server's script use the internet, which only the AI needs, and what the owner needs to allow it.
class NetBlock {
  /// Google's own page that asks for the permission. Empty when Google gave none.
  final String url;

  /// The Google account the server works as: the permission counts only when it is given with this one.
  final String account;

  /// The script in Google's editor.
  final String script;

  /// A server before v10.1: it can't give the link.
  final bool old;
  const NetBlock({this.url = '', this.account = '', this.script = '', this.old = false});

  factory NetBlock.from(Map<String, dynamic> m) =>
      NetBlock(url: '${m['allowUrl'] ?? ''}', account: '${m['account'] ?? ''}', script: '${m['script'] ?? ''}');

  /// From a refused request, or null when it was refused for another reason.
  static NetBlock? of(Map<String, dynamic> m) => m['needAllow'] == true
      ? NetBlock.from(m)
      : ('${m['error']}'.startsWith('Google has not allowed the script') ? const NetBlock(old: true) : null);

  /// What the button opens.
  String get page => [url, script, 'https://script.google.com/home'].firstWhere((x) => x.startsWith('http'));
}

class ApiError implements Exception {
  final String message;
  final bool needSetup, wrongPassword, needKey, retry;
  final NetBlock? block;
  ApiError(this.message, {this.needSetup = false, this.wrongPassword = false, this.needKey = false, this.retry = false, this.block});

  /// The script on Google is older than this app.
  bool get oldServer => message == 'unknown action';
  @override
  String toString() => message;
}

double? n(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

/// Car numbers as the server compares them: "ES-01" and "es 01" are the same car.
String normVid(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// A live position from the phone that is with a car (server v6, sent only while the owner watches).
class LivePos {
  final String vehicle, mode;
  final double? t; // when the phone measured it
  final double? lat, lon, spd, soc, kw, v, i;
  final double ageS; // seconds old when it was fetched (by the server's clock)
  final DateTime fetched;
  LivePos(this.vehicle, this.mode, this.lat, this.lon, this.spd, this.soc, this.kw, this.v, this.i, this.ageS, this.fetched, {this.t});

  factory LivePos.from(Map<String, dynamic> m, double serverNow) => LivePos(
        '${m['vehicle'] ?? ''}',
        '${m['mode'] ?? ''}',
        n(m['lat']),
        n(m['lon']),
        n(m['spd']),
        n(m['soc']),
        n(m['kw']),
        n(m['v']),
        n(m['i']),
        ((serverNow - (n(m['at']) ?? serverNow)) / 1000).clamp(0, 1e9).toDouble(),
        DateTime.now(),
        t: n(m['t']),
      );

  /// The same report at another place.
  LivePos at(double? la, double? lo) => LivePos(vehicle, mode, la, lo, spd, soc, kw, v, i, ageS, fetched, t: t);

  double get age => ageS + DateTime.now().difference(fetched).inMilliseconds / 1000;
  bool get fresh => age < 120;
  bool get hasLocation => lat != null && lon != null && lat != 0;
}

/// One car as last reported by its EcoSafar Drive app.
class Car {
  final String id;
  final Map<String, dynamic> device, status;
  final DateTime? seen;

  /// The owner's corrected health values by field; the measured ones stay in [status].
  final Map<String, Correction> cal;

  /// Measured by the server: real_ah, soh, app_wrong, soc_settled (v7).
  final Map<String, dynamic>? summary;
  Car(this.id, this.device, this.status, this.seen, {this.cal = const {}, this.summary});

  factory Car.from(Map<String, dynamic> m) => Car(
        '${m['vehicle']}',
        (m['device'] as Map?)?.cast<String, dynamic>() ?? {},
        (m['status'] as Map?)?.cast<String, dynamic>() ?? {},
        n(m['seen']) == null || n(m['seen'])! <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(n(m['seen'])!.toInt()),
        summary: asMap(m['summary']),
        cal: {
          for (final e in (m['cal'] is Map ? m['cal'] as Map : const {}).entries)
            if (e.value is Map && n((e.value as Map)['value']) != null)
              '${e.key}': Correction.from((e.value as Map).cast<String, dynamic>()),
        },
      );

  String get customer => '${device['customer'] ?? ''}';
  String get phone => '${device['phone'] ?? ''}';
  String get model => '${device['model'] ?? ''}';
  String get battery => '${device['battery'] ?? ''}';
  String get app => '${device['app'] ?? ''}';
  String get phoneModel => '${device['phone_model'] ?? ''}';
  String get mode => '${status['mode'] ?? ''}';

  /// EcoSafar Drive 2.8+: the car's BMS is off = the car is switched off.
  bool get carOff => mode == 'Car off';
  String get bms => '${status['bms'] ?? ''}';
  double? get soc => n(status['soc']);
  /// Battery % from counted charge, when it is clearly not what the BMS shows (a cell spike).
  double? get realSoc {
    final r = n(summary?['soc_settled']);
    return r != null && soc != null && (r - soc!).abs() >= 3 ? r : null;
  }

  double? get rangeKm => n(status['range_km']);
  double? get todayKm => n(status['today_km']);
  double? get odoKm => n(status['odo_km']);
  double? get lat => n(status['lat']);
  double? get lon => n(status['lon']);
  bool get hasLocation => lat != null && lon != null && lat != 0;
  DateTime? get gpsAt =>
      n(status['gps_t']) == null ? null : DateTime.fromMillisecondsSinceEpoch(n(status['gps_t'])!.toInt());
  String get alarms => '${status['alarms'] ?? ''}';

  /// Cells, temperatures, switches, settings and health (EcoSafar Drive 2.7+), or null.
  Map<String, dynamic>? get pack => status['battery'] is Map ? (status['battery'] as Map).cast<String, dynamic>() : null;

  /// What on the customer's phone needs fixing (EcoSafar Drive 2.6+), and a location problem.
  String get phoneIssues => '${status['phone'] ?? ''}';
  String get gpsProblem => '${status['gps_problem'] ?? ''}';

  /// The phone uploads every 3 minutes while the car is used, every 15 minutes when parked.
  bool get online => seen != null && DateTime.now().difference(seen!).inMinutes < 20;
  bool get driving => online && mode == 'Driving';
  bool get charging => online && mode == 'Charging';
  bool get lowBattery => (soc ?? 100) <= 20;
  bool get problem => alarms.isNotEmpty || lowBattery;
}

/// A health value the owner corrected, with what the app had measured and why.
class Correction {
  final double value;
  final double? measured;
  final String reason;
  final DateTime? at;
  Correction(this.value, this.measured, this.reason, this.at);
  factory Correction.from(Map<String, dynamic> m) =>
      Correction(n(m['value'])!, n(m['measured']), '${m['reason'] ?? ''}', asTime(m['t']));
}

Object? _decode(String s) => jsonDecode(s);

class Api {
  static final Api I = Api._();
  Api._();

  String server = '';
  String password = '';
  String sheetUrl = '', folderUrl = '';

  /// This phone's own secret from the server (v11): wrong passwords typed by strangers never lock it out.
  String trust = '';

  bool get configured => server.isNotEmpty && password.isNotEmpty;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    server = p.getString('server') ?? kBuiltInServer;
    if (server.isEmpty) server = kBuiltInServer;
    password = p.getString('password') ?? '';
    sheetUrl = p.getString('sheet') ?? '';
    folderUrl = p.getString('folder') ?? '';
    trust = p.getString('trust') ?? '';
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('server', server);
    await p.setString('password', password);
    await p.setString('sheet', sheetUrl);
    await p.setString('folder', folderUrl);
    await p.setString('trust', trust);
  }

  Future<void> signOut() async {
    password = '';
    trust = '';
    ai.value = null;
    await save();
    await Store.clear();
  }

  // one client for the whole app: connections to the server stay open between requests
  final http.Client _client = http.Client();

  /// Requests that only read can be repeated safely when the connection drops.
  static const _reads = {'hello', 'fleet', 'vehicle', 'customers', 'track', 'chargeCurve', 'socMap', 'commands', 'logs', 'aiStatus', 'leads'};

  Future<Map<String, dynamic>> call(String action, [Map<String, Object?> args = const {}, String? pw]) async =>
      (await _call(action, args, pw)).json;

  /// A read that is also kept on this phone under [cacheKey], for the next time the screen opens.
  Future<Map<String, dynamic>> cached(String cacheKey, String action, [Map<String, Object?> args = const {}]) async {
    final r = await _call(action, args);
    if (configured) unawaited(Store.write(cacheKey, r.body));
    return r.json;
  }

  Future<({Map<String, dynamic> json, String body})> _call(String action, [Map<String, Object?> args = const {}, String? pw]) async {
    if (!server.startsWith('http')) throw ApiError('Enter the server link');
    final body = jsonEncode({'action': action, 'password': pw ?? password, if (trust.isNotEmpty) 'trust': trust, ...args});
    for (var attempt = 0;; attempt++) {
      try {
        return await _send(body, switch (action) { 'insights' || 'ask' => 100, 'copyCar' => 240, _ => 45 });
      } on ApiError catch (e) {
        if (!e.retry || attempt > 0 || !_reads.contains(action)) rethrow;
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  }

  Future<({Map<String, dynamic> json, String body})> _send(String body, int seconds) async {
    try {
      final req = http.Request('POST', Uri.parse(server))
        ..followRedirects = false
        // the web build is only for tests: a plain type keeps the browser from asking first
        ..headers['Content-Type'] = kIsWeb ? 'text/plain' : 'application/json'
        ..body = body;
      var res = await http.Response.fromStream(await _client.send(req)).timeout(Duration(seconds: seconds));
      var hops = 0;
      // Google answers a web-app POST with a redirect to the result
      while ({301, 302, 303, 307, 308}.contains(res.statusCode) && hops < 4) {
        final loc = res.headers['location'];
        if (loc == null) break;
        res = await _client.get(Uri.parse(loc)).timeout(Duration(seconds: seconds));
        hops++;
      }
      if (res.statusCode != 200) throw ApiError('Server replied HTTP ${res.statusCode}', retry: res.statusCode >= 500);
      final text = utf8.decode(res.bodyBytes);
      // big replies are read off the screen's thread, so scrolling does not stop
      final j = text.length > 50000 && !kIsWeb ? await compute(_decode, text) : jsonDecode(text);
      if (j is! Map) throw ApiError('Unexpected reply from the server');
      final m = j.cast<String, dynamic>();
      if (m['ok'] != true) {
        throw ApiError('${m['error'] ?? 'Server error'}',
            needSetup: m['needSetup'] == true, wrongPassword: m['error'] == 'wrong password', needKey: m['needKey'] == true, block: NetBlock.of(m));
      }
      return (json: m, body: text);
    } on FormatException {
      throw ApiError('The reply was not from the EcoSafar server. Check the link (it ends in /exec).');
    } on TimeoutException {
      throw ApiError('No answer from the server. Check the internet connection.');
    } on ApiError {
      rethrow;
    } catch (e) {
      final s = e.toString();
      throw ApiError(s.contains('SocketException') || s.contains('host lookup') ? 'No internet connection' : s, retry: true);
    }
  }

  Future<bool> hasPassword() async => (await call('hello'))['hasPassword'] == true;

  Future<void> setup(String pw) async {
    await call('setup', const {}, pw);
    password = pw;
    await login(pw);
  }

  Future<void> login(String pw) async {
    final m = await call('login', const {'device': 1}, pw);
    password = pw;
    if ('${m['trust'] ?? ''}'.isNotEmpty) trust = '${m['trust']}';
    sheetUrl = '${m['sheet'] ?? ''}';
    folderUrl = '${m['folder'] ?? ''}';
    await save();
  }

  Future<FleetReply> fleet() async => parseFleet(await cached('fleet', 'fleet'));

  static FleetReply parseFleet(Map<String, dynamic> m) {
    final cars = [for (final v in (m['vehicles'] as List? ?? [])) Car.from((v as Map).cast<String, dynamic>())];
    cars.sort((a, b) => (b.seen ?? DateTime(2000)).compareTo(a.seen ?? DateTime(2000)));
    return (cars: cars, alerts: asMaps(m['alerts']), version: n(m['version'])?.toInt() ?? 0, leads: n(m['leads_new'])?.toInt() ?? 0);
  }

  Future<Map<String, dynamic>> vehicle(String id) => cached('car:$id', 'vehicle', {'vehicle': id});

  /// Remote command (server v5+): charge / discharge / balancer on-off, a protection setting;
  /// server v6+: any BMS switch, car shutdown, and refresh / log for one phone ([target]).
  /// Returns the car's command list.
  Future<List<Map<String, dynamic>>> command(String vehicle, String type,
      {required Object value, String? key, String? label, String? target}) async {
    final m = await call('command', {
      'vehicle': vehicle,
      'type': type,
      'value': value,
      if (key != null) 'key': key,
      if (label != null) 'label': label,
      if (target != null) 'target': target,
    });
    return _cmds(m);
  }

  /// Live positions (server v6). Asking keeps live mode on for 2 minutes: the phones that are with
  /// the cars send their position every 10 seconds. [vehicle] = one car, else all.
  Future<List<LivePos>> live({String? vehicle}) async {
    final m = await call('live', {if (vehicle != null) 'vehicle': vehicle});
    final now = n(m['now']) ?? DateTime.now().millisecondsSinceEpoch.toDouble();
    return [for (final p in (m['live'] as List? ?? [])) LivePos.from((p as Map).cast<String, dynamic>(), now)];
  }

  /// A message to one customer's app, or to every customer ([all]). level: info, warn or alarm.
  Future<List<Map<String, dynamic>>> message(String text, {String? vehicle, bool all = false, String level = 'info'}) async {
    final m = await call('message', {'text': text, 'level': level, if (all) 'all': true, if (vehicle != null) 'vehicle': vehicle});
    return [for (final x in (m['messages'] as List? ?? [])) (x as Map).cast<String, dynamic>()];
  }

  /// The app logs this car's phones sent (newest first, with the full text).
  Future<List<Map<String, dynamic>>> logs(String vehicle) async {
    final m = await call('logs', {'vehicle': vehicle});
    return [for (final x in (m['logs'] as List? ?? [])) (x as Map).cast<String, dynamic>()];
  }

  Future<List<Map<String, dynamic>>> cancelCommand(String vehicle, String id) async =>
      _cmds(await call('cancelCommand', {'vehicle': vehicle, 'id': id}));

  Future<List<Map<String, dynamic>>> commands(String vehicle) async => _cmds(await call('commands', {'vehicle': vehicle}));

  static List<Map<String, dynamic>> _cmds(Map<String, dynamic> m) =>
      [for (final c in (m['commands'] as List? ?? [])) (c as Map).cast<String, dynamic>()];

  /// The GPS route of one trip or one day.
  Future<Track> track(String id, {Map<String, dynamic>? trip, String? day}) async => Track.from(await call('track', {
        'vehicle': id,
        if (trip != null) ...{'trip': trip['id'], 'start': trip['start'], 'end': trip['end']},
        if (day != null) 'day': day,
      }));

  // ---- server v7

  Future<ChargeCurve> chargeCurve(String id, num start, num end) async =>
      ChargeCurve.from(await call('chargeCurve', {'vehicle': id, 'start': start, 'end': end}));

  /// Cells at every percent of charge.
  Future<SocMap> socMap(String id) async => SocMap.from(await call('socMap', {'vehicle': id}));

  /// Corrects a health value ([value] null = remove the correction). The server keeps the measured
  /// value and the history, and tells the customer.
  Future<Map<String, dynamic>> calibrate(String id, String field, double? value, String reason) =>
      call('calibrate', {'vehicle': id, 'field': field, 'value': value, 'reason': reason});

  /// The AI's view of a car. [peek] = only what was made before, [fresh] = ask again now.
  Future<Map<String, dynamic>> insights(String id, {bool peek = false, bool fresh = false}) =>
      call('insights', {'vehicle': id, if (peek) 'peek': true, if (fresh) 'fresh': true});

  /// The owner's own question, about one car or (without [vehicle]) all cars. Server v8.
  /// `left`: today's questions that are left, null from a server before v9, which does not count them.
  Future<({String answer, int? left})> ask(String question, {String? vehicle, List<({String q, String a})> history = const []}) async {
    final last = history.length > 4 ? history.sublist(history.length - 4) : history;
    final m = await call('ask', {
      'question': question,
      if (vehicle != null) 'vehicle': vehicle,
      'history': [for (final h in last) {'q': h.q, 'a': h.a}],
    });
    return (answer: '${m['answer'] ?? ''}'.trim(), left: n(m['left'])?.round());
  }

  /// The last [aiStatus]. The Settings page stays open behind the others: it follows what they find out.
  final ai = ValueNotifier<AiStatus?>(null);

  /// Is a key saved, how many of today's questions are left (null before v9), and what stands in the way (v10.1).
  Future<AiStatus> aiStatus() async => _ai(await call('aiStatus'));

  /// Stores the Google AI Studio key on the server (empty = remove). It is not kept on this phone.
  Future<AiStatus> saveAiKey(String key) async => _ai(await call('aiKey', {'key': key}));

  AiStatus _ai(Map<String, dynamic> m) =>
      ai.value = (ready: m['set'] == true, left: n(m['left'])?.round(), block: m['internet'] == false ? NetBlock.from(m) : null);

  // ---- server v11: the website

  LeadBox _leads(Map<String, dynamic> m) => (leads: [for (final x in asMaps(m['leads'])) Lead(x)], fresh: n(m['new'])?.toInt() ?? 0);

  /// Enquiries from the form on the website, the newest first.
  Future<LeadBox> leads() async => _leads(await call('leads'));
  Future<LeadBox> saveLead(String id, {String? status, String? note}) async =>
      _leads(await call('saveLead', {'id': id, if (status != null) 'status': status, if (note != null) 'note': note}));
  Future<LeadBox> deleteLead(String id) async => _leads(await call('deleteLead', {'id': id}));

  /// Switches a car's public battery passport on or off. Returns its id, empty when it is off.
  Future<String> passport(String vehicle, bool on) async => '${(await call('passport', {'vehicle': vehicle, 'on': on}))['passport'] ?? ''}';
}

typedef AiStatus = ({bool ready, int? left, NetBlock? block});

/// [version] of the server (0 = before v11, which does not say it here), [leads]: enquiries nobody has looked at.
typedef FleetReply = ({List<Car> cars, List<Map<String, dynamic>> alerts, int version, int leads});

/// Somebody who asked about a conversion on the website.
class Lead {
  final Map<String, dynamic> m;
  Lead(this.m);
  String get id => '${m['id'] ?? ''}';
  String get name => '${m['name'] ?? ''}';
  String get phone => '${m['phone'] ?? ''}';
  String get city => '${m['city'] ?? ''}';
  String get car => '${m['car'] ?? ''}';
  String get text => '${m['text'] ?? ''}';
  String get note => '${m['note'] ?? ''}';
  String get status => '${m['status'] ?? 'new'}';
  bool get urdu => m['lang'] == 'ur';
  double? get km => n(m['km']);
  DateTime? get at => n(m['t']) == null ? null : DateTime.fromMillisecondsSinceEpoch(n(m['t'])!.toInt());
  bool get open => status == 'new' || status == 'contacted';
}

typedef LeadBox = ({List<Lead> leads, int fresh});

/// A customer the owner added. The key is what the customer types in EcoSafar Drive.
class Customer {
  final Map<String, dynamic> m;
  Customer(this.m);
  String get vehicle => '${m['vehicle'] ?? ''}';
  String get name => '${m['name'] ?? ''}';
  String get phone => '${m['phone'] ?? ''}';
  String get model => '${m['model'] ?? ''}';
  int get cells => n(m['cells'])?.toInt() ?? 24;
  double get ah => n(m['ah']) ?? 305;
  String get date => '${m['date'] ?? ''}';
  double get cost => n(m['cost']) ?? 0;
  String get key => '${m['key'] ?? ''}';
  bool get disabled => m['status'] == 'disabled';
}

/// A customer phone: registered with a key, waiting for the owner, or blocked.
class Phone {
  final Map<String, dynamic> m;
  Phone(this.m);
  String get id => '${m['id'] ?? ''}';
  String get vehicle => '${m['vehicle'] ?? ''}';
  String get asked => '${m['asked'] ?? ''}';
  String get name => '${m['name'] ?? ''}';
  String get phone => '${m['phone'] ?? ''}';
  String get status => '${m['status'] ?? ''}';
  String get code => '${m['code'] ?? ''}';
  String get app => '${m['app'] ?? ''}';
  String get model => '${m['model'] ?? ''}';
  String get via => '${m['via'] ?? ''}';
  DateTime? _t(String k) => n(m[k]) == null ? null : DateTime.fromMillisecondsSinceEpoch(n(m[k])!.toInt());
  DateTime? get requested => _t('requested');
  DateTime? get seen => _t('seen');
  bool get pending => status == 'pending';
  bool get active => status == 'active';
  bool get blocked => status == 'blocked';

  /// Not a phone but a browser: My EcoSafar on the website.
  bool get web => m['kind'] == 'web';
}

/// Owner settings that every customer app follows.
class FleetSettings {
  String esp; // off | optional | required
  double? petrol, kwh;
  String support;

  /// The address of the website, for links to live trips and battery passports (server v11).
  String site;
  FleetSettings(this.esp, this.petrol, this.kwh, this.support, {this.site = ''});
  factory FleetSettings.from(Object? o) {
    final m = (o is Map ? o : const {}).cast<String, dynamic>();
    return FleetSettings('${m['esp'] ?? 'off'}', n(m['petrol']), n(m['kwh']), '${m['support'] ?? ''}', site: '${m['site'] ?? ''}');
  }
}

typedef Book = ({List<Customer> customers, List<Phone> phones, FleetSettings settings});

extension CustomerApi on Api {
  Book _book(Map<String, dynamic> m) {
    final cs = [for (final c in (m['customers'] as List? ?? [])) Customer((c as Map).cast<String, dynamic>())];
    cs.sort((a, b) => a.vehicle.compareTo(b.vehicle));
    final ps = [for (final p in (m['phones'] as List? ?? [])) Phone((p as Map).cast<String, dynamic>())];
    ps.sort((a, b) => (b.requested ?? DateTime(2000)).compareTo(a.requested ?? DateTime(2000)));
    return (customers: cs, phones: ps, settings: FleetSettings.from(m['settings']));
  }

  Future<Book> customers() async => _book(await cached('customers', 'customers'));
  Book parseBook(Map<String, dynamic> m) => _book(m);

  /// Removes a phone's registration (server v7).
  Future<Book> deletePhone(String device) async => _book(await call('deletePhone', {'device': device}));

  /// Removes a car, its customer and phones (server v7). [confirm] is the car number the owner typed.
  /// Copies the history of one entry into another. Without [confirm] it only counts.
  Future<CopyCount> copyCar(String from, String to, {bool confirm = false}) async =>
      CopyCount.from(await call('copyCar', {'from': from, 'to': to, if (confirm) 'confirm': true}));

  Future<Book> deleteCar(String vehicle, String confirm, {required bool data}) async =>
      _book(await call('deleteCar', {'vehicle': vehicle, 'confirm': confirm, 'data': data}));

  Future<Book> saveCustomer(Map<String, Object?> c, {bool edit = false}) async =>
      _book(await call('saveCustomer', {'customer': c, 'edit': edit}));

  Future<Book> resetKey(String vehicle) async => _book(await call('resetKey', {'vehicle': vehicle}));

  Future<Book> activate(String device, String vehicle) async =>
      _book(await call('activate', {'device': device, 'vehicle': vehicle}));

  Future<Book> block(String device) async => _book(await call('block', {'device': device}));

  Future<Book> saveSettings(Map<String, Object?> s) async => _book(await call('settings', {'settings': s}));
}
