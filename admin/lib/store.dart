import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The last server replies, kept on this phone so every screen opens at once with what was known
/// before, and is then brought up to date. Cleared when the owner signs out.
class Store {
  static const _prefix = 'cache:';
  static const _maxCars = 8;

  static Future<Map<String, dynamic>?> read(String key) async {
    try {
      final s = (await SharedPreferences.getInstance()).getString('$_prefix$key');
      final j = s == null ? null : jsonDecode(s);
      return j is Map ? j.cast<String, dynamic>() : null;
    } catch (_) {
      return null; // a damaged entry is only a cache miss
    }
  }

  static Future<void> write(String key, String json) async {
    final p = await SharedPreferences.getInstance();
    if (key.startsWith('car:')) {
      final cars = (p.getStringList('${_prefix}cars') ?? [])..remove(key);
      cars.add(key);
      while (cars.length > _maxCars) {
        await p.remove('$_prefix${cars.removeAt(0)}');
      }
      await p.setStringList('${_prefix}cars', cars);
    }
    await p.setString('$_prefix$key', json);
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys().where((k) => k.startsWith(_prefix)).toList()) {
      await p.remove(k);
    }
  }
}

/// Which sections of a page are shown, open and in which order, as the owner arranged them.
class Layout extends ChangeNotifier {
  Layout._(this.page);
  final String page;

  static final Map<String, Layout> _all = {};
  static Layout of(String page) => _all.putIfAbsent(page, () => Layout._(page).._load());

  List<String> order = [];
  Set<String> hidden = {};
  Map<String, bool> open = {}; // only what the owner changed; the rest keeps its default

  Future<void> _load() async {
    try {
      final s = (await SharedPreferences.getInstance()).getString('layout:$page');
      if (s == null) return;
      final j = jsonDecode(s) as Map;
      order = [for (final x in (j['order'] as List? ?? [])) '$x'];
      hidden = {for (final x in (j['hidden'] as List? ?? [])) '$x'};
      open = {for (final e in (j['open'] as Map? ?? {}).entries) '${e.key}': e.value == true};
      notifyListeners();
    } catch (_) {
      // a damaged layout: the defaults
    }
  }

  void _changed() {
    notifyListeners();
    SharedPreferences.getInstance().then((p) => p.setString(
        'layout:$page', jsonEncode({'order': order, 'hidden': hidden.toList(), 'open': open})));
  }

  bool isOpen(String id, bool byDefault) => open[id] ?? byDefault;

  void setOpen(String id, bool v) {
    open = {...open, id: v};
    _changed();
  }

  void setAllOpen(Iterable<String> ids, bool v) {
    open = {...open, for (final id in ids) id: v};
    _changed();
  }

  void setHidden(String id, bool v) {
    hidden = v ? {...hidden, id} : ({...hidden}..remove(id));
    _changed();
  }

  void setOrder(List<String> ids) {
    order = ids;
    _changed();
  }

  void reset() {
    order = [];
    hidden = {};
    open = {};
    _changed();
  }

  /// [ids] in the owner's order. Sections that are new in an update keep their place after the
  /// section that comes before them by default.
  List<String> arrange(List<String> ids) {
    final out = [for (final id in order) if (ids.contains(id)) id];
    for (var i = 0; i < ids.length; i++) {
      if (out.contains(ids[i])) continue;
      final before = i == 0 ? -1 : out.indexOf(ids[i - 1]);
      out.insert(before + 1, ids[i]);
    }
    return out;
  }
}
