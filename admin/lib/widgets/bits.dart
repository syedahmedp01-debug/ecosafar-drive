import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart' show n;
import '../core/format.dart';
import '../core/theme.dart';
import '../stats.dart';

/// A number that runs to its new value instead of jumping.
class Rolling extends StatelessWidget {
  final double? value;
  final int decimals;
  final TextStyle style;
  final String suffix;
  const Rolling(this.value, {super.key, this.decimals = 0, required this.style, this.suffix = ''});

  @override
  Widget build(BuildContext context) => value == null
      ? Text('—', style: style)
      : TweenAnimationBuilder<double>(
          tween: Tween(end: value!),
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Text('${v.toStringAsFixed(decimals)}$suffix', style: style, maxLines: 1),
        );
}

/// Value over a small label, for the strips under the car.
class Metric extends StatelessWidget {
  final String label, unit;
  final double? value;
  final int decimals;
  final Color? color;
  const Metric(this.label, this.value, this.unit, {super.key, this.decimals = 0, this.color});

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Flexible(child: FittedBox(child: Rolling(value, decimals: decimals, style: numStyle(23, weight: FontWeight.w600, color: color)))),
            const SizedBox(width: 3),
            Text(unit, style: tSmall),
          ]),
          const SizedBox(height: 4),
          Text(label, style: tSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      );
}

/// Round button with its name below, like the controls of a car app.
class RoundAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  const RoundAction(this.icon, this.label, this.onTap, {super.key, this.color});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Material(
            color: C.card2,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap == null
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      onTap!();
                    },
              child: SizedBox(width: 54, height: 54, child: Icon(icon, size: 23, color: onTap == null ? C.faint : (color ?? C.text))),
            ),
          ),
          const SizedBox(height: 6),
          Text(label, style: tSmall),
        ]),
      );
}

/// Sideways tabs in one line; the chosen one is a bright pill.
class PillTabs extends StatefulWidget {
  final List<String> names;
  final int index;
  final ValueChanged<int> onTap;
  const PillTabs(this.names, this.index, this.onTap, {super.key});
  @override
  State<PillTabs> createState() => _PillTabsState();
}

class _PillTabsState extends State<PillTabs> {
  late final _keys = [for (final _ in widget.names) GlobalKey()];

  @override
  void didUpdateWidget(PillTabs old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    final c = _keys[widget.index].currentContext;
    if (c != null) Scrollable.ensureVisible(c, alignment: 0.5, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(children: [
          for (final (i, s) in widget.names.indexed)
            Padding(
              key: _keys[i],
              padding: const EdgeInsets.only(right: 6),
              child: Semantics(
                button: true,
                selected: i == widget.index,
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onTap(i);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(color: i == widget.index ? C.text : C.card, borderRadius: BorderRadius.circular(22)),
                    child: Text(s,
                        style: TextStyle(fontFamily: kFont, fontSize: 14, fontWeight: FontWeight.w600, color: i == widget.index ? C.bg : C.muted)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// The shape of a page while its first data loads.
class Skeleton extends StatefulWidget {
  final List<double> heights;
  const Skeleton({super.key, this.heights = const [150, 90, 220]});
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading',
        child: FadeTransition(
          opacity: Tween(begin: 0.45, end: 1.0).animate(a),
          child: Column(children: [
            for (final h in widget.heights)
              Container(height: h, margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(24))),
          ]),
        ),
      );
}

/// The last days hour by hour: when the car drove and when it charged.
class WeekStrip extends StatelessWidget {
  final List<({DateTime day, List<Block> blocks})> days;
  const WeekStrip(this.days, {super.key});

  static Color color(Act a) => a == Act.drive ? const Color(0xFF0099D6) : const Color(0xFF5AA800);

  @override
  Widget build(BuildContext context) {
    double sum(List<Block> l, Act a) => l.where((b) => b.what == a).fold(0, (s, b) => s + b.to - b.from);
    return Column(children: [
      for (final d in days)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 38, child: Text(d == days.first ? 'Today' : dowLabel(d.day), style: tSmall.copyWith(color: C.text))),
            Expanded(
              child: Semantics(
                label: 'driving ${f1(sum(d.blocks, Act.drive))} hours, charging ${f1(sum(d.blocks, Act.charge))} hours',
                child: SizedBox(height: 20, width: double.infinity, child: CustomPaint(painter: _StripPainter(d.blocks))),
              ),
            ),
            SizedBox(width: 44, child: Text('${f1(sum(d.blocks, Act.drive))} h', textAlign: TextAlign.right, style: tSmall)),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.only(left: 38, right: 44, top: 2),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (final h in ['0', '6', '12', '18', '24']) Text(h, style: tSmall)]),
      ),
      const SizedBox(height: 8),
      Row(children: [
        _key(color(Act.drive), 'Driving'),
        const SizedBox(width: 16),
        _key(color(Act.charge), 'Charging'),
        const Spacer(),
        Text('hours driven', style: tSmall),
      ]),
    ]);
  }

  static Widget _key(Color c, String s) => Row(children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(s, style: tSmall),
      ]);
}

class _StripPainter extends CustomPainter {
  final List<Block> blocks;
  _StripPainter(this.blocks);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)), Paint()..color = C.card2);
    for (final h in [6, 12, 18]) {
      final x = size.width * h / 24;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), Paint()..color = C.card);
    }
    for (final b in blocks) {
      final x0 = size.width * b.from / 24, x1 = math.max(x0 + 3, size.width * b.to / 24);
      canvas.drawRRect(RRect.fromLTRBR(x0, 0, x1, size.height, const Radius.circular(3)), Paint()..color = WeekStrip.color(b.what));
    }
  }

  @override
  bool shouldRepaint(_StripPainter o) => o.blocks != blocks;
}

