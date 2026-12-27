import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../app_state.dart';
import '../core/app_log.dart';
import '../core/errors.dart';
import '../data/config.dart';
import '../data/db.dart';
import '../bms/bms_service.dart';
import '../logic/engine.dart';
import '../platform/native.dart';
import 'cloud_car.dart';
import 'inbox.dart';
import 'remote_commands.dart';

const kAppVersion = '3.1.0';

/// Packing a day of readings takes a while on a slow phone: done in the background, never on the screen's thread.
Future<String> _pack(Map<String, Object?> payload) =>
    Isolate.run(() => base64Encode(gzip.encode(utf8.encode(jsonEncode(payload)))));

class _Batch {
  final Map<String, Object?> payload;
  final int gpsMax, samplesMax, eventsMax, cellsMax;
  final List<int> trips, charges;
  final List<String> days;
  final bool more;
  _Batch(this.payload, this.gpsMax, this.samplesMax, this.eventsMax, this.cellsMax, this.trips, this.charges, this.days, this.more);
}

/// Sends everything recorded offline to the EcoSafar Google Drive (through a
/// Google Apps Script web app) whenever the phone has internet. Rows are only
/// marked as sent after the server confirms them, so nothing is lost offline.
class Uploader extends ChangeNotifier {
  final Db db;
  final AppConfig cfg;
  final Engine engine;
  Uploader(this.db, this.cfg, this.engine);

  /// Set by AppState: EcoSafar's remote commands, this car as the cloud knows it, EcoSafar's messages.
  RemoteCommands? remote;
  CloudCar? cloud;
  Inbox? inbox;

  /// Server v5+: several phones per car, sync, remote commands.
  bool get v5 => cfg.serverVersion >= 5;

  /// Server v6+: messages, live map, every BMS switch, car shutdown, phone commands.
  bool get v6 => cfg.serverVersion >= 6;

  /// Server v10+: takes the cells at every percent as this phone stored them.
  bool get v10 => cfg.serverVersion >= 10;

  DateTime? lastOk, lastTry;
  String status = 'Not synced yet';
  bool busy = false;
  int pending = 0;
  int _fails = 0;
  DateTime? _nextAllowed;
  Timer? _timer;

  Timer? _pollTimer, _liveTimer;
  DateTime? _lastPoll;

