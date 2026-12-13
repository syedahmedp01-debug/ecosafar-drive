import 'package:flutter/foundation.dart';

/// The app's own recent log (what it prints), kept in memory so EcoSafar can ask a phone for it
/// ("Get log" in EcoSafar Admin) when something goes wrong. Nothing is stored on disk.
class AppLog {
  static final List<String> _lines = [];
  static bool _installed = false;

  static void add(String? m) {
    if (m == null || m.isEmpty) return;
    final t = DateTime.now();
    String two(int x) => x.toString().padLeft(2, '0');
    _lines.add('${t.month}/${t.day} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} $m');
    if (_lines.length > 900) _lines.removeRange(0, _lines.length - 900);
  }

  /// The last lines, newest last, at most [maxChars] characters.
  static String text({int maxChars = 40000}) {
    final b = StringBuffer();
    var n = 0;
    final out = <String>[];
    for (var i = _lines.length - 1; i >= 0; i--) {
      n += _lines[i].length + 1;
      if (n > maxChars) break;
      out.add(_lines[i]);
    }
    for (final l in out.reversed) {
      b.writeln(l);
    }
    return b.toString();
  }

  /// Copies everything the app prints (debugPrint) into the log as well.
  static void install() {
    if (_installed) return;
    _installed = true;
    final orig = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) {
      add(m);
      orig(m, wrapWidth: wrapWidth);
    };
  }
}