/// Kilometres of every day, week by week: the darker the day, the less was driven.
class KmCalendar extends StatefulWidget {
  final List<Map<String, dynamic>> daily;
  final int weeks;
  const KmCalendar(this.daily, {super.key, this.weeks = 13});
  @override
  State<KmCalendar> createState() => _KmCalendarState();
}

class _KmCalendarState extends State<KmCalendar> {
  DateTime? day;

  @override
  Widget build(BuildContext context) {
    final km = {for (final d in widget.daily) '${d['day']}': n(d['km']) ?? 0};
    final now = DateTime.now(), today = DateTime(now.year, now.month, now.day);
    final monday = DateTime(today.year, today.month, today.day - today.weekday + 1 - 7 * (widget.weeks - 1));
    final top = km.values.fold<double>(20, math.max);
    final pick = day ?? today;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${pick == today ? 'Today' : '${dowLabel(pick)}, ${dayLabel(pick)}'}: ${f1(km[dayKey(pick)] ?? 0)} km', style: tBody.copyWith(fontWeight: FontWeight.w600)),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, c) {
        const left = 30.0;
        final s = (c.maxWidth - left) / widget.weeks;
        return GestureDetector(
          onTapDown: (d) {
            final w = ((d.localPosition.dx - left) / s).floor(), r = (d.localPosition.dy / s).floor();
            if (w < 0 || w >= widget.weeks || r < 0 || r > 6) return;
            final t = DateTime(monday.year, monday.month, monday.day + w * 7 + r);
            if (!t.isAfter(today)) setState(() => day = t);
          },
          child: SizedBox(height: s * 7, width: c.maxWidth, child: CustomPaint(painter: _CalPainter(km, monday, today, pick, widget.weeks, top, left))),
        );
      }),
      const SizedBox(height: 8),
      Row(children: [
        Text('0 km', style: tSmall),
        const SizedBox(width: 6),
        for (final f in [0.0, 0.25, 0.5, 0.75, 1.0])
          Container(width: 14, height: 14, margin: const EdgeInsets.only(right: 3), decoration: BoxDecoration(color: heat(f), borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 4),
        Text('${f0(top)} km', style: tSmall),
        const Spacer(),
        Text('tap a day', style: tSmall),
      ]),
    ]);
  }
}

/// One hue from dark to bright.
Color heat(double f) => f <= 0 ? C.card2 : Color.lerp(const Color(0xFF0B3B50), const Color(0xFF3CCBF5), math.sqrt(f.clamp(0.0, 1.0)))!;

class _CalPainter extends CustomPainter {
  final Map<String, double> km;
  final DateTime monday, today, pick;
  final int weeks;
  final double top, left;
  _CalPainter(this.km, this.monday, this.today, this.pick, this.weeks, this.top, this.left);
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / 7;
    for (final (r, name) in [(0, 'Mon'), (3, 'Thu'), (6, 'Sun')]) {
      final p = TextPainter(text: TextSpan(text: name, style: tSmall.copyWith(fontSize: 11)), textDirection: TextDirection.ltr)..layout();
      p.paint(canvas, Offset(0, s * r + (s - p.height) / 2));
      p.dispose();
    }
    for (var w = 0; w < weeks; w++) {
      for (var r = 0; r < 7; r++) {
        final t = DateTime(monday.year, monday.month, monday.day + w * 7 + r);
        if (t.isAfter(today)) continue;
        final box = RRect.fromRectAndRadius(Rect.fromLTWH(left + w * s + 1.5, r * s + 1.5, s - 3, s - 3), const Radius.circular(5));
        canvas.drawRRect(box, Paint()..color = heat((km[dayKey(t)] ?? 0) / top));
        if (t == pick) {
          canvas.drawRRect(
              box,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2
                ..color = C.text);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_CalPainter o) => true;
}

/// Driving minutes by weekday and hour.
class HourHeat extends StatelessWidget {
  final List<List<double>> use;
  const HourHeat(this.use, {super.key});
  @override
  Widget build(BuildContext context) {
    final b = busiest(use);
    const names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    if (b == null) return Text('Not enough trips yet to see a pattern.', style: tSmall);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Driven most on ${names[b.day]} from ${two(b.hour)}:00 to ${two((b.hour + 1) % 24)}:00', style: tBody.copyWith(fontWeight: FontWeight.w600)),
      const SizedBox(height: 10),
      SizedBox(height: 7 * 20, width: double.infinity, child: CustomPaint(painter: _HourPainter(use, b.minutes))),
      Padding(
        padding: const EdgeInsets.only(left: 30, top: 4),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (final h in ['0', '6', '12', '18', '24']) Text(h, style: tSmall)]),
      ),
    ]);
  }
}

