import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../bms/jk_protocol.dart';
import 'db.dart';

/// EcoSafar cloud server, built into the app (from private GitHub secrets).
/// Empty in builds without them: then the link is entered in More › Admin › Cloud upload.
const String kBuiltInCloudUrl = String.fromEnvironment('ECOSAFAR_CLOUD_URL');
const String kBuiltInCloudKey = String.fromEnvironment('ECOSAFAR_CLOUD_KEY');
bool get kHasBuiltInCloud => kBuiltInCloudUrl.isNotEmpty && kBuiltInCloudKey.isNotEmpty;

/// All app settings. Saved as one JSON blob in the kv table.
class AppConfig extends ChangeNotifier {
  final Db db;
  AppConfig(this.db);

  // setup state
  bool setupDone = false;
  bool consent = false;
  int consentAt = 0;
  String deviceId = '';

  // vehicle and customer (entered by EcoSafar during setup)
  String vehicleId = '';
  String vehicleModel = 'Suzuki Mehran EV';
  String customerName = '';
  String customerPhone = '';
  String conversionDate = '';
  double conversionCost = 0;
  int cellsSeries = 24;
  double ratedAh = 305;
  double nominalCellV = 3.2;

  // EcoSafar support
  String supportPhone = '+923477270639';

  // cloud upload (Google Apps Script web app)
  bool cloudEnabled = true;
  String cloudUrl = kBuiltInCloudUrl;
  String cloudKey = kBuiltInCloudKey;

  // registration with EcoSafar: the server only accepts data from registered phones
  String regState = ''; // '' | 'pending' | 'active'
  String regToken = '';
  String regCode = ''; // 4 digits shown while waiting for EcoSafar to activate the phone
  String espMode = 'off'; // the EcoSafar box in the car: 'off' | 'optional' | 'required' (set by EcoSafar)
  String siteUrl = ''; // the EcoSafar website (set by the owner on the server); empty = no links to it
  int serverVersion = 0; // EcoSafar server version (5+: several phones per car, sync, remote commands)

  // phone setup (v2.6)
  bool oemDone = false; // the brand's own background settings (Autostart etc.) confirmed in setup
  String phoneReport = ''; // last phone-health report sent to EcoSafar
  String seenVersion = ''; // the version whose news the customer has seen (NewsCard)
  int themeMode = 0; // look of the app: 0 = like the phone, 1 = light, 2 = dark (not locked)

  // costs
  double kwhPrice = 60;
  double petrolPrice = 305; // Pakistan, 25 December 2026; the owner's price from the server replaces it
  double petrolKmL = 14;
  double chargerEff = 0.92;

  // behaviour thresholds
  double ignitionAmps = 2.0;
  double reservePct = 5;
  double defaultWhKm = 110;
  double ratedCycles = 4500;
  int lowSocAlert = 20;
  double highTempAlert = 50;
  double deltaAlertMv = 60;

  // BMS link
  String bmsId = '';
  String bmsName = '';
  JkLayout layout = JkLayout.auto;

  // admin password (PBKDF2-HMAC-SHA256), set once
  String pwdHash = '';
  String pwdSalt = '';
  int pwdIter = 20000;

  double get nominalPackV => cellsSeries * nominalCellV;
  double get ratedKwh => ratedAh * nominalPackV / 1000;
  bool get hasPassword => pwdHash.isNotEmpty;
  bool get serverSet => cloudUrl.startsWith('http') && cloudKey.isNotEmpty;
  bool get registered => regState == 'active' && regToken.isNotEmpty;
  bool get cloudReady => cloudEnabled && consent && serverSet && registered;
  bool get usingBuiltInCloud => kHasBuiltInCloud && cloudUrl == kBuiltInCloudUrl;
  String get displayName => vehicleId.isEmpty ? 'My EV' : vehicleId;

