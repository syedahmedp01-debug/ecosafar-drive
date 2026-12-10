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