class _HourPainter extends CustomPainter {
  final List<List<double>> use;
  final double top;
  _HourPainter(this.use, this.top);
  @override
  void paint(Canvas canvas, Size size) {
    const left = 30.0;
    final w = (size.width - left) / 24, h = size.height / 7;
    for (var d = 0; d < 7; d++) {
      final p = TextPainter(
          text: TextSpan(text: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d], style: tSmall.copyWith(fontSize: 11)),
          textDirection: TextDirection.ltr)
        ..layout();
      p.paint(canvas, Offset(0, h * d + (h - p.height) / 2));
      p.dispose();
      for (var k = 0; k < 24; k++) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left + k * w + 1, d * h + 1, w - 2, h - 2), const Radius.circular(3)),
            Paint()..color = heat(use[d][k] / top));
      }
    }
  }

  @override
  bool shouldRepaint(_HourPainter o) => o.use != use;
}

/// Parts of a whole in one bar, each with its name and number below: never colour alone.
class SplitBar extends StatelessWidget {
  final List<({String label, double value, Color color, String text})> parts;
  const SplitBar(this.parts, {super.key});
  @override
  Widget build(BuildContext context) {
    final sum = parts.fold<double>(0, (a, p) => a + p.value);
    final show = parts.where((p) => p.value > 0).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 26,
          child: Row(children: [
            for (final (i, p) in show.indexed)
              Expanded(
                flex: math.max(1, (p.value / math.max(sum, 1e-9) * 1000).round()),
                child: Container(margin: EdgeInsets.only(right: i == show.length - 1 ? 0 : 2), color: p.color),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      for (final p in parts)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: p.color, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 8),
            Expanded(child: Text(p.label, style: tBody.copyWith(color: C.muted))),
            Text(p.text, style: numStyle(15)),
            SizedBox(width: 48, child: Text(sum <= 0 ? '' : '${f0(p.value / sum * 100)}%', textAlign: TextAlign.right, style: tSmall)),
          ]),
        ),
    ]);
  }
}

/// The battery from above: every cell as a bar, its height is its voltage among the others.
class CellTower extends StatelessWidget {
  final List<double> volts;
  final Set<int> weak;
  const CellTower(this.volts, {super.key, this.weak = const {}});
  @override
  Widget build(BuildContext context) => Semantics(
        label: '${volts.length} cells from ${f3(volts.reduce(math.min))} to ${f3(volts.reduce(math.max))} volts',
        child: SizedBox(height: 150, width: double.infinity, child: CustomPaint(painter: _TowerPainter(volts, weak))),
      );
}

class _TowerPainter extends CustomPainter {
  final List<double> v;
  final Set<int> weak;
  _TowerPainter(this.v, this.weak);
  @override
  void paint(Canvas canvas, Size size) {
    final lo = v.reduce(math.min), hi = v.reduce(math.max), avg = v.reduce((a, b) => a + b) / v.length;
    // at least 20 mV over the whole height, so a balanced pack looks flat
    final span = math.max(0.020, (hi - lo) * 1.15), base = (hi + lo) / 2 - span / 2;
    const foot = 18.0;
    final area = size.height - foot, w = size.width / v.length;
    double y(double x) => area - (0.12 + 0.86 * ((x - base) / span).clamp(0.0, 1.0)) * area;
    for (var i = 0; i < v.length; i++) {
      final r = Rect.fromLTRB(i * w + 1.5, y(v[i]), (i + 1) * w - 1.5, area);
      final c = v[i] == hi && hi != lo ? const Color(0xFFC98500) : (v[i] == lo && hi != lo ? const Color(0xFF0099D6) : const Color(0xFF5AA800));
      canvas.drawRRect(
          RRect.fromRectAndCorners(r, topLeft: const Radius.circular(4), topRight: const Radius.circular(4)),
          Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c, c.withValues(alpha: 0.30)]).createShader(r));
      if (i == 0 || (i + 1) % 4 == 0) {
        final p = TextPainter(text: TextSpan(text: '${i + 1}', style: tSmall.copyWith(fontSize: 10.5)), textDirection: TextDirection.ltr)..layout();
        p.paint(canvas, Offset(i * w + (w - p.width) / 2, area + 4));
        p.dispose();
      }
    }
    final line = Paint()
      ..color = C.text.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, y(avg)), Offset(x + 3.5, y(avg)), line);
    }
  }

  @override
  bool shouldRepaint(_TowerPainter o) => o.v != v;
}