  void start() {
    _timer?.cancel();
    // driving or charging: every 90 s (the car's other phones see it nearly live); parked: see run()
    _timer = Timer.periodic(const Duration(seconds: 90), (_) => run());
    Future.delayed(const Duration(seconds: 25), run);
    // EcoSafar's commands and messages: the phone that is with the car asks every minute, the
    // car's other phones every 5 minutes (small requests, no spreadsheet on the server)
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 60), (_) => _pollTick());
    Future.delayed(const Duration(seconds: 40), _pollTick);
    // Android tells when the phone gets internet, and wakes the app about every 15 minutes even if
    // the phone had closed it: whatever is waiting goes up then, without anybody opening the app
    _wakes ??= Native.wakes.listen(woken, onError: (Object _) {});
    final r = remote;
    if (r != null) {
      r.report = () => unawaited(reportCommands());
      r.refresh = _refreshAll;
      r.logText = _logText;
    }
    _loadLast();
  }

  StreamSubscription<String>? _wakes;

  /// "net": internet is back. "job": Android's 15-minute job.
  void woken(String why) {
    debugPrint('CLOUD: woken ($why), $pending waiting');
    _nextAllowed = null;
    if (why == 'net') _fails = 0;
    final idle = lastTry == null ? 999 : DateTime.now().difference(lastTry!).inSeconds;
    if (idle > 20) unawaited(run(force: pending > 0 || why == 'net'));
    unawaited(poll());
    // a phone away from the car with the widget on its home screen: the car's news about every 15 minutes
    final c = cloud;
    if (c != null && !_withCar && AppState.I.widget.placed > 0 &&
        (c.syncedAt == null || DateTime.now().difference(c.syncedAt!).inMinutes >= 14)) {
      unawaited(syncCar(quiet: true));
    }
  }

  bool get _withCar => engine.bms.state == LinkState.connected;

  void _pollTick() {
    if (!_withCar) {
      if (!v6) return; // older server: only the phone with the car asks (for commands)
      if (_lastPoll != null && DateTime.now().difference(_lastPoll!).inSeconds < 290) return;
    }
    unawaited(poll());
  }

  /// EcoSafar's "Refresh data": everything recorded goes up now, and this phone gets the car's news.
  Future<void> _refreshAll() async {
    final err = await run(force: true);
    if (err != null && err != 'Already syncing') throw Exception(err);
    await syncCar(quiet: true);
  }

  /// EcoSafar's "Get log": what the app printed lately, the phone's background settings, errors.
  Future<String> _logText() async {
    final b = StringBuffer()
      ..writeln('EcoSafar Drive $kAppVersion on ${AppState.I.phoneModel}, ${DateTime.now()}')
      ..writeln('Car ${cfg.vehicleId} · BMS ${engine.bms.state.name}${engine.bms.streaming ? ' (data coming)' : ''}'
          ' · ${engine.modeLabel} · trip ${engine.tripActive} · GPS fix ${engine.gps.hasFix}')
      ..writeln('Upload: $summary · server v${cfg.serverVersion}');
    try {
      final h = await Native.health();
      b.writeln('Phone: ${jsonEncode(h)}');
    } catch (_) {}
    if (AppErrors.recent.isNotEmpty) {
      b
        ..writeln('--- recent errors')
        ..writeln(AppErrors.recent.take(8).join('\n'));
    }
    b
      ..writeln('--- app log (newest last)')
      ..write(AppLog.text(maxChars: 38000));
    final s = b.toString();
    return s.length > 44000 ? s.substring(s.length - 44000) : s;
  }

  /// Commands for this phone: all of them on the phone with the car; only the phone's own ones
  /// (refresh, log) on a phone away from the car, so a phone never runs a stale battery command
  /// later when it meets the car.
  void _commands(Object? list) {
    if (list is! List) return;
    remote?.offer(_withCar
        ? list
        : [for (final c in list) if (c is Map && (c['type'] == 'refresh' || c['type'] == 'log')) c]);
  }

  /// What a reply from server v6 carries for every phone: messages and live mode.
  void _news(Map<String, dynamic> j) {
    final m = j['messages'];
    if (m is List && m.isNotEmpty) unawaited(inbox?.offer(m));
    final live = j['live'];
    if (live is num) _live(live.toInt());
  }

  // ---------------------------------------------------------------- live map (server v6)

  int _liveLeft = 0;
  DateTime? _liveSetAt;
  bool _posBusy = false;

  /// EcoSafar is watching the live map: the phone with the car sends its position every 10 s.
  void _live(int seconds) {
    _liveLeft = seconds;
    _liveSetAt = DateTime.now();
    if (seconds > 0 && _liveTimer == null) {
      debugPrint('CLOUD: live map on');
      _liveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _sendPos());
      unawaited(_sendPos());
    }
  }

  bool get _liveOn => _liveLeft > 0 && _liveSetAt != null && DateTime.now().difference(_liveSetAt!).inSeconds < _liveLeft;

  Future<void> _sendPos() async {
    if (!_liveOn || !v6 || !cfg.cloudReady) {
      _liveTimer?.cancel();
      _liveTimer = null;
      return;
    }
    // only the phone that is with the car (the others would show where the phone is, not the car)
    if (!(_withCar || engine.tripActive) || _posBusy) return;
    _posBusy = true;
    try {
      final f = engine.gps.last;
      final x = engine.d;
      final r = await _call({
        'key': cfg.cloudKey,
        'dev': cfg.deviceId,
        'tok': cfg.regToken,
        'pos': {
          't': DateTime.now().millisecondsSinceEpoch,
          if (f != null) 'lat': _n(f.lat, 6),
          if (f != null) 'lon': _n(f.lon, 6),
          'spd': _n(engine.gps.nowKmh, 1),
          'soc': x?.soc,
          'kw': _n(x?.powerKw, 2),
          'v': _n(x?.voltage, 2),
          'i': _n(x?.current, 1),
          'mode': engine.modeLabel,
        },
      });
      if (r.err == null && r.json['live'] is num) {
        _liveLeft = (r.json['live'] as num).toInt();
        _liveSetAt = DateTime.now();
      }
    } catch (_) {
    } finally {
      _posBusy = false;
    }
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
    if (!cfg.serverSet) return 'Cloud upload not set up';
    if (!cfg.registered) return 'This phone is not registered with EcoSafar yet';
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
        'bms_id': cfg.bmsId,
        'app': kAppVersion,
        'phone_model': AppState.I.phoneModel,
        // the car's admin password (salt + PBKDF2 hash only), shared with the car's new phones
        if (v5 && cfg.hasPassword) 'pwd': {'s': cfg.pwdSalt, 'h': cfg.pwdHash, 'i': cfg.pwdIter},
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
        final sent = [for (final r in (b.payload['cmd_results'] as List?) ?? const []) '${(r as Map)['id']}'];
        final err = await _post(b.payload);
        if (err != null) throw Exception(err);
        await _mark(b);
        remote?.confirmed(sent);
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
      _nextAllowed = DateTime.now().add(Duration(seconds: math.min(300, 20 << math.min(_fails, 4))));
      final msg = e.toString().replaceFirst('Exception: ', '');
      status = msg.contains('SocketException') || msg.contains('Failed host lookup') || msg.contains('No internet')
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

  static List<num> _nums(Object? s) =>
      s is! String || s.isEmpty ? const [] : [for (final x in s.split(',')) num.tryParse(x) ?? 0];

  Future<_Batch> _batch() async {
    final g = await db.query('gps', where: 'up = 0', orderBy: 'id', limit: 1500);
    final s = await db.query('samples', where: 'up = 0', orderBy: 'id', limit: 1500);
    final tr = await db.query('trips', where: 'up = 0 AND end_t IS NOT NULL', orderBy: 'id', limit: 100);
    final ch = await db.query('charges', where: 'up = 0', orderBy: 'id', limit: 100);
    final ev = await db.query('events', where: 'up = 0', orderBy: 'id', limit: 300);
    final dy = await db.query('daily', where: 'dirty = 1', orderBy: 'day', limit: 60);
    final cl = v10
        ? await db.query('cells', where: 'id > ?', whereArgs: [int.tryParse(await db.get('cells_up') ?? '') ?? 0], orderBy: 'id', limit: 200)
        : const <Map<String, Object?>>[];
    int maxId(List<Map<String, Object?>> rows) => rows.isEmpty ? 0 : rows.last['id'] as int;
    final results = remote?.results ?? const <Map<String, Object?>>[];
    final payload = <String, Object?>{
      'key': cfg.cloudKey,
      'v': 1,
      'device': _device(),
      'status': engine.statusJson(),
      if (v5 && results.isNotEmpty) 'cmd_results': [for (final r in results) Map<String, Object?>.from(r)],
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
      if (v10)
        'cells': [
          for (final r in cl) [r['t'], r['shown'], _n(r['i'], 1), _n(r['temp'], 1), _nums(r['v']), _nums(r['ir'])]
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
            if (r['brake_wh'] != null) 'brake_wh': _n(r['brake_wh'], 0),
            if (r['ghost'] == 1) 'ghost': 1,
            if (r['resumed'] == 1) 'resumed': 1,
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
            if (r['est'] == 1) 'est': 1,
            if (((r['gap_s'] as num?) ?? 0) > 60) 'gap_s': r['gap_s'],
            if (r['soc_real'] != null) 'soc_real': r['soc_real'],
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
    final more = g.length == 1500 || s.length == 1500 || tr.length == 100 || ch.length == 100 || ev.length == 300 || dy.length == 60 || cl.length == 200;
    return _Batch(payload, maxId(g), maxId(s), maxId(ev), maxId(cl), [for (final r in tr) r['id'] as int],
        [for (final r in ch) r['id'] as int], [for (final r in dy) r['day'] as String], more);
  }

  Future<void> _mark(_Batch b) async {
    final d = db.db;
    if (b.gpsMax > 0) await d.rawUpdate('UPDATE gps SET up = 1 WHERE up = 0 AND id <= ?', [b.gpsMax]);
    if (b.samplesMax > 0) await d.rawUpdate('UPDATE samples SET up = 1 WHERE up = 0 AND id <= ?', [b.samplesMax]);
    if (b.cellsMax > 0) await db.set('cells_up', '${b.cellsMax}');
    if (b.eventsMax > 0) await d.rawUpdate('UPDATE events SET up = 1 WHERE up = 0 AND id <= ?', [b.eventsMax]);
    if (b.trips.isNotEmpty) await d.rawUpdate('UPDATE trips SET up = 1 WHERE id IN (${b.trips.join(',')})');
    if (b.charges.isNotEmpty) await d.rawUpdate('UPDATE charges SET up = 1 WHERE id IN (${b.charges.join(',')})');
    for (final day in b.days) {
      await d.rawUpdate('UPDATE daily SET dirty = 0 WHERE day = ?', [day]);
    }
  }

  Future<String?> _post(Map<String, Object?> payload) async {
    final packed = await _pack(payload);
    final r = await _call({'key': cfg.cloudKey, 'dev': cfg.deviceId, 'tok': cfg.regToken, 'z': packed});
    if (r.err == null) {
      await _settings(r.json['settings']);
      await _server(r.json);
      if (v5) _commands(r.json['commands'] ?? const []);
      if (v6) _news(r.json);
    }
    if (r.json['reg'] == true) return 'This phone is not registered with EcoSafar. Please call EcoSafar.';
    return r.err;
  }

  /// What every reply can carry: the server's version, and the car's admin password for a phone
  /// that has none yet.
  Future<void> _server(Map<String, dynamic> j) async {
    final v = j['version'];
    if (v is num && v.toInt() != cfg.serverVersion) {
      cfg.serverVersion = v.toInt();
      await cfg.save();
      debugPrint('CLOUD: server version ${cfg.serverVersion}');
    }
    if (j['admin'] is Map && await AppState.I.admin.adoptShared(j['admin'])) {
      debugPrint('CLOUD: admin password taken from the car\'s other phone');
    }
  }

  // ---------------------------------------------------------------- server v5: several phones, commands

  bool _polling = false;

  /// Asks whether EcoSafar sent a command or a message (cheap request), and tells which messages
  /// the customer has read.
  Future<void> poll() async {
    if (_polling || !v5 || !cfg.cloudReady) return;
    if (!_withCar && !v6) return;
    _polling = true;
    _lastPoll = DateTime.now();
    try {
      final read = inbox?.toReport ?? const <String>[];
      final r = await _call({
        'key': cfg.cloudKey,
        'dev': cfg.deviceId,
        'tok': cfg.regToken,
        'poll': 1,
        if (v6 && read.isNotEmpty) 'read': read,
      });
      if (r.err == null) {
        _commands(r.json['commands'] ?? const []);
        if (v6) {
          if (read.isNotEmpty) await inbox?.reported(read);
          _news(r.json);
        }
      } else if (r.json['resync'] == true) {
        await syncCar(quiet: true);
      }
    } catch (_) {
    } finally {
      _polling = false;
    }
  }

  /// Sends command results at once (they also go with the next upload if this fails).
  Future<void> reportCommands() async {
    final rs = remote?.results ?? const <Map<String, Object?>>[];
    if (rs.isEmpty || !v5 || !cfg.cloudReady) return;
    final sent = [for (final r in rs) Map<String, Object?>.from(r)];
    final r = await _call({'key': cfg.cloudKey, 'dev': cfg.deviceId, 'tok': cfg.regToken, 'cmdres': sent});
    if (r.err == null) {
      remote?.confirmed([for (final x in sent) '${x['id']}']);
      _commands(r.json['commands'] ?? const []);
      if (v6) _news(r.json);
    }
  }

  /// This car from the cloud: the status reported by the phone that is with the car, and trips and
  /// charging from the car's other phones. Only this phone's own car (the server checks the token).
  Future<String?> syncCar({bool quiet = false}) async {
    final c = cloud;
    if (c == null || !v5 || !cfg.registered || !cfg.serverSet || c.busy) return null;
    c.busy = true;
    if (!quiet) c.changed();
    try {
      final r = await _call({
        'key': cfg.cloudKey,
        'dev': cfg.deviceId,
        'tok': cfg.regToken,
        'sync': {'trips': c.tripsAfter, 'charges': c.chargesAfter, 'events': DateTime.now().millisecondsSinceEpoch},
      });
      if (r.err != null) {
        c.error = r.err;
        return r.err;
      }
      await _server(r.json);
      await c.apply(r.json);
      // a second phone learns the car's BMS, so it connects by itself when it is next to the car
      final dv = r.json['vehicle'] is Map ? (r.json['vehicle'] as Map)['device'] : null;
      if (dv is Map && cfg.bmsId.isEmpty) await engine.bms.adopt('${dv['bms_id'] ?? ''}', '${dv['bms'] ?? ''}');
      if (v6) {
        _commands(r.json['commands'] ?? const []);
        _news(r.json);
      } else if (_withCar) {
        remote?.offer(r.json['commands'] ?? const []);
      }
      return null;
    } finally {
      c.busy = false;
      c.changed();
    }
  }

  /// The GPS route of a trip another phone of this car recorded: [t_ms, lat, lon, km/h] points.
  Future<List<List<double>>> cloudTrack(int start, int end) async {
    if (!v5 || !cfg.registered) return const [];
    final r = await _call({
      'key': cfg.cloudKey,
      'dev': cfg.deviceId,
      'tok': cfg.regToken,
      'track': {'start': start, 'end': end},
    });
    if (r.err != null) throw Exception(r.err);
    return [
      for (final p in (r.json['points'] as List? ?? const []))
        if (p is List && p.length >= 4) [for (final x in p.take(4)) x is num ? x.toDouble() : 0.0]
    ];
  }

  /// A request of the website's kind (server v11), with this phone's own token: links to the live
  /// trip and the battery passport.
  Future<({String? err, Map<String, dynamic> json})> web(String what, Map<String, Object?> more) async {
    final r = await _call({'web': what, 'dev': cfg.deviceId, 'tok': cfg.regToken, ...more});
    if (r.err == null) {
      await _server(r.json);
      if (r.json['site'] is String) await _settings({'site': r.json['site']});
    }
    return r;
  }

  /// A live link was made on this phone: if it is with the car, the position goes out at once, and not
  /// only when the server says that somebody is looking (asked once a minute).
  void sharing() {
    if (v6 && (_withCar || engine.tripActive)) _live(180);
  }

  Future<void> _settings(Object? s) async {
    if (cfg.applySettings(s)) {
      debugPrint('CLOUD: settings from EcoSafar esp=${cfg.espMode} petrol=${cfg.petrolPrice} kwh=${cfg.kwhPrice}');
      await cfg.save();
    }
  }

  /// Checks the web-app link and key, and creates the Drive folder and sheet.
  Future<String> test() async {
    if (!cfg.cloudUrl.startsWith('http')) return 'Enter the web app link (https://script.google.com/…/exec)';
    if (cfg.cloudKey.isEmpty) return 'Enter the secret key';
    final r = await _call({'key': cfg.cloudKey, 'ping': true, 'dev': cfg.deviceId, 'tok': cfg.regToken});
    if (r.err != null) return r.err!;
    await _settings(r.json['settings']);
    await _server(r.json);
    return r.json['registered'] == true
        ? 'Connected. Data will appear in Google Drive › EcoSafar Fleet.'
        : 'Connected to the server. This phone is not registered yet.';
  }

  // ---------------------------------------------------------------- registration

  Map<String, Object?> _regBase(String what) => {
        'key': cfg.cloudKey,
        'reg': what,
        'dev': {'id': cfg.deviceId, 'app': kAppVersion, 'model': AppState.I.phoneModel},
      };

  /// Registers this phone with the car number and the key EcoSafar gave the customer.
  /// Returns null when the phone is registered, otherwise a message.
  Future<String?> register(String vehicle, String key) async {
    if (!cfg.serverSet) return 'The EcoSafar server link is missing';
    final r = await _call({..._regBase('register'), 'vehicle': vehicle.trim(), 'code': key.trim()});
    if (r.err != null) return r.err;
    return _regReply(r.json);
  }

  /// Asks EcoSafar to activate this phone (for customers who can't use the key).
  Future<String?> requestActivation(String name, String phone, String vehicle) async {
    if (!cfg.serverSet) return 'The EcoSafar server link is missing';
    final r = await _call({..._regBase('request'), 'name': name.trim(), 'phone': phone.trim(), 'vehicle': vehicle.trim()});
    if (r.err != null) return r.err;
    return _regReply(r.json);
  }

  /// Asks the server whether EcoSafar has activated this phone yet.
  Future<String?> checkRegistration() async {
    if (!cfg.serverSet) return 'The EcoSafar server link is missing';
    final r = await _call(_regBase('status'));
    if (r.err != null) return r.err;
    return _regReply(r.json);
  }

  Future<String?> _regReply(Map<String, dynamic> j) async {
    final state = '${j['state'] ?? ''}';
    if (state == 'active' && '${j['token'] ?? ''}'.isNotEmpty) {
      cfg
        ..regState = 'active'
        ..regToken = '${j['token']}'
        ..regCode = '';
      final p = j['profile'];
      if (p is Map) cfg.applyProfile(p);
      cfg.applySettings(j['settings']);
      await cfg.save();
      await _server(j);
      debugPrint('CLOUD: registered as ${cfg.vehicleId}');
      _nextAllowed = null;
      _fails = 0;
      notifyListeners();
      return null;
    }
    if (state == 'pending') {
      cfg
        ..regState = 'pending'
        ..regCode = '${j['code'] ?? ''}';
      await cfg.save();
      debugPrint('CLOUD: waiting for activation, code ${cfg.regCode}');
      notifyListeners();
      return 'pending';
    }
    if (state == 'blocked') return 'This phone is blocked. Please call EcoSafar.';
    if (state == 'none') {
      cfg.regState = '';
      await cfg.save();
      return 'No request found. Please send it again.';
    }
    return 'Unexpected reply from server';
  }

  // ---------------------------------------------------------------- transport

  Future<({String? err, Map<String, dynamic> json})> _call(Map<String, Object?> body) async {
    final client = _client ??= http.Client();
    try {
      final req = http.Request('POST', Uri.parse(cfg.cloudUrl))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body);
      var res = await http.Response.fromStream(await client.send(req).timeout(const Duration(seconds: 60)));
      var hops = 0;
      while ({301, 302, 303, 307, 308}.contains(res.statusCode) && hops < 4) {
        final loc = res.headers['location'];
        if (loc == null) break;
        res = await client.get(Uri.parse(loc)).timeout(const Duration(seconds: 60));
        hops++;
      }
      if (res.statusCode != 200) return (err: 'Server replied HTTP ${res.statusCode}', json: <String, dynamic>{});
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is! Map) return (err: 'Unexpected reply from server', json: <String, dynamic>{});
      final m = j.cast<String, dynamic>();
      if (m['ok'] == true) return (err: null, json: m);
      return (err: m['error'] != null ? '${m['error']}' : 'Unexpected reply from server', json: m);
    } on FormatException {
      return (err: 'Reply was not JSON. Use the web-app link that ends in /exec.', json: <String, dynamic>{});
    } on TimeoutException {
      _dropClient();
      return (err: 'Timed out', json: <String, dynamic>{});
    } catch (e) {
      _dropClient();
      final s = e.toString();
      return (
        err: s.contains('SocketException') || s.contains('host lookup') ? 'No internet connection' : s,
        json: <String, dynamic>{}
      );
    }
  }

  /// One connection for all requests (a new one each time costs a slow phone a second of work).
  http.Client? _client;
  void _dropClient() {
    _client?.close();
    _client = null;
  }
}
