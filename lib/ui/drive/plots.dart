// Charts of the driver app: drawn directly, light for slow phones, with a finger read-out and
// honest gaps (a line is never drawn across a time without data).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/format.dart';
import 'design.dart';

class Serie {
  final String name;
  final Color color;
  final List<double> x, y; // x rising
  final Set<int> breaks; // a new piece starts at these indexes
  final bool fill, dashed;
  final double width;

  /// Colour of each piece of the line by its value (speed bands); [color] is then only the legend's.
  final Color Function(double y)? tint;
  Serie(this.name, this.color, this.x, this.y,
      {this.breaks = const {}, this.fill = false, this.dashed = false, this.width = 2, this.tint});

  /// Index of the point nearest to [at], or null when none is near ([reach] in x units).
  int? near(double at, double reach) {
    if (x.isEmpty) return null;
    var lo = 0, hi = x.length;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (x[m] < at) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    var i = lo;
    if (i == x.length || (i > 0 && (at - x[i - 1]) < (x[i] - at))) i--;
    return (x[i] - at).abs() <= reach ? i : null;
  }
}

/// A part of the x axis that is marked (no data, night …).
class Band {
  final double from, to;
  final String label;
  final Color? color;
  final bool hatch;
  const Band(this.from, this.to, {this.label = '', this.color, this.hatch = true});
}

/// A horizontal line with a name (average, limit).
class RefLine {
  final double y;
  final String label;
  final Color? color;
  const RefLine(this.y, this.label, [this.color]);
}

class Mark {
  final double x, y;
  final Color color;
  final String label;
  const Mark(this.x, this.y, this.color, [this.label = '']);
}

double niceStep(double span, int want) {
  if (!(span > 0)) return 1;
  final raw = span / math.max(1, want), p = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final f = raw / p;
  return (f < 1.5 ? 1 : (f < 3.5 ? 2 : (f < 7.5 ? 5 : 10))) * p;
}

/// Line chart. Put a finger on it to read the values at that point; [cursor] links several charts.
class Plot extends StatefulWidget {
  final List<Serie> series;
  final double height;
  final double? minY, maxY, minX, maxX;
  final String Function(double) fy, fx;
  final String Function(double)? readX;

  /// x is milliseconds since 1970: ticks fall on full hours and minutes.
  final bool clock;
  final List<Band> bands;
  final List<RefLine> refs;
  final List<Mark> marks;
  final ValueNotifier<double?>? cursor;

  /// Shown instead of the values while no finger is on the chart.
  final String? idle;
  final bool zero; // the axis includes 0
  final bool xAxis;
  const Plot(
      {super.key,
      required this.series,
      this.height = 170,
      this.minY,
      this.maxY,
      this.minX,
      this.maxX,
      this.fy = f0,
      this.fx = f0,
      this.readX,
      this.clock = false,
      this.bands = const [],
      this.refs = const [],
      this.marks = const [],
      this.cursor,
      this.idle,
      this.zero = false,
      this.xAxis = true});

  @override
  State<Plot> createState() => _PlotState();
}

class _PlotState extends State<Plot> {
  late final ValueNotifier<double?> _own = ValueNotifier(null);
  ValueNotifier<double?> get cur => widget.cursor ?? _own;

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final has = w.series.where((s) => s.x.length > 1).toList();
    if (has.isEmpty) return const Blank(Icons.show_chart, 'Not enough readings yet.');
    final g = _Geo.of(w, has);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ValueListenableBuilder<double?>(
        valueListenable: cur,
        builder: (context, at, _) => _ReadOut(w, has, g, at),
      ),
      const SizedBox(height: 8),
      LayoutBuilder(builder: (context, box) {
        final size = Size(box.maxWidth, w.height);
        final plot = g.area(size, w.xAxis);
        void set(Offset p) => cur.value = g.toX((p.dx - plot.left).clamp(0, plot.width), plot);
        return Semantics(
          label: 'Chart: ${has.map((s) => s.name).join(', ')}',
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new, (r) => r.onTapDown = (d) => set(d.localPosition)),
              HorizontalDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
                  HorizontalDragGestureRecognizer.new,
                  (r) => r
                    ..onStart = ((d) => set(d.localPosition))
                    ..onUpdate = ((d) => set(d.localPosition))),
            },
            child: SizedBox(
              height: w.height,
              child: Stack(children: [
                Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _PlotPainter(w, has, g, C.dark)))),
                Positioned.fill(child: CustomPaint(painter: _CursorPainter(cur, has, g, w.xAxis))),
              ]),
            ),
          ),
        );
      }),
    ]);
  }
}

