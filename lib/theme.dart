import 'dart:math' as math;
import 'package:flutter/material.dart';

/// EcoSafar brand colours (from the logo and letterhead).
class Brand {
  static const green = Color(0xFF6ABF00);
  static const blue = Color(0xFF00B5E2);
  static const bg = Color(0xFF0A1318);
  static const card = Color(0xFF132129);
  static const line = Color(0xFF1E323C);
  static const text = Color(0xFFE8F1F4);
  static const muted = Color(0xFF8AA0AA);
  static const warn = Color(0xFFFFB020);
  static const danger = Color(0xFFFF5252);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.green,
    brightness: Brightness.dark,
  ).copyWith(primary: Brand.green, secondary: Brand.blue, surface: Brand.card);
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.bg,
    appBarTheme: const AppBarTheme(backgroundColor: Brand.bg, elevation: 0),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Brand.card,
      indicatorColor: Brand.green.withOpacity(0.18),
      labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 11)),
    ),
  );
}

// ---------- shared widgets ----------

class Logo extends StatelessWidget {
  final double size;
  const Logo({super.key, this.size = 22});
  @override
  Widget build(BuildContext context) {
    final st = TextStyle(fontFamily: 'serif', fontSize: size, fontWeight: FontWeight.w700);
    return RichText(
      text: TextSpan(children: [
        TextSpan(text: 'Eco', style: st.copyWith(color: Brand.green)),
        TextSpan(text: 'Safar', style: st.copyWith(color: Brand.blue)),
      ]),
    );
  }
}

class Panel extends StatelessWidget {
  final String? title;
  final Widget child;
  final Widget? trailing;
  const Panel({super.key, this.title, required this.child, this.trailing});
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Brand.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              Expanded(
                child: Text(title!.toUpperCase(),
                    style: const TextStyle(
                        color: Brand.muted, fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w600)),
              ),
              if (trailing != null) trailing!,
            ]),
          ),
        child,
      ]),
    );
  }
}

class Metric extends StatelessWidget {
  final String label, value, unit;
  final Color? color;
  final double size;
  const Metric(this.label, this.value, this.unit, {super.key, this.color, this.size = 20});
  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(color: Brand.muted, fontSize: 11)),
      const SizedBox(height: 2),
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Flexible(
          child: Text(value,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: color ?? Brand.text)),
        ),
        const SizedBox(width: 3),
        Text(unit, style: const TextStyle(color: Brand.muted, fontSize: 11)),
      ]),
    ]);
  }
}

/// A row of metrics with equal widths.
class MetricRow extends StatelessWidget {
  final List<Metric> items;
  const MetricRow(this.items, {super.key});
  @override
  Widget build(BuildContext context) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final m in items) Expanded(child: m)]);
}

class InfoLine extends StatelessWidget {
  final String label, value;
  final Color? color;
  const InfoLine(this.label, this.value, {super.key, this.color});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(color: Brand.muted, fontSize: 13))),
          Text(value, style: TextStyle(color: color ?? Brand.text, fontSize: 13, fontWeight: FontWeight.w600)),
        ]),
      );
}

class Note extends StatelessWidget {
  final String text;
  final Color color;
  const Note(this.text, {super.key, this.color = Brand.muted});
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(top: 6), child: Text(text, style: TextStyle(color: color, fontSize: 11.5)));
}

/// Circular SOC ring with a green-to-blue gradient.
class SocRing extends CustomPainter {
  final double frac;
  SocRing(this.frac);
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 8;
    const start = math.pi * 0.75, sweep = math.pi * 1.5;
    final rect = Rect.fromCircle(center: c, radius: r);
    final bg = Paint()
      ..color = Brand.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, start, sweep, false, bg);
    final fg = Paint()
      ..shader = const SweepGradient(
        startAngle: start,
        endAngle: start + sweep,
        colors: [Brand.blue, Brand.green],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, start, sweep * frac.clamp(0.0, 1.0).toDouble(), false, fg);
  }

  @override
  bool shouldRepaint(SocRing old) => old.frac != frac;
}

// ---------- formatting ----------

String f0(num x) => x.toStringAsFixed(0);
String f1(num x) => x.toStringAsFixed(1);
String f2(num x) => x.toStringAsFixed(2);
String f3(num x) => x.toStringAsFixed(3);

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String two(int n) => n.toString().padLeft(2, '0');
String dateTimeStr(DateTime t) => '${t.day} ${_months[t.month - 1]} ${two(t.hour)}:${two(t.minute)}';
String dayLabel(DateTime t) => '${t.day} ${_months[t.month - 1]}';
String monthLabel(DateTime t) => '${_months[t.month - 1]} ${t.year}';
String durStr(Duration d) {
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  return '${d.inHours} h ${d.inMinutes % 60} min';
}

double median(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}
