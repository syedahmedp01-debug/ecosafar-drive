import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/db.dart';
import '../platform/native.dart';

/// Messages from EcoSafar (sent from EcoSafar Admin or the web dashboard) to this car. New ones
/// show as a notification and on Home until the customer taps OK; EcoSafar sees when it was read.
class Inbox extends ChangeNotifier {
  final Db db;
  Inbox(this.db);

  /// Newest last: {id, t, text, level, read}.
  List<Map<String, dynamic>> items = [];
  final Set<String> _readHere = {}, _reported = {}, _notified = {};

  Future<void> load() async {
    try {
      final s = await db.get('inbox');
      if (s == null) return;
      final j = jsonDecode(s) as Map<String, dynamic>;
      items = [for (final x in (j['items'] as List? ?? const [])) if (x is Map) x.cast<String, dynamic>()];
      _readHere.addAll([for (final x in (j['read'] as List? ?? const [])) '$x']);
      _reported.addAll([for (final x in (j['reported'] as List? ?? const [])) '$x']);
      _notified.addAll([for (final x in (j['notified'] as List? ?? const [])) '$x']);
    } catch (_) {}
  }

  Future<void> _save() => db.set(
      'inbox',
      jsonEncode({
        'items': items,
        'read': _readHere.toList(),
        'reported': _reported.toList(),
        'notified': _notified.toList(),
      }));

  bool isRead(Map<String, dynamic> m) => _readHere.contains('${m['id']}') || ((m['read'] as num?) ?? 0) > 0;

  List<Map<String, dynamic>> get unread => [for (final m in items) if (!isRead(m)) m];

  /// The car's messages as the server has them (an empty list changes nothing).
  Future<void> offer(Object? list) async {
    if (list is! List || list.isEmpty) return;
    final fresh = [for (final x in list) if (x is Map && '${x['id'] ?? ''}'.isNotEmpty) x.cast<String, dynamic>()];
    final old = {for (final m in items) '${m['id']}': m};
    var changed = false;
    for (final m in fresh) {
      final id = '${m['id']}';
      if (old[id] == null || jsonEncode(old[id]) != jsonEncode(m)) changed = true;
      old[id] = m;
    }
    if (!changed) return;
    items = old.values.toList()..sort((a, b) => ((a['t'] as num?) ?? 0).compareTo((b['t'] as num?) ?? 0));
    if (items.length > 30) items = items.sublist(items.length - 30);
    var news = 0;
    for (final m in unread) {
      final id = '${m['id']}';
      if (_notified.add(id)) {
        news++;
        unawaited(Native.alert(4301, 'Message from EcoSafar', '${m['text'] ?? ''}'));
      }
    }
    if (news > 0) debugPrint('INBOX: $news new message(s) from EcoSafar');
    await _save();
    notifyListeners();
  }

  Future<void> markRead(String id) async {
    if (!_readHere.add(id)) return;
    await _save();
    notifyListeners();
  }

  /// Read here but not yet told to the server.
  List<String> get toReport => _readHere.difference(_reported).toList();

  Future<void> reported(List<String> ids) async {
    _reported.addAll(ids);
    await _save();
  }
}