/// Ranges and pixel positions of a chart.
class _Geo {
  final double x0, x1, y0, y1, stepY, left;
  _Geo(this.x0, this.x1, this.y0, this.y1, this.stepY, this.left);

  static _Geo of(Plot w, List<Serie> s) {
    var x0 = double.infinity, x1 = -double.infinity, y0 = double.infinity, y1 = -double.infinity;
    for (final z in s) {
      x0 = math.min(x0, z.x.first);
      x1 = math.max(x1, z.x.last);
      for (final v in z.y) {
        if (!v.isFinite) continue;
        if (v < y0) y0 = v;
        if (v > y1) y1 = v;
      }
    }
    for (final r in w.refs) {
      y0 = math.min(y0, r.y);
      y1 = math.max(y1, r.y);
    }
    if (!y0.isFinite) {
      y0 = 0;
      y1 = 1;
    }
    if (w.zero) {
      y0 = math.min(0, y0);
      y1 = math.max(0, y1);
    }
    final pad = (y1 - y0) * 0.08;
    y0 = w.minY ?? (w.zero && y0 == 0 ? 0 : y0 - pad);
    y1 = w.maxY ?? (w.zero && y1 == 0 ? 0 : y1 + pad);
    if (y1 - y0 < 1e-9) {
      y0 -= 0.5;
      y1 += 0.5;
    }
    final step = niceStep(y1 - y0, w.height < 130 ? 2 : 4);
    var chars = 0;
    for (var v = (y0 / step).ceil() * step; v <= y1 + step * 1e-6; v += step) {
      chars = math.max(chars, w.fy(v).length);
    }
    x0 = w.minX ?? x0;
    x1 = w.maxX ?? x1;
    if (x1 <= x0) x1 = x0 + 1;
    return _Geo(x0, x1, y0, y1, step, math.max(22, chars * 6.2 + 8));
  }

  Rect area(Size s, bool axis) => Rect.fromLTRB(left, 6, s.width - 2, s.height - (axis ? 20 : 4));
  double px(double x, Rect a) => a.left + (x - x0) / (x1 - x0) * a.width;
  double py(double y, Rect a) => a.bottom - (y - y0) / (y1 - y0) * a.height;
  double toX(double dx, Rect a) => x0 + dx / a.width * (x1 - x0);
  double get reach => (x1 - x0) / 60;
}

String _clockRead(double ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms.round());
  return dateTimeLabel(t);
}

class _ReadOut extends StatelessWidget {
  final Plot w;
  final List<Serie> s;
  final _Geo g;
  final double? at;
  const _ReadOut(this.w, this.s, this.g, this.at);

  @override
  Widget build(BuildContext context) {
    final a = at != null && at! >= g.x0 && at! <= g.x1 ? at : null;
    final many = s.length > 1;
    String val(Serie z) {
      if (a == null) return '';
      final i = z.near(a, g.reach);
      return i == null ? '—' : w.fy(z.y[i]);
    }

    return SizedBox(
      height: 20,
      child: Row(children: [
        if (a != null) ...[
          Text(w.readX != null ? w.readX!(a) : (w.clock ? _clockRead(a) : w.fx(a)), style: dSub.copyWith(color: C.muted)),
          const SizedBox(width: 12),
        ] else if (w.idle != null) ...[
          Flexible(child: Text(w.idle!, style: dSub, maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 12),
        ],
        if (many || a != null)
          for (final z in s)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (many) ...[Container(width: 12, height: 3, color: z.color), const SizedBox(width: 5), Text(z.name, style: dTiny.copyWith(fontSize: 12.5))],
                if (many && a != null) const SizedBox(width: 5),
                if (a != null) Text(val(z), style: dNum(14.5)),
              ]),
            ),
      ]),
    );
  }
}