  Future<void> load() async {
    final s = await db.get('config');
    if (s == null) return;
    final m = jsonDecode(s) as Map<String, dynamic>;
    double d(String k, double v) => (m[k] as num?)?.toDouble() ?? v;
    int i(String k, int v) => (m[k] as num?)?.toInt() ?? v;
    String st(String k, String v) => (m[k] as String?) ?? v;
    bool b(String k, bool v) => (m[k] as bool?) ?? v;
    setupDone = b('setupDone', setupDone);
    consent = b('consent', consent);
    consentAt = i('consentAt', consentAt);
    deviceId = st('deviceId', deviceId);
    vehicleId = st('vehicleId', vehicleId);
    vehicleModel = st('vehicleModel', vehicleModel);
    customerName = st('customerName', customerName);
    customerPhone = st('customerPhone', customerPhone);
    conversionDate = st('conversionDate', conversionDate);
    conversionCost = d('conversionCost', conversionCost);
    cellsSeries = i('cellsSeries', cellsSeries);
    ratedAh = d('ratedAh', ratedAh);
    nominalCellV = d('nominalCellV', nominalCellV);
    supportPhone = st('supportPhone', supportPhone);
    cloudEnabled = b('cloudEnabled', cloudEnabled);
    // a saved empty link means "not set": the built-in server is used
    cloudUrl = st('cloudUrl', '').isEmpty ? kBuiltInCloudUrl : st('cloudUrl', cloudUrl);
    cloudKey = st('cloudKey', '').isEmpty ? kBuiltInCloudKey : st('cloudKey', cloudKey);
    regState = st('regState', regState);
    regToken = st('regToken', regToken);
    regCode = st('regCode', regCode);
    espMode = st('espMode', espMode);
    oemDone = b('oemDone', oemDone);
    themeMode = i('themeMode', themeMode);
    seenVersion = st('seenVersion', seenVersion);
    serverVersion = i('serverVersion', serverVersion);
    siteUrl = st('siteUrl', siteUrl);
    phoneReport = st('phoneReport', phoneReport);
    kwhPrice = d('kwhPrice', kwhPrice);
    petrolPrice = d('petrolPrice', petrolPrice);
    if (petrolPrice == 265) petrolPrice = 305; // this app's own old figure: it made savings look smaller than they are
    petrolKmL = d('petrolKmL', petrolKmL);
    chargerEff = d('chargerEff', chargerEff);
    ignitionAmps = d('ignitionAmps', ignitionAmps);
    reservePct = d('reservePct', reservePct);
    defaultWhKm = d('defaultWhKm', defaultWhKm);
    ratedCycles = d('ratedCycles', ratedCycles);
    lowSocAlert = i('lowSocAlert', lowSocAlert);
    highTempAlert = d('highTempAlert', highTempAlert);
    deltaAlertMv = d('deltaAlertMv', deltaAlertMv);
    bmsId = st('bmsId', bmsId);
    bmsName = st('bmsName', bmsName);
    layout = JkLayout.values[i('layout', 0).clamp(0, JkLayout.values.length - 1)];
    pwdHash = st('pwdHash', pwdHash);
    pwdSalt = st('pwdSalt', pwdSalt);
    pwdIter = i('pwdIter', pwdIter);
  }

  Map<String, Object> toJson() => {
        'setupDone': setupDone,
        'consent': consent,
        'consentAt': consentAt,
        'deviceId': deviceId,
        'vehicleId': vehicleId,
        'vehicleModel': vehicleModel,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'conversionDate': conversionDate,
        'conversionCost': conversionCost,
        'cellsSeries': cellsSeries,
        'ratedAh': ratedAh,
        'nominalCellV': nominalCellV,
        'supportPhone': supportPhone,
        'cloudEnabled': cloudEnabled,
        'cloudUrl': cloudUrl,
        'cloudKey': cloudKey,
        'regState': regState,
        'regToken': regToken,
        'regCode': regCode,
        'espMode': espMode,
        'oemDone': oemDone,
        'themeMode': themeMode,
        'seenVersion': seenVersion,
        'serverVersion': serverVersion,
        'siteUrl': siteUrl,
        'phoneReport': phoneReport,
        'kwhPrice': kwhPrice,
        'petrolPrice': petrolPrice,
        'petrolKmL': petrolKmL,
        'chargerEff': chargerEff,
        'ignitionAmps': ignitionAmps,
        'reservePct': reservePct,
        'defaultWhKm': defaultWhKm,
        'ratedCycles': ratedCycles,
        'lowSocAlert': lowSocAlert,
        'highTempAlert': highTempAlert,
        'deltaAlertMv': deltaAlertMv,
        'bmsId': bmsId,
        'bmsName': bmsName,
        'layout': layout.index,
        'pwdHash': pwdHash,
        'pwdSalt': pwdSalt,
        'pwdIter': pwdIter,
      };

  /// Customer and car details sent by the EcoSafar server after registration.
  void applyProfile(Map p) {
    String t(Object? v) => v == null ? '' : '$v'.trim();
    num? nn(Object? v) => v is num ? v : num.tryParse(t(v));
    if (t(p['vehicle']).isNotEmpty) vehicleId = t(p['vehicle']);
    if (t(p['name']).isNotEmpty) customerName = t(p['name']);
    if (t(p['phone']).isNotEmpty) customerPhone = t(p['phone']);
    if (t(p['model']).isNotEmpty) vehicleModel = t(p['model']);
    if (t(p['date']).isNotEmpty) conversionDate = t(p['date']);
    final c = nn(p['cells']), ah = nn(p['ah']), cost = nn(p['cost']);
    if (c != null && c >= 4 && c <= 32) cellsSeries = c.toInt();
    if (ah != null && ah >= 10) ratedAh = ah.toDouble();
    if (cost != null && cost > 0) conversionCost = cost.toDouble();
  }

