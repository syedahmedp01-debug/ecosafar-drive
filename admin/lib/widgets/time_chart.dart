import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';

/// Colours of two lines in one chart, checked for colour-blind eyes on both looks.
const kLineA = Color(0xFF0099D6), kLineB = Color(0xFFC98500);

class ChartLine {
  final String label;
  final Color color;
  final List<List<(double, double)>> parts; // (time in ms, value); a new part after each gap
  const ChartLine(this.label, this.color, this.parts);
}

/// Values over time (or another x, with [xText]) with one axis. Times without data are shaded, never joined. Touch and slide to
/// read the values.
class TimeChart extends StatefulWidget {
  final List<ChartLine> lines;
  final List<({double from, double to, String why})> gaps;
  final String unit;
  final int decimals;
  final double height;
  final double? minY, maxY, minX, maxX;
  final String Function(double x)? xText;
  final ValueChanged<double?>? onTime;
  const TimeChart(this.lines,
      {super.key, this.gaps = const [], required this.unit, this.decimals = 1, this.height = 200, this.minY, this.maxY, this.minX, this.maxX, this.xText, this.onTime});

  @override
  State<TimeChart> createState() => _TimeChartState();
}

class _TimeChartState extends State<TimeChart> {
  double? touch; // ms

  static const _left = 42.0, _bottom = 22.0, _top = 8.0;

  void _at(double x, double w, double t0, double t1) {
    final t = t0 + ((x - _left) / math.max(1, w - _left)).clamp(0.0, 1.0) * (t1 - t0);
    setState(() => touch = t);
    widget.onTime?.call(t);
  }

  void _end() {
    setState(() => touch = null);
    widget.onTime?.call(null);
  }