void _text(Canvas c, String s, Offset at, TextStyle st, {double ax = 0, double ay = 0, double maxWidth = 200, double? clampL, double? clampR}) {
  final p = TextPainter(text: TextSpan(text: s, style: st), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')..layout(maxWidth: maxWidth);
  var x = at.dx - p.width * ax;
  if (clampR != null) x = math.min(x, clampR - p.width);
  if (clampL != null) x = math.max(x, clampL);
  p.paint(c, Offset(x, at.dy - p.height * ay));
  p.dispose();
}

Size _measure(String s, TextStyle st) {
  final p = TextPainter(text: TextSpan(text: s, style: st), textDirection: TextDirection.ltr, maxLines: 1)..layout();
  final z = p.size;
  p.dispose();
  return z;
}

void _hatch(Canvas c, Rect r, Color col) {
  c.save();
  c.clipRect(r);
  c.drawRect(r, Paint()..color = col.withValues(alpha: 0.10));
  final p = Paint()
    ..color = col.withValues(alpha: 0.35)
    ..strokeWidth = 1;
  for (var x = r.left - r.height; x < r.right; x += 7) {
    c.drawLine(Offset(x, r.bottom), Offset(x + r.height, r.top), p);
  }
  c.restore();
}

class _PlotPainter extends CustomPainter {
  final Plot w;
  final List<Serie> s;
  final _Geo g;
  final bool dark;
  _PlotPainter(this.w, this.s, this.g, this.dark);

  @override
  void paint(Canvas canvas, Size size) {
    final a = g.area(size, w.xAxis);
    final axis = dTiny.copyWith(fontSize: 11);
    // bands behind everything
    for (final b in w.bands) {
      final r = Rect.fromLTRB(g.px(math.max(b.from, g.x0), a), a.top, g.px(math.min(b.to, g.x1), a), a.bottom);
      if (r.width <= 0) continue;
      final col = b.color ?? C.muted;
      final rr = r.width < 2 ? Rect.fromLTWH(r.left, r.top, 2, r.height) : r;
      b.hatch ? _hatch(canvas, rr, col) : canvas.drawRect(rr, Paint()..color = col.withValues(alpha: 0.12));
      if (b.label.isNotEmpty && r.width > 46) {
        final st = dTiny.copyWith(fontSize: 11, color: C.text), z = _measure(b.label, st);
        if (z.width + 10 <= r.width) {
          canvas.drawRRect(
              RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(r.center.dx, a.center.dy), width: z.width + 10, height: z.height + 6), const Radius.circular(5)),
              Paint()..color = Hue.panel.withValues(alpha: 0.92));
          _text(canvas, b.label, Offset(r.center.dx, a.center.dy), st, ax: 0.5, ay: 0.5);
        }
      }
    }
    // grid and y labels
    final grid = Paint()
      ..color = Hue.rim
      ..strokeWidth = 1;
    for (var v = (g.y0 / g.stepY).ceil() * g.stepY; v <= g.y1 + g.stepY * 1e-6; v += g.stepY) {
      final y = g.py(v, a);
      canvas.drawLine(Offset(a.left, y), Offset(a.right, y), v.abs() < g.stepY * 1e-6 && g.y0 < 0 ? (Paint()..color = C.faint) : grid);
      _text(canvas, w.fy(v.abs() < 1e-9 ? 0 : v), Offset(a.left - 6, y), axis, ax: 1, ay: 0.5);
    }
    if (w.xAxis) _xLabels(canvas, a, axis);
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(a.left - 1, a.top - 4, a.right + 2, a.bottom + 2));
    for (final z in s) {
      _line(canvas, z, a);
    }
    for (final r in w.refs) {
      final y = g.py(r.y, a), p = Paint()..color = (r.color ?? C.muted)..strokeWidth = 1.2;
      for (var x = a.left; x < a.right; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, a.right), y), p);
      }
    }
    canvas.restore();
    for (final r in w.refs) {
      if (r.label.isEmpty) continue;
      final y = g.py(r.y, a);
      final low = y < a.top + 18, st = dTiny.copyWith(color: C.text);
      final size = _measure(r.label, st);
      final box = Rect.fromLTWH(a.right - size.width - 8, low ? y + 3 : y - 3 - size.height - 2, size.width + 8, size.height + 2);
      canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(4)), Paint()..color = Hue.panel.withValues(alpha: 0.86));
      _text(canvas, r.label, Offset(a.right - 4, box.top + 1), st, ax: 1, ay: 0);
    }
    for (final m in w.marks) {
      final o = Offset(g.px(m.x, a), g.py(m.y, a));
      canvas.drawCircle(o, 6, Paint()..color = Hue.panel);
      canvas.drawCircle(o, 4.2, Paint()..color = m.color);
      if (m.label.isNotEmpty) {
        final up = o.dy > a.top + 24;
        _text(canvas, m.label, Offset(o.dx, o.dy + (up ? -9 : 9)), dTiny.copyWith(color: C.text, fontWeight: FontWeight.w600),
            ax: 0.5, ay: up ? 1 : 0, clampL: a.left, clampR: a.right);
      }
    }
  }

  void _xLabels(Canvas canvas, Rect a, TextStyle st) {
    final span = g.x1 - g.x0;
    final want = (a.width / 74).floor().clamp(2, 7);
    if (w.clock) {
      const steps = [1, 2, 5, 10, 15, 30, 60, 120, 180, 360, 720, 1440, 2880, 7200, 14400, 43200];
      final step = steps.firstWhere((m) => span / 60000 / m <= want, orElse: () => 86400) * 60000.0;
      final off = DateTime.fromMillisecondsSinceEpoch(g.x0.round()).timeZoneOffset.inMilliseconds;
      for (var t = ((g.x0 + off) / step).ceil() * step - off; t <= g.x1; t += step) {
        final d = DateTime.fromMillisecondsSinceEpoch(t.round());
        final day = d.hour == 0 && d.minute == 0;
        _text(canvas, day || step >= 86400000 ? dayLabel(d) : hm(d), Offset(g.px(t, a), a.bottom + 5), st, ax: 0.5, clampL: a.left - 14, clampR: a.right + 2);
      }
      return;
    }
    final step = niceStep(span, want);
    for (var v = (g.x0 / step).ceil() * step; v <= g.x1 + step * 1e-6; v += step) {
      _text(canvas, w.fx(v.abs() < 1e-9 ? 0 : v), Offset(g.px(v, a), a.bottom + 5), st, ax: 0.5, clampL: a.left - 14, clampR: a.right + 2);
    }
  }

  /// The points of a line, thinned to two per pixel (lowest and highest stay in).
  List<List<Offset>> _pieces(Serie z, Rect a) {
    final out = <List<Offset>>[];
    var cur = <Offset>[];
    final thin = z.x.length > a.width * 3;
    var col = -1;
    Offset? lo, hi;
    void flush() {
      if (lo == null) return;
      if (lo!.dx <= hi!.dx) {
        cur.add(lo!);
        if (hi != lo) cur.add(hi!);
      } else {
        cur
          ..add(hi!)
          ..add(lo!);
      }
      lo = hi = null;
    }

    for (var i = 0; i < z.x.length; i++) {
      if (z.breaks.contains(i) || !z.y[i].isFinite) {
        flush();
        if (cur.isNotEmpty) out.add(cur);
        cur = [];
        col = -1;
        if (!z.y[i].isFinite) continue;
      }
      final p = Offset(g.px(z.x[i], a), g.py(z.y[i], a));
      if (!thin) {
        cur.add(p);
        continue;
      }
      final c = p.dx.floor();
      if (c != col) {
        flush();
        col = c;
      }
      if (lo == null || p.dy > lo!.dy) lo = p;
      if (hi == null || p.dy < hi!.dy) hi = p;
    }
    flush();
    if (cur.isNotEmpty) out.add(cur);
    return out;
  }

  void _line(Canvas canvas, Serie z, Rect a) {
    final base = g.py(g.y0 <= 0 && g.y1 >= 0 ? 0 : g.y0, a);
    for (final pts in _pieces(z, a)) {
      if (pts.length == 1) {
        canvas.drawCircle(pts.first, z.width, Paint()..color = z.color);
        continue;
      }
      if (z.fill) {
        final f = Path()..moveTo(pts.first.dx, base);
        for (final p in pts) {
          f.lineTo(p.dx, p.dy);
        }
        f
          ..lineTo(pts.last.dx, base)
          ..close();
        canvas.drawPath(f, Paint()..color = z.color.withValues(alpha: dark ? 0.20 : 0.13));
      }
      final p = Paint()
        ..color = z.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = z.width
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      if (z.tint != null) {
        // pieces of one colour are drawn together
        var from = 0;
        Color at(int i) => z.tint!((g.y1 - g.y0) * (a.bottom - (pts[i].dy + pts[i + 1].dy) / 2) / a.height + g.y0);
        var c = at(0);
        for (var i = 1; i < pts.length; i++) {
          final n = i < pts.length - 1 ? at(i) : null;
          if (n == c) continue;
          canvas.drawPoints(ui.PointMode.polygon, pts.sublist(from, i + 1), p..color = c);
          from = i;
          if (n != null) c = n;
        }
        continue;
      }
      if (z.dashed) {
        final path = Path()..addPolygon(pts, false);
        for (final m in path.computeMetrics()) {
          for (var d = 0.0; d < m.length; d += 9) {
            canvas.drawPath(m.extractPath(d, d + 5), p);
          }
        }
        continue;
      }
      canvas.drawPath(Path()..addPolygon(pts, false), p);
    }
  }

  @override
  bool shouldRepaint(_PlotPainter o) => o.w != w || o.dark != dark;
}

