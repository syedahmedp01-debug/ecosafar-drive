import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/clock.dart';
import '../data/config.dart';
import '../data/db.dart';
import 'uploader.dart';

/// A link to the live trip. It ends by itself.
class LiveLink {
  final String id, name;
  final DateTime made, until;
  const LiveLink(this.id, this.name, this.made, this.until);

  static LiveLink? of(Object? o) {
    if (o is! Map || o['until'] is! num || '${o['id'] ?? ''}'.isEmpty) return null;
    DateTime t(Object? v) => DateTime.fromMillisecondsSinceEpoch(v is num ? v.toInt() : 0);
    return LiveLink('${o['id']}', '${o['name'] ?? ''}', t(o['made']), t(o['until']));
  }

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'made': made.millisecondsSinceEpoch, 'until': until.millisecondsSinceEpoch};
}

/// This car on the EcoSafar website (server v11): links to the live trip, the battery passport, and the
/// address where the owner opens the car on an iPhone or a computer. The server makes and ends the
/// links; what it said last is kept, so that the page shows something without internet too.
class Links extends ChangeNotifier {
  final Db db;
  final AppConfig cfg;
  final Uploader up;
  Links(this.db, this.cfg, this.up);

  List<LiveLink> _live = [];
  String passport = ''; // id of the passport page, empty = switched off
  bool busy = false, known = false; // known: the server has answered once

  /// Links that still work, the newest first.
  List<LiveLink> get live => [for (final x in _live.reversed) if (x.until.isAfter(clockNow())) x];

  bool get ready => missing == null;

  /// Why there are no links on this phone, in words for the customer. Null when everything is there.
  String? get missing {
    if (!cfg.consent || !cfg.cloudEnabled) return 'This needs data sharing with EcoSafar, and that is switched off on this phone.';
    if (!cfg.serverSet || !cfg.registered) return 'This works after the phone is registered with EcoSafar: More, then Data sharing.';
    if (cfg.serverVersion < 11 || cfg.siteUrl.isEmpty) return 'EcoSafar is still setting this up. It appears here by itself as soon as their website is connected.';
    return null;
  }

  String liveUrl(LiveLink x) => '${cfg.siteUrl}/live/#${x.id}';
  String get passUrl => passport.isEmpty ? '' : '${cfg.siteUrl}/passport/#$passport';
  String get myUrl => '${cfg.siteUrl}/my/#car=${Uri.encodeQueryComponent(cfg.vehicleId)}';

  Future<void> load() async {
    try {
      final j = jsonDecode(await db.get('links') ?? '{}');
      if (j is! Map) return;
      _take(j);
      passport = '${j['passport'] ?? ''}';
    } catch (e) {
      debugPrint('LINKS: stored links unreadable: $e');
    }
  }

  void _take(Map<dynamic, dynamic> j) {
    if (j['shares'] is List) _live = [for (final x in j['shares'] as List) if (LiveLink.of(x) case final l?) l];
  }

  /// One request to the server. Null when it worked, otherwise what to tell the customer.
  Future<String?> _ask(String what, [Map<String, Object?> more = const {}]) async {
    if (missing != null) return missing;
    if (busy) return 'One moment, still working';
    busy = true;
    notifyListeners();
    try {
      final r = await up.web(what, more);
      if (r.err != null) {
        return r.json['login'] == true ? 'This phone is not registered with EcoSafar any more. Please call EcoSafar.' : r.err;
      }
      _take(r.json);
      if (r.json['passport'] is String) passport = r.json['passport'] as String;
      await db.set('links', jsonEncode({'shares': [for (final x in _live) x.toJson()], 'passport': passport}));
      return null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// What exists now, for example a link another phone of this car made.
  Future<String?> refresh() async {
    final err = await _ask('share') ?? await _ask('passport');
    if (err == null) known = true;
    notifyListeners();
    return err;
  }

  /// Makes a link that works for [hours]. The new link is the first of [live].
  Future<String?> share(int hours, String name) async {
    final err = await _ask('share', {'hours': hours, 'name': name.trim()});
    if (err == null) up.sharing();
    return err;
  }

  Future<String?> stop(LiveLink x) => _ask('share', {'stop': x.id});
  Future<String?> setPassport(bool on) => _ask('passport', {'on': on});
}