  /// Settings EcoSafar sets for every car (from the server). Returns true if something changed.
  bool applySettings(Object? s) {
    if (s is! Map) return false;
    final before = jsonEncode([espMode, petrolPrice, kwhPrice, supportPhone, siteUrl]);
    final esp = '${s['esp'] ?? ''}';
    if (const ['off', 'optional', 'required'].contains(esp)) espMode = esp;
    final p = s['petrol'], k = s['kwh'], sup = '${s['support'] ?? ''}'.trim();
    if (p is num && p > 0) petrolPrice = p.toDouble();
    if (k is num && k > 0) kwhPrice = k.toDouble();
    if (sup.isNotEmpty) supportPhone = sup;
    // server v11+: the website's address, for links to a live trip or a battery passport
    final site = s['site'];
    if (site is String && (site.isEmpty || site.startsWith('https://'))) siteUrl = site;
    return jsonEncode([espMode, petrolPrice, kwhPrice, supportPhone, siteUrl]) != before;
  }

  Future<void> save() async {
    await db.set('config', jsonEncode(toJson()));
    notifyListeners();
  }

  static String newId() {
    final r = math.Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}

/// PBKDF2-HMAC-SHA256 (RFC 8018).
List<int> pbkdf2(List<int> password, List<int> salt, int iterations, int length) {
  final hmac = Hmac(sha256, password);
  final out = <int>[];
  var block = 1;
  while (out.length < length) {
    final first = hmac.convert([...salt, (block >> 24) & 255, (block >> 16) & 255, (block >> 8) & 255, block & 255]).bytes;
    var u = first;
    final t = List<int>.from(first);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    out.addAll(t);
    block++;
  }
  return out.sublist(0, length);
}

String hexOf(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

/// The EcoSafar admin password. It is set once during setup and cannot be
/// changed from the app afterwards. Five wrong tries lock it for 5 minutes.
class AdminGuard extends ChangeNotifier {
  final AppConfig cfg;
  AdminGuard(this.cfg);

  DateTime? _until;
  int _fails = 0;
  DateTime? _lockedUntil;

  bool get unlocked => _until != null && DateTime.now().isBefore(_until!);
  Duration? get lockout {
    final l = _lockedUntil;
    if (l == null || DateTime.now().isAfter(l)) return null;
    return l.difference(DateTime.now());
  }

  Future<void> setPassword(String pwd) async {
    if (cfg.hasPassword) throw StateError('The admin password is already set and cannot be changed.');
    final r = math.Random.secure();
    final salt = List<int>.generate(16, (_) => r.nextInt(256));
    cfg.pwdSalt = hexOf(salt);
    cfg.pwdHash = await _hash(pwd, salt, cfg.pwdIter);
    await cfg.save();
    _until = DateTime.now().add(const Duration(minutes: 30));
    notifyListeners();
  }

  /// 20,000 rounds take a second or more on a slow phone: in the background, so nothing freezes.
  static Future<String> _hash(String pwd, List<int> salt, int rounds) =>
      Isolate.run(() => hexOf(pbkdf2(utf8.encode(pwd), salt, rounds, 32)));

  /// Returns null on success, otherwise a message for the user.
  Future<String?> unlock(String pwd) async {
    final lo = lockout;
    if (lo != null) return 'Too many wrong tries. Wait ${lo.inMinutes + 1} min.';
    if (!cfg.hasPassword) return 'No admin password set';
    final salt = <int>[];
    for (var i = 0; i + 1 < cfg.pwdSalt.length; i += 2) {
      salt.add(int.parse(cfg.pwdSalt.substring(i, i + 2), radix: 16));
    }
    final h = await _hash(pwd, salt, cfg.pwdIter);
    if (h != cfg.pwdHash) {
      _fails++;
      if (_fails >= 5) {
        _fails = 0;
        _lockedUntil = DateTime.now().add(const Duration(minutes: 5));
      }
      notifyListeners();
      return 'Wrong password';
    }
    _fails = 0;
    _until = DateTime.now().add(const Duration(minutes: 15));
    notifyListeners();
    return null;
  }

  void lock() {
    _until = null;
    notifyListeners();
  }

  /// A new phone of the same car takes the car's admin password (sent by the EcoSafar server as
  /// salt + PBKDF2 hash only), so it is not asked to create a different one. Never replaces one.
  Future<bool> adoptShared(Object? a) async {
    if (cfg.hasPassword || a is! Map) return false;
    final s = '${a['s'] ?? ''}', h = '${a['h'] ?? ''}';
    final i = a['i'] is num ? (a['i'] as num).toInt() : 0;
    final hex = RegExp(r'^[0-9a-f]+$');
    if (!hex.hasMatch(s) || s.length < 16 || s.length > 64 || s.length.isOdd) return false;
    if (!hex.hasMatch(h) || h.length != 64 || i < 1000 || i > 1000000) return false;
    cfg
      ..pwdSalt = s
      ..pwdHash = h
      ..pwdIter = i;
    await cfg.save();
    notifyListeners();
    return true;
  }
}