class _CursorPainter extends CustomPainter {
  final ValueNotifier<double?> cur;
  final List<Serie> s;
  final _Geo g;
  final bool axis;
  _CursorPainter(this.cur, this.s, this.g, this.axis) : super(repaint: cur);

  @override
  void paint(Canvas canvas, Size size) {
    final x = cur.value;
    if (x == null || x < g.x0 || x > g.x1) return;
    final a = g.area(size, axis);
    final px = g.px(x, a);
    canvas.drawLine(Offset(px, a.top), Offset(px, a.bottom), Paint()..color = C.muted..strokeWidth = 1);
    for (final z in s) {
      final i = z.near(x, g.reach);
      if (i == null || !z.y[i].isFinite) continue;
      final o = Offset(g.px(z.x[i], a), g.py(z.y[i], a));
      canvas.drawCircle(o, 6, Paint()..color = Hue.panel);
      canvas.drawCircle(o, 4, Paint()..color = z.tint == null ? z.color : z.tint!(z.y[i]));
    }
  }

  @override
  bool shouldRepaint(_CursorPainter o) => o.g != g || o.s != s;
}

/// Bars. Tap one to read it. With [down], a second value hangs below the zero line.
class Bars extends StatefulWidget {
  final List<double> up;
  final List<double>? down;
  final List<String> labels; // under the bars (thinned when there are many)
  final List<String>? names; // read-out names; default = labels
  final String upName, downName;
  final Color color;
  final Color? downColor;
  final Color Function(int i)? tint;
  final String Function(double) fmt;
  final double height;
  final int? select; // shown first
  final RefLine? ref;
  final ValueChanged<int>? onTap;
  final String Function(int i)? read;
  const Bars(
      {super.key,
      required this.up,
      this.down,
      required this.labels,
      this.names,
      this.upName = '',
      this.downName = '',
      required this.color,
      this.downColor,
      this.tint,
      this.fmt = f0,
      this.height = 150,
      this.select,
      this.ref,
      this.onTap,
      this.read});
  @override
  State<Bars> createState() => _BarsState();
}

