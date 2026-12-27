import 'dart:math' as math;

String f0(num x) => x.isFinite ? x.toStringAsFixed(0) : '—';
String f1(num x) => x.isFinite ? x.toStringAsFixed(1) : '—';
String f2(num x) => x.isFinite ? x.toStringAsFixed(2) : '—';
String f3(num x) => x.isFinite ? x.toStringAsFixed(3) : '—';

String two(int n) => n.toString().padLeft(2, '0');

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _dow = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String dayKey(DateTime t) => '${t.year}-${two(t.month)}-${two(t.day)}';
DateTime dayFromKey(String k) {
  final p = k.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String hm(DateTime t) => '${two(t.hour)}:${two(t.minute)}';
String hms(DateTime t) => '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
String dayLabel(DateTime t) => '${t.day} ${_mon[t.month - 1]}';
String dowLabel(DateTime t) => _dow[t.weekday - 1];
String monthLabel(DateTime t) => '${_mon[t.month - 1]} ${t.year}';
String dateTimeLabel(DateTime t) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(t.year, t.month, t.day);
  if (d == today) return 'Today ${hm(t)}';
  if (d == today.subtract(const Duration(days: 1))) return 'Yesterday ${hm(t)}';
  return '${dayLabel(t)} ${hm(t)}';
}

String dur(Duration d) {
  if (d.isNegative) return '0 min';
  if (d.inMinutes < 1) return '${d.inSeconds} s';
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  if (d.inHours < 48) return '${d.inHours} h ${d.inMinutes % 60} min';
  return '${d.inDays} days';
}

String ago(DateTime? t) {
  if (t == null) return 'never';
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

/// Rs 12,345
String rs(num x) {
  if (!x.isFinite) return 'Rs —';
  final neg = x < 0;
  final s = x.abs().round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '${neg ? '-' : ''}Rs ${b.toString()}';
}

String thousands(num x, {int decimals = 0}) {
  final s = x.toStringAsFixed(decimals);
  final parts = s.split('.');
  final ip = parts[0].replaceAll('-', '');
  final b = StringBuffer();
  for (var i = 0; i < ip.length; i++) {
    if (i > 0 && (ip.length - i) % 3 == 0) b.write(',');
    b.write(ip[i]);
  }
  return '${x < 0 ? '-' : ''}$b${parts.length > 1 ? '.${parts[1]}' : ''}';
}

String clampText(String s, int n) => s.length <= n ? s : '${s.substring(0, math.max(0, n - 1))}…';

/// "1 trip", "12 trips".
String count(int n, String what) => '${thousands(n)} $what${n == 1 ? '' : 's'}';
