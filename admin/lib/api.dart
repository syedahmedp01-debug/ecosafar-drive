import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// The EcoSafar Fleet server, built into the app from a private GitHub secret.
const String kBuiltInServer = String.fromEnvironment('ECOSAFAR_CLOUD_URL');

class ApiError implements Exception {
  final String message;
  final bool needSetup, wrongPassword;
  ApiError(this.message, {this.needSetup = false, this.wrongPassword = false});
  @override
  String toString() => message;
}

double? n(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

/// Car numbers as the server compares them: "ES-01" and "es 01" are the same car.
String normVid(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// A live position from the phone that is with a car (server v6, sent only while the owner watches).
class LivePos {
  final String vehicle, mode;
  final double? lat, lon, spd, soc, kw, v, i;
  final double ageS; // seconds old when it was fetched (by the server's clock)
  final DateTime fetched;
  LivePos(this.vehicle, this.mode, this.lat, this.lon, this.spd, this.soc, this.kw, this.v, this.i, this.ageS, this.fetched);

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
      );

  double get age => ageS + DateTime.now().difference(fetched).inMilliseconds / 1000;
  bool get fresh => age < 120;
  bool get hasLocation => lat != null && lon != null && lat != 0;
}

/// One car as last reported by its EcoSafar Drive app.
class Car {
  final String id;
  final Map<String, dynamic> device, status;
  final DateTime? seen;
  Car(this.id, this.device, this.status, this.seen);

  factory Car.from(Map<String, dynamic> m) => Car(
        '${m['vehicle']}',
        (m['device'] as Map?)?.cast<String, dynamic>() ?? {},
        (m['status'] as Map?)?.cast<String, dynamic>() ?? {},
        n(m['seen']) == null || n(m['seen'])! <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(n(m['seen'])!.toInt()),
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

class Api {
  static final Api I = Api._();
  Api._();

  String server = '';
  String password = '';
  String sheetUrl = '', folderUrl = '';

  bool get configured => server.isNotEmpty && password.isNotEmpty;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    server = p.getString('server') ?? kBuiltInServer;
    if (server.isEmpty) server = kBuiltInServer;
    password = p.getString('password') ?? '';
    sheetUrl = p.getString('sheet') ?? '';
    folderUrl = p.getString('folder') ?? '';
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('server', server);
    await p.setString('password', password);
    await p.setString('sheet', sheetUrl);
    await p.setString('folder', folderUrl);
  }

  Future<void> signOut() async {
    password = '';
    await save();
  }

  Future<Map<String, dynamic>> call(String action, [Map<String, Object?> args = const {}, String? pw]) async {
    if (!server.startsWith('http')) throw ApiError('Enter the server link');
    final body = jsonEncode({'action': action, 'password': pw ?? password, ...args});
    final client = http.Client();
    try {
      final req = http.Request('POST', Uri.parse(server))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..body = body;
      var res = await http.Response.fromStream(await client.send(req).timeout(const Duration(seconds: 45)));
      var hops = 0;
      // Google answers a web-app POST with a redirect to the result
      while ({301, 302, 303, 307, 308}.contains(res.statusCode) && hops < 4) {
        final loc = res.headers['location'];
        if (loc == null) break;
        res = await client.get(Uri.parse(loc)).timeout(const Duration(seconds: 45));
        hops++;
      }
      if (res.statusCode != 200) throw ApiError('Server replied HTTP ${res.statusCode}');
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is! Map) throw ApiError('Unexpected reply from the server');
      final m = j.cast<String, dynamic>();
      if (m['ok'] != true) {
        throw ApiError('${m['error'] ?? 'Server error'}',
            needSetup: m['needSetup'] == true, wrongPassword: m['error'] == 'wrong password');
      }
      return m;
    } on FormatException {
      throw ApiError('The reply was not from the EcoSafar server. Check the link (it ends in /exec).');
    } on TimeoutException {
      throw ApiError('No answer from the server. Check the internet connection.');
    } on ApiError {
      rethrow;
    } catch (e) {
      final s = e.toString();
      throw ApiError(s.contains('SocketException') || s.contains('host lookup') ? 'No internet connection' : s);
    }
  }

  Future<bool> hasPassword() async => (await call('hello'))['hasPassword'] == true;

  Future<void> setup(String pw) async {
    await call('setup', const {}, pw);
    password = pw;
    await login(pw);
  }

  Future<void> login(String pw) async {
    final m = await call('login', const {}, pw);
    password = pw;
    sheetUrl = '${m['sheet'] ?? ''}';
    folderUrl = '${m['folder'] ?? ''}';
    await save();
  }

  Future<({List<Car> cars, List<Map<String, dynamic>> alerts})> fleet() async {
    final m = await call('fleet');
    final cars = [for (final v in (m['vehicles'] as List? ?? [])) Car.from((v as Map).cast<String, dynamic>())];
    cars.sort((a, b) => (b.seen ?? DateTime(2000)).compareTo(a.seen ?? DateTime(2000)));
    final alerts = [for (final e in (m['alerts'] as List? ?? [])) (e as Map).cast<String, dynamic>()];
    return (cars: cars, alerts: alerts);
  }

  Future<Map<String, dynamic>> vehicle(String id) => call('vehicle', {'vehicle': id});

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

  /// GPS points [t, lat, lon, km/h] of one trip or one day.
  Future<List<List<double>>> track(String id, {Map<String, dynamic>? trip, String? day}) async {
    final m = await call('track', {
      'vehicle': id,
      if (trip != null) ...{'trip': trip['id'], 'start': trip['start'], 'end': trip['end']},
      if (day != null) 'day': day,
    });
    return [
      for (final p in (m['points'] as List? ?? []))
        [for (final x in (p as List)) n(x) ?? 0]
    ];
  }
}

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
}

/// Owner settings that every customer app follows.
class FleetSettings {
  String esp; // off | optional | required
  double? petrol, kwh;
  String support;
  FleetSettings(this.esp, this.petrol, this.kwh, this.support);
  factory FleetSettings.from(Object? o) {
    final m = (o is Map ? o : const {}).cast<String, dynamic>();
    return FleetSettings('${m['esp'] ?? 'off'}', n(m['petrol']), n(m['kwh']), '${m['support'] ?? ''}');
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

  Future<Book> customers() async => _book(await call('customers'));

  Future<Book> saveCustomer(Map<String, Object?> c, {bool edit = false}) async =>
      _book(await call('saveCustomer', {'customer': c, 'edit': edit}));

  Future<Book> resetKey(String vehicle) async => _book(await call('resetKey', {'vehicle': vehicle}));

  Future<Book> activate(String device, String vehicle) async =>
      _book(await call('activate', {'device': device, 'vehicle': vehicle}));

  Future<Book> block(String device) async => _book(await call('block', {'device': device}));

  Future<Book> saveSettings(Map<String, Object?> s) async => _book(await call('settings', {'settings': s}));
}