class _BarsState extends State<Bars> {
  late int? sel = widget.select ?? (widget.up.isEmpty ? null : widget.up.length - 1);

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final n = w.up.length;
    if (n == 0 || (w.up.every((v) => v == 0) && (w.down?.every((v) => v == 0) ?? true))) {
      return const Blank(Icons.bar_chart, 'Nothing to show for this time yet.');
    }
    final i = sel != null && sel! < n ? sel! : n - 1;
    final name = (w.names ?? w.labels)[i];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: MediaQuery.textScalerOf(context).scale(20),
        child: w.read != null
            ? Text(w.read!(i), style: dSub, maxLines: 1, overflow: TextOverflow.ellipsis)
            : Fits(Row(mainAxisSize: MainAxisSize.min, children: [
                Text(name, style: dSub),
                const SizedBox(width: 12),
                if (w.down != null) ...[Dot(w.color), const SizedBox(width: 5), Text('${w.upName} ', style: dTiny.copyWith(fontSize: 12.5))],
                Text(w.fmt(w.up[i]), style: dNum(14.5)),
                if (w.down != null) ...[
                  const SizedBox(width: 12),
                  Dot(w.downColor ?? C.muted),
                  const SizedBox(width: 5),
                  Text('${w.downName} ', style: dTiny.copyWith(fontSize: 12.5)),
                  Text(w.fmt(w.down![i]), style: dNum(14.5)),
                ],
              ])),
      ),
      const SizedBox(height: 8),
      LayoutBuilder(builder: (context, box) {
        void pick(Offset p) {
          final k = _BarsPainter.at(p.dx, box.maxWidth, n, _left(w));
          if (k != null && k != sel) setState(() => sel = k);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => pick(d.localPosition),
          onTap: w.onTap == null || sel == null ? null : () => w.onTap!(sel!),
          onHorizontalDragUpdate: (d) => pick(d.localPosition),
          child: SizedBox(height: w.height, width: box.maxWidth, child: CustomPaint(painter: _BarsPainter(w, i, _left(w), C.dark))),
        );
      }),
    ]);
  }

  static double _left(Bars w) {
    var m = 0.0;
    for (final v in w.up) {
      m = math.max(m, v);
    }
    return math.max(20, w.fmt(m).length * 6.2 + 8);
  }
}