  @override
  Widget build(BuildContext context) {
    final all = [for (final l in widget.lines) for (final p in l.parts) ...p];
    if (all.length < 2) {
      return SizedBox(height: 60, child: Center(child: Text('Not enough data for a curve yet', style: tSmall)));
    }
    final t0 = widget.minX ?? all.map((p) => p.$1).reduce(math.min);
    final t1 = widget.maxX ?? math.max(t0 + 60000, all.map((p) => p.$1).reduce(math.max));
    final xText = widget.xText ?? (x) => hm(DateTime.fromMillisecondsSinceEpoch(x.toInt()));
    var lo = widget.minY ?? all.map((p) => p.$2).reduce(math.min), hi = widget.maxY ?? all.map((p) => p.$2).reduce(math.max);
    final pad = math.max((hi - lo) * 0.08, widget.decimals >= 3 ? 0.005 : 0.5);
    if (widget.minY == null) lo -= pad;
    if (widget.maxY == null) hi += pad;
    final t = touch;
    final gap = t == null ? null : widget.gaps.where((g) => t >= g.from && t <= g.to).firstOrNull;
    final read = [
      if (t != null && gap == null)
        for (final l in widget.lines)
          if (_near(l, t) case final p?) (l, p)
    ];
    final when = read.isEmpty ? t : read.first.$2.$1;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 20,
        child: t == null
            ? (widget.lines.length > 1
                ? Row(children: [
                    for (final l in widget.lines) Padding(padding: const EdgeInsets.only(right: 14), child: _key(l.color, l.label)),
                  ])
                : Text('${widget.lines.first.label} (${widget.unit})', style: tSmall))
            : Row(children: [
                Text(xText(when!), style: tSmall.copyWith(color: C.text, fontWeight: FontWeight.w600)),
                const SizedBox(width: 10),
                if (gap != null) Flexible(child: Text('No data${gap.why.isEmpty ? '' : ': ${gap.why}'}', style: tSmall, overflow: TextOverflow.ellipsis)),
                for (final (l, p) in read)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: _key(l.color, '${p.$2.toStringAsFixed(widget.decimals)} ${widget.unit}'),
                  ),
              ]),
      ),
      const SizedBox(height: 4),
      LayoutBuilder(
        builder: (context, c) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _at(d.localPosition.dx, c.maxWidth, t0, t1),
          onTapUp: (_) => _end(),
          onHorizontalDragStart: (d) => _at(d.localPosition.dx, c.maxWidth, t0, t1),
          onHorizontalDragUpdate: (d) => _at(d.localPosition.dx, c.maxWidth, t0, t1),
          onHorizontalDragEnd: (_) => _end(),
          onHorizontalDragCancel: _end,
          child: Semantics(
            label: '${widget.lines.map((l) => l.label).join(' and ')}: from ${all.first.$2.toStringAsFixed(widget.decimals)} '
                'to ${all.last.$2.toStringAsFixed(widget.decimals)} ${widget.unit}',
            child: SizedBox(
              height: widget.height,
              width: c.maxWidth,
              child: Stack(children: [
                Positioned.fill(
                    child: RepaintBoundary(
                        child: CustomPaint(painter: _ChartPainter(widget.lines, widget.gaps, t0, t1, lo, hi, widget.decimals, xText)))),
                if (t != null)
                  Positioned(
                    left: _left + ((when ?? t) - t0) / (t1 - t0) * (c.maxWidth - _left),
                    top: _top,
                    bottom: _bottom,
                    child: Container(width: 1, color: C.muted),
                  ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _key(Color c, String s) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(s, style: tSmall.copyWith(color: C.text)),
      ]);

  static (double, double)? _near(ChartLine l, double t) {
    (double, double)? best;
    for (final part in l.parts) {
      for (final p in part) {
        if (best == null || (p.$1 - t).abs() < (best.$1 - t).abs()) best = p;
      }
    }
    return best;
  }
}

class _ChartPainter extends CustomPainter {
  final List<ChartLine> lines;
  final List<({double from, double to, String why})> gaps;
  final double t0, t1, lo, hi;
  final int decimals;
  final String Function(double) xText;
  _ChartPainter(this.lines, this.gaps, this.t0, this.t1, this.lo, this.hi, this.decimals, this.xText);

  @override
  void paint(Canvas canvas, Size size) {
    final area = Rect.fromLTRB(_TimeChartState._left, _TimeChartState._top, size.width, size.height - _TimeChartState._bottom);
    double x(double t) => area.left + (t - t0) / (t1 - t0) * area.width;
    double y(double v) => area.bottom - (v - lo) / (hi - lo) * area.height;
    void text(String s, Offset at, {bool right = false, bool centre = false}) {
      final p = TextPainter(
          text: TextSpan(text: s, style: TextStyle(fontFamily: kFont, color: C.muted, fontSize: 10.5)), textDirection: TextDirection.ltr)
        ..layout();
      final dx = right ? at.dx - p.width : (centre ? (at.dx - p.width / 2).clamp(area.left, size.width - p.width) : at.dx);
      p.paint(canvas, Offset(dx.toDouble(), at.dy));
    }

    final step = _nice((hi - lo) / 4);
    final grid = Paint()
      ..color = C.line
      ..strokeWidth = 1;
    for (var v = (lo / step).ceil() * step; v <= hi + step * 1e-6; v += step) {
      canvas.drawLine(Offset(area.left, y(v)), Offset(area.right, y(v)), grid);
      text(v.toStringAsFixed(step >= 1 ? 0 : (step >= 0.1 ? 1 : math.max(2, decimals))), Offset(area.left - 6, y(v) - 7), right: true);
    }
    for (var i = 0; i <= 3; i++) {
      final t = t0 + (t1 - t0) * i / 3;
      text(xText(t), Offset(x(t), area.bottom + 6), centre: true);
    }
    canvas.save();
    canvas.clipRect(area);
    for (final g in gaps) {
      final r = Rect.fromLTRB(x(g.from), area.top, math.max(x(g.to), x(g.from) + 2), area.bottom);
      canvas.drawRect(r, Paint()..color = C.muted.withValues(alpha: 0.12));
    }
    for (final l in lines) {
      final line = Paint()
        ..color = l.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      for (final part in l.parts) {
        if (part.length == 1) {
          canvas.drawCircle(Offset(x(part[0].$1), y(part[0].$2)), 2.5, Paint()..color = l.color);
          continue;
        }
        final path = Path()..moveTo(x(part[0].$1), y(part[0].$2));
        for (final p in part.skip(1)) {
          path.lineTo(x(p.$1), y(p.$2));
        }
        if (lines.length == 1) {
          final fill = Path.from(path)
            ..lineTo(x(part.last.$1), area.bottom)
            ..lineTo(x(part.first.$1), area.bottom)
            ..close();
          canvas.drawPath(fill, Paint()..color = l.color.withValues(alpha: 0.10));
        }
        canvas.drawPath(path, line);
      }
    }
    canvas.restore();
  }

  static double _nice(double x) {
    final p = math.pow(10, (math.log(x) / math.ln10).floor()).toDouble(), f = x / p;
    return (f <= 1 ? 1 : (f <= 2 ? 2 : (f <= 5 ? 5 : 10))) * p;
  }

  @override
  bool shouldRepaint(_ChartPainter o) => o.lines != lines || o.gaps != gaps || o.t0 != t0 || o.t1 != t1 || o.lo != lo || o.hi != hi;
}
