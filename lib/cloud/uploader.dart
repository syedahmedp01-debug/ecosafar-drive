import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../app_state.dart';
import '../data/config.dart';
import '../data/db.dart';
import '../logic/engine.dart';

const kAppVersion = '2.2.0';

class _Batch {
  final Map<String, Object?> payload;
  final int gpsMax, samplesMax, eventsMax;
  final List<int> trips, charges;
  final List<String> days;
  final bool more;
  _Batch(this.payload, this.gpsMax, this.samplesMax, this.eventsMax, this.trips, this.charges, this.days, this.more);
}

/// Sends everything recorded offline to the EcoSafar Google Drive (through a
/// Google Apps Script web app) whenever the phone has internet. Rows are only
/// marked as sent after the server confirms them, so nothing is lost offline.
class Uploader extends ChangeNotifier {
  final Db db;
  final AppConfig cfg;
  final Engine engine;
  Uploader(this.db, this.cfg, this.engine);

  DateTime? lastOk, lastTry;
  String status = 'Not synced yet';
  bool busy = false;
  int pending = 0;
  int _fails = 0;
  DateTime? _nextAllowed;
  Timer? _timer;

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 3), (_) => run());
    Future.delayed(const Duration(seconds: 25), run);
    _loadLast();
  }

  Future<void> _loadLast() async {
    final s = await db.get('lastSync');
    if (s != null) lastOk = DateTime.fromMillisecondsSinceEpoch(int.tryParse(s) ?? 0);
    await countPending();
  }

  Future<void> countPending() async {
    pending = await db.count('gps') +
        await db.count('samples') +
        await db.count('trips', 'up = 0 AND end_t IS NOT NULL') +
        await db.count('charges') +
        await db.count('events');
    notifyListeners();
  }

  String get summary {
    if (!cfg.consent) return 'Data sharing is off (customer did not agree)';
    if (!cfg.cloudEnabled) return 'Data sharing is turned off';
    if (cfg.cloudUrl.isEmpty) return 'Cloud upload not set up';
    if (busy) return 'Syncing…';
    return lastOk == null ? status : 'Synced ${_ago(lastOk!)} · $pending waiting';
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }

  Map<String, Object?> _device() => {
        'id': cfg.deviceId,
        'vehicle': cfg.vehicleId,
        'model': cfg.vehicleModel,
        'customer': cfg.customerName,
        'phone': cfg.customerPhone,
        'battery': '${cfg.cellsSeries}S ${cfg.ratedAh.toStringAsFixed(0)}Ah',
        'bms': cfg.bmsName,
        'app': kAppVersion,
        'phone_model': AppState.I.phoneModel,
      };

  Future<String?> run({bool force = false}) async {
    if (busy) return 'Already syncing';
    if (!cfg.cloudReady) {
      status = summary;
      notifyListeners();
      return status;
    }
    if (!force && _nextAllowed != null && DateTime.now().isBefore(_nextAllowed!)) return null;
    // Parked with nothing new: a status update every 15 minutes is enough (saves the
    // customer's mobile data and the server). Driving or charging: every run (3 min).
    final active = engine.tripActive || engine.charging || engine.ignition;
    if (!force && !active) await countPending();
    if (!force && !active && pending == 0 && lastOk != null &&
        DateTime.now().difference(lastOk!).inMinutes < 15) {
      return null;
    }
    busy = true;
    lastTry = DateTime.now();
    status = 'Syncing…';
    notifyListeners();
    try {
      for (var round = 0; round < 15; round++) {
        final b = await _batch();
        final err = await _post(b.payload);
        if (err != null) throw Exception(err);
        await _mark(b);
        if (!b.more) break;
      }
      lastOk = DateTime.now();
      await db.set('lastSync', '${lastOk!.millisecondsSinceEpoch}');
      _fails = 0;
      _nextAllowed = null;
      status = 'Synced';
      return null;
    } catch (e) {
      _fails++;
      _nextAllowed = DateTime.now().add(Duration(minutes: math.min(30, 1 << math.min(_fails, 5))));
      final msg = e.toString().replaceFirst('Exception: ', '');
      status = msg.contains('SocketException') || msg.contains('Failed host lookup')
          ? 'Offline. Will send when internet is back.'
          : 'Will retry: ${msg.length > 80 ? msg.substring(0, 80) : msg}';
      return status;
    } finally {
      busy = false;
      await countPending();
    }
  }

  static num? _n(Object? v, [int dp = 2]) {
    if (v is! num || !v.isFinite) return null;
    return double.parse(v.toStringAsFixed(dp));
  }

  Future<_Batch> _batch() async {
    final g = await db.query('gps', where: 'up = 0', orderBy: 'id', limit: 1500);
    final s = await db.query('samples', where: 'up = 0', orderBy: 'id', limit: 1500);
    final tr = await db.query('trips', where: 'up = 0 AND end_t IS NOT NULL', orderBy: 'id', limit: 100);
    final ch = await db.query('charges', where: 'up = 0', orderBy: 'id', limit: 100);
    final ev = await db.query('events', where: 'up = 0', orderBy: 'id', limit: 300);
    final dy = await db.query('daily', where: 'dirty = 1', orderBy: 'day', limit: 60);
    int maxId(List<Map<String, Object?>> rows) => rows.isEmpty ? 0 : rows.last['id'] as int;
    final payload = <String, Object?>{
      'key': cfg.cloudKey,
      'v': 1,
      'device': _device(),
      'status': engine.statusJson(),
      'gps': [
        for (final r in g)
          [r['t'], _n(r['lat'], 6), _n(r['lon'], 6), _n(r['spd'], 1), _n(r['acc'], 0), r['trip']]
      ],
      'samples': [
        for (final r in s)
          [
            r['t'],
            _n(r['v'], 2),
            _n(r['i'], 1),
            r['soc'],
            _n(r['cmin'], 3),
            _n(r['cmax'], 3),
            _n(r['temp'], 1),
            _n(r['mos'], 1),
            _n(r['spd'], 1),
            _n(r['lat'], 6),
            _n(r['lon'], 6),
          ]
      ],
      'trips': [
        for (final r in tr)
          {
            'id': r['id'],
            'start': r['start_t'],
            'end': r['end_t'],
            'km': _n(r['km'], 2),
            'wh': _n(r['wh'], 0),
            'ah': _n(r['ah'], 2),
            'regen_wh': _n(r['regen_wh'], 0),
            'soc_start': r['soc_start'],
            'soc_end': r['soc_end'],
            'max_a': _n(r['max_a'], 0),
            'max_kw': _n(r['max_kw'], 1),
            'max_spd': _n(r['max_spd'], 0),
            'avg_spd': _n(r['avg_spd'], 0),
            'max_temp': _n(r['max_temp'], 1),
            'harsh': r['harsh'],
            'score': r['score'],
            'start_lat': _n(r['start_lat'], 6),
            'start_lon': _n(r['start_lon'], 6),
            'end_lat': _n(r['end_lat'], 6),
            'end_lon': _n(r['end_lon'], 6),
          }
      ],
      'charges': [
        for (final r in ch)
          {
            'id': r['id'],
            'start': r['start_t'],
            'end': r['end_t'],
            'ah': _n(r['ah'], 1),
            'wh': _n(r['wh'], 0),
            'soc_start': r['soc_start'],
            'soc_end': r['soc_end'],
            'max_a': _n(r['max_a'], 0),
            'max_temp': _n(r['max_temp'], 1),
            'full': r['full'],
            'grid_wh': _n(r['grid_wh'], 0),
            'cost': _n(r['cost'], 0),
          }
      ],
      'events': [
        for (final r in ev)
          {'id': r['id'], 't': r['t'], 'type': r['type'], 'detail': r['detail'], 'lat': _n(r['lat'], 6), 'lon': _n(r['lon'], 6)}
      ],
      'daily': [
        for (final r in dy)
          {
            'day': r['day'],
            'km': _n(r['km'], 1),
            'kwh_out': _n(((r['out_wh'] as num?) ?? 0) / 1000, 2),
            'kwh_in': _n(((r['in_wh'] as num?) ?? 0) / 1000, 2),
            'kwh_regen': _n(((r['regen_wh'] as num?) ?? 0) / 1000, 2),
            'drive_h': _n(((r['drive_s'] as num?) ?? 0) / 3600, 2),
            'charge_h': _n(((r['charge_s'] as num?) ?? 0) / 3600, 2),
            'on_h': _n(((r['on_s'] as num?) ?? 0) / 3600, 2),
            'max_spd': _n(r['max_spd'], 0),
            'max_delta': _n(r['max_delta'], 0),
            'trips': r['trips'],
          }
      ],
    };
    final more = g.length == 1500 || s.length == 1500 || tr.length == 100 || ch.length == 100 || ev.length == 300 || dy.length == 60;
    return _Batch(payload, maxId(g), maxId(s), maxId(ev), [for (final r in tr) r['id'] as int],
        [for (final r in ch) r['id'] as int], [for (final r in dy) r['day'] as String], more);
  }

  Future<void> _mark(_Batch b) async {
    final d = db.db;
    if (b.gpsMax > 0) await d.rawUpdate('UPDATE gps SET up = 1 WHERE up = 0 AND id <= ?', [b.gpsMax]);
    if (b.samplesMax > 0) await d.rawUpdate('UPDATE samples SET up = 1 WHERE up = 0 AND id <= ?', [b.samplesMax]);
    if (b.eventsMax > 0) await d.rawUpdate('UPDATE events SET up = 1 WHERE up = 0 AND id <= ?', [b.eventsMax]);
    if (b.trips.isNotEmpty) await d.rawUpdate('UPDATE trips SET up = 1 WHERE id IN (${b.trips.join(',')})');
    if (b.charges.isNotEmpty) await d.rawUpdate('UPDATE charges SET up = 1 WHERE id IN (${b.charges.join(',')})');
    for (final day in b.days) {
      await d.rawUpdate('UPDATE daily SET dirty = 0 WHERE day = ?', [day]);
    }
  }

  Future<String?> _post(Map<String, Object?> payload) async {
    final packed = base64Encode(gzip.encode(utf8.encode(jsonEncode(payload))));
    return _send(jsonEncode({'key': cfg.cloudKey, 'z': packed}));
  }

  /// Checks the web-app link and key, and creates the Drive folder and sheet.
  Future<String> test() async {
    if (!cfg.cloudUrl.startsWith('http')) return 'Enter the web app link (https://script.google.com/…/exec)';
    if (cfg.cloudKey.isEmpty) return 'Enter the secret key';
    final err = await _send(jsonEncode({'key': cfg.cloudKey, 'ping': true, 'device': _device()}));
    return err ?? 'Connected. Data will appear in Google Drive › EcoSafar Fleet.';
  }

  Future<String?> _send(String body) async {
    final client = http.Client();
    try {
      final req = http.Request('POST', Uri.parse(cfg.cloudUrl))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..body = body;
      var res = await http.Response.fromStream(await client.send(req).timeout(const Duration(seconds: 60)));
      var hops = 0;
      while ({301, 302, 303, 307, 308}.contains(res.statusCode) && hops < 4) {
        final loc = res.headers['location'];
        if (loc == null) break;
        res = await client.get(Uri.parse(loc)).timeout(const Duration(seconds: 60));
        hops++;
      }
      if (res.statusCode != 200) return 'Server replied HTTP ${res.statusCode}';
      final j = jsonDecode(res.body);
      if (j is Map && j['ok'] == true) return null;
      return (j is Map && j['error'] != null) ? 'Server: ${j['error']}' : 'Unexpected reply from server';
    } on FormatException {
      return 'Reply was not JSON. Use the web-app link that ends in /exec.';
    } on TimeoutException {
      return 'Timed out';
    } finally {
      client.close();
    }
  }
}