class _BarsPainter extends CustomPainter {
  final Bars w;
  final int sel;
  final double left;
  final bool dark;
  _BarsPainter(this.w, this.sel, this.left, this.dark);

  static int? at(double x, double width, int n, double left) {
    final k = ((x - left) / (width - left) * n).floor();
    return k < 0 || k >= n ? null : k;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = w.up.length;
    // labels in whole numbers need a scale of at least 4, or every line of the axis would read "0"
    final least = w.fmt(0.25) == w.fmt(0) ? 4.0 : 0.0;
    final top = w.up.fold<double>(math.max(least, w.ref?.y ?? 0), math.max), low = (w.down ?? const <double>[]).fold<double>(0, math.max);
    final a = Rect.fromLTRB(left, 4, size.width, size.height - 20);
    final span = math.max(1e-9, top * 1.06 + low * 1.06);
    final zero = a.top + a.height * (top * 1.06 / span);
    double h(double v) => v / span * a.height;
    final step = niceStep(span, 4);
    final axis = dTiny.copyWith(fontSize: 11);
    final grid = Paint()..color = Hue.rim;
    for (var v = -(low * 1.06 / step).floor() * step; v <= top * 1.06; v += step) {
      final y = zero - h(v);
      canvas.drawLine(Offset(a.left, y), Offset(a.right, y), grid);
      _text(canvas, w.fmt(v.abs()), Offset(a.left - 6, y), axis, ax: 1, ay: 0.5);
    }
    final slot = a.width / n, bw = math.max(2.0, math.min(26.0, slot - math.max(2, slot * 0.25)));
    final every = math.max(1, (n * 30 / a.width).ceil());
    for (var i = 0; i < n; i++) {
      final x = a.left + slot * (i + 0.5);
      final on = i == sel;
      final c = w.tint?.call(i) ?? w.color;
      final r = Radius.circular(math.min(4, bw / 2));
      if (w.up[i] > 0) {
        final hh = math.max(1.5, h(w.up[i]));
        canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTWH(x - bw / 2, zero - hh, bw, hh), topLeft: r, topRight: r),
            Paint()..color = on ? c : c.withValues(alpha: 0.62));
      }
      final dn = w.down?[i] ?? 0;
      if (dn > 0) {
        final hh = math.max(1.5, h(dn)), dc = w.downColor ?? C.muted;
        canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTWH(x - bw / 2, zero + 2, bw, hh), bottomLeft: r, bottomRight: r),
            Paint()..color = on ? dc : dc.withValues(alpha: 0.62));
      }
      if ((n - 1 - i) % every == 0) {
        _text(canvas, w.labels[i], Offset(x, a.bottom + 5), on ? axis.copyWith(color: C.text, fontWeight: FontWeight.w600) : axis,
            ax: 0.5, clampL: a.left - 6, clampR: a.right);
      }
    }
    final rf = w.ref;
    if (rf != null) {
      final y = zero - h(rf.y), p = Paint()..color = rf.color ?? C.muted..strokeWidth = 1.2;
      for (var x = a.left; x < a.right; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, a.right), y), p);
      }
      _text(canvas, rf.label, Offset(a.right - 2, y - 3), dTiny.copyWith(color: C.text), ax: 1, ay: 1);
    }
  }

  @override
  bool shouldRepaint(_BarsPainter o) => true;
}

