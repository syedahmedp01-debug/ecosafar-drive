import 'package:flutter/foundation.dart';

/// Keeps the last errors so they can be shown in Diagnostics and sent to EcoSafar.
class AppErrors {
  static final List<String> recent = [];
  static String? lastNativeCrash;
  static void Function(String message)? sink;
  static final Map<String, DateTime> _sent = {};

  static void record(Object error, StackTrace? stack) {
    final t = DateTime.now();
    final head = error.toString().split('\n').first;
    final short = head.length > 300 ? head.substring(0, 300) : head;
    final st = (stack?.toString() ?? '').split('\n').where((l) => l.trim().isNotEmpty).take(6).join('\n');
    recent.insert(0, '${t.toIso8601String().substring(11, 19)}  $short\n$st');
    if (recent.length > 25) recent.removeLast();
    debugPrint('EcoSafar error: $error\n$stack');
    final last = _sent[short];
    if (last == null || t.difference(last).inMinutes >= 30) {
      _sent[short] = t;
      try {
        sink?.call(short);
      } catch (_) {}
    }
  }
}