/// A table of coloured squares (cells × percent, weekday × hour). Tap one to choose it.
class HeatGrid extends StatelessWidget {
  final int rows, cols;
  final Color? Function(int r, int c) color; // null = no data
  final String Function(int r) rowName;
  final String? Function(int c) colName; // null = no label there
  final double rowHeight, left;
  final (int, int)? selected;
  final void Function(int r, int c)? onTap;
  const HeatGrid(
      {super.key,
      required this.rows,
      required this.cols,
      required this.color,
      required this.rowName,
      required this.colName,
      this.rowHeight = 14,
      this.left = 30,
      this.selected,
      this.onTap});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final h = rows * rowHeight + 18;
        void hit(Offset p) {
          final c = ((p.dx - left) / (box.maxWidth - left) * cols).floor(), r = (p.dy / rowHeight).floor();
          if (c >= 0 && c < cols && r >= 0 && r < rows) onTap?.call(r, c);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => hit(d.localPosition),
          onHorizontalDragUpdate: (d) => hit(d.localPosition),
          child: SizedBox(height: h, width: box.maxWidth, child: RepaintBoundary(child: CustomPaint(painter: _HeatPainter(this, C.dark)))),
        );
      });
}

class _HeatPainter extends CustomPainter {
  final HeatGrid w;
  final bool dark;
  _HeatPainter(this.w, this.dark);
  @override
  void paint(Canvas canvas, Size size) {
    final cw = (size.width - w.left) / w.cols, rh = w.rowHeight;
    final gap = cw > 6 ? 1.5 : 0.5;
    final axis = dTiny.copyWith(fontSize: 10.5);
    final none = Paint()..color = Hue.well;
    for (var r = 0; r < w.rows; r++) {
      _text(canvas, w.rowName(r), Offset(w.left - 6, rh * (r + 0.5)), w.selected?.$1 == r ? axis.copyWith(color: C.text, fontWeight: FontWeight.w700) : axis, ax: 1, ay: 0.5);
      for (var c = 0; c < w.cols; c++) {
        final k = w.color(r, c);
        canvas.drawRect(Rect.fromLTWH(w.left + c * cw, r * rh, cw - gap, rh - 1.5), k == null ? none : (Paint()..color = k));
      }
    }
    for (var c = 0; c < w.cols; c++) {
      final n = w.colName(c);
      if (n != null) _text(canvas, n, Offset(w.left + (c + 0.5) * cw, w.rows * rh + 4), axis, ax: 0.5, clampL: w.left - 4, clampR: size.width);
    }
    final s = w.selected;
    if (s != null) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = C.text;
      canvas.drawRect(Rect.fromLTWH(w.left + s.$2 * cw - 1, -1, cw + 1.5 - gap, w.rows * rh + 0.5), p);
    }
  }

  @override
  bool shouldRepaint(_HeatPainter o) => true;
}

/// Parts of a whole as one bar with a legend under it.
class SplitBar extends StatelessWidget {
  final List<(String, double, Color)> parts;
  final String Function(double) fmt;
  final double height;
  const SplitBar(this.parts, {super.key, required this.fmt, this.height = 22});
  @override
  Widget build(BuildContext context) {
    final show = parts.where((p) => p.$2 > 0).toList();
    final sum = show.fold<double>(0, (a, p) => a + p.$2);
    if (sum <= 0) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(
          height: height,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < show.length; i++) ...[
              if (i > 0) const SizedBox(width: 2),
              Expanded(flex: math.max(1, (show[i].$2 / sum * 1000).round()), child: ColoredBox(color: show[i].$3)),
            ],
          ]),
        ),
      ),
      const SizedBox(height: 10),
      for (final p in show)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Dot(p.$3, size: 9),
            const SizedBox(width: 9),
            Expanded(child: Text(p.$1, style: dBody.copyWith(fontSize: 14))),
            Text('${(p.$2 / sum * 100).round()}%', style: dNum(14.5)),
            SizedBox(width: 84, child: Text(fmt(p.$2), style: dSub, textAlign: TextAlign.right)),
          ]),
        ),
    ]);
  }
}

/// A small line without axes.
class Spark extends StatelessWidget {
  final List<double> v;
  final Color color;
  final double height;
  const Spark(this.v, {super.key, required this.color, this.height = 34});
  @override
  Widget build(BuildContext context) => SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: _SparkPainter(v, color)));
}

class _SparkPainter extends CustomPainter {
  final List<double> v;
  final Color color;
  _SparkPainter(this.v, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    final lo = v.reduce(math.min), hi = v.reduce(math.max), sp = math.max(1e-9, hi - lo);
    final pts = [for (var i = 0; i < v.length; i++) Offset(size.width * i / (v.length - 1), size.height - 3 - (v[i] - lo) / sp * (size.height - 6))];
    canvas.drawPath(
        Path()..addPolygon(pts, false),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round);
    canvas.drawCircle(pts.last, 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparkPainter o) => o.v != v || o.color != color;
}
