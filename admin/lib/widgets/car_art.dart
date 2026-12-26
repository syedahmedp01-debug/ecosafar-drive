import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../api.dart';
import '../core/theme.dart';

enum CarMode { off, parked, on, driving, charging }

CarMode carMode(Car c, [LivePos? p]) {
  final m = p?.mode ?? (c.online ? c.mode : '');
  return switch (m) {
    'Driving' => CarMode.driving,
    'Charging' => CarMode.charging,
    'Car on' => CarMode.on,
    'Car off' || '' => CarMode.off,
    _ => CarMode.parked,
  };
}

/// The car from the side with its battery showing through the floor. It moves only while the car
/// drives or charges, and only this picture is painted again then, never the page.
class CarArt extends StatefulWidget {
  final CarMode mode;
  final double? soc;
  final double speed;
  final double height;

  /// Off for the small pictures in lists: nothing moves there.
  final bool animate;
  const CarArt({super.key, required this.mode, this.soc, this.speed = 0, this.height = 190, this.animate = true});

  @override
  State<CarArt> createState() => _CarArtState();
}

class _CarArtState extends State<CarArt> with SingleTickerProviderStateMixin {
  final _clock = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(_frame);
  double _road = 0; // how far the road has moved, so a speed change does not make it jump
  Duration _last = Duration.zero;

  bool get _moving => widget.animate && (widget.mode == CarMode.driving || widget.mode == CarMode.charging);

  void _frame(Duration e) {
    final dt = (e - _last).inMicroseconds / 1e6;
    if (dt < 0.03) return; // 30 pictures a second are enough
    _last = e;
    _road += math.min(dt, 0.1) * math.min(widget.speed, 90) * 5;
    _clock.value += math.min(dt, 0.1);
  }

  void _sync() {
    if (_moving && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!_moving && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(CarArt old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: (widget.soc ?? 0) / 100),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, soc, _) =>
                CustomPaint(painter: _CarPainter(_clock, () => _road, widget.mode, soc.clamp(0, 1), small: widget.height < 100)),
          ),
        ),
      );
}

class _CarPainter extends CustomPainter {
  final ValueNotifier<double> clock;
  final double Function() road;
  final CarMode mode;
  final double soc;
  final bool small;
  _CarPainter(this.clock, this.road, this.mode, this.soc, {required this.small}) : super(repaint: clock);

  static const _wheels = [0.187, 0.803];
  static const _cells = 24;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final driving = mode == CarMode.driving, charging = mode == CarMode.charging, off = mode == CarMode.off;
    final w = math.min(size.width * (small ? 0.98 : 0.84), (size.height - (small ? 4 : 34)) / 0.43);
    final h = w * 0.415;
    final x0 = (size.width - w) / 2;
    final ground = size.height - (small ? 3 : 26);
    final r = w * 0.078;
    // y: 0 at the ground, 1 at the roof
    Offset p(double x, double y) => Offset(x0 + x * w, ground - y * h);
    final light = switch (mode) { CarMode.driving => C.blue, CarMode.charging => C.green, CarMode.on => C.teal, _ => const Color(0xFF9FB4C2) };

    if (!small) {
      // a pool of light behind the car
      final glow = Rect.fromCenter(center: p(0.5, 0.55), width: w * 1.25, height: h * 2.1);
      canvas.drawOval(
          glow,
          Paint()
            ..shader = RadialGradient(colors: [light.withValues(alpha: off ? 0.07 : 0.20), light.withValues(alpha: 0)]).createShader(glow));
      // floor
      canvas.drawRect(
          Rect.fromLTWH(0, ground, size.width, 1.2),
          Paint()
            ..shader = LinearGradient(colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: 0.22),
              Colors.white.withValues(alpha: 0),
            ]).createShader(Rect.fromLTWH(0, ground, size.width, 1)));
      if (driving) {
        const gap = 64.0;
        final s = road() % gap;
        for (var x = -gap; x < size.width + gap; x += gap) {
          final a = Offset(x - s, ground + 13);
          final fade = (1 - ((a.dx - size.width / 2).abs() / (size.width / 2))).clamp(0.0, 1.0);
          canvas.drawLine(
              a,
              a + const Offset(30, 0),
              Paint()
                ..color = Colors.white.withValues(alpha: 0.28 * fade)
                ..strokeWidth = 2.4
                ..strokeCap = StrokeCap.round);
        }
      }
    }
    // shadow
    canvas.drawOval(
        Rect.fromCenter(center: Offset(x0 + w / 2, ground + 1), width: w * 0.93, height: w * 0.035),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.75)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.012));

    if (charging) _cable(canvas, p, t, w, h, size);

    // ---- body: the Mehran's short nose, upright cabin and straight tail
    Path at(List<List<double>> pts) {
      final m = Path()..moveTo(p(pts[0][0], pts[0][1]).dx, p(pts[0][0], pts[0][1]).dy);
      for (final q in pts.skip(1)) {
        if (q.length == 2) {
          final a = p(q[0], q[1]);
          m.lineTo(a.dx, a.dy);
        } else {
          final a = p(q[0], q[1]), b = p(q[2], q[3]);
          m.quadraticBezierTo(a.dx, a.dy, b.dx, b.dy);
        }
      }
      return m..close();
    }

    final shell = at([
      [0.022, 0.20],
      [0.008, 0.22, 0.008, 0.30],
      [0.012, 0.50],
      [0.016, 0.585, 0.030, 0.615], // tail
      [0.085, 0.905],
      [0.100, 0.975, 0.150, 0.985], // hatch into the roof
      [0.330, 1.012, 0.500, 0.985],
      [0.560, 0.972, 0.592, 0.925], // roof into the windscreen
      [0.712, 0.655],
      [0.860, 0.615], // bonnet
      [0.955, 0.585, 0.975, 0.500],
      [0.992, 0.420, 0.992, 0.280],
      [0.990, 0.190, 0.965, 0.185],
      [0.500, 0.178],
    ]);
    var arches = Path();
    for (final x in _wheels) {
      arches = Path.combine(PathOperation.union, arches,
          Path()..addOval(Rect.fromCircle(center: Offset(x0 + x * w, ground - r), radius: r * 1.20)));
    }
    final body = Path.combine(PathOperation.difference, shell, arches);
    final box = Rect.fromPoints(p(0, 0.15), p(1, 1.01));
    // under the arches it is dark
    canvas.save();
    canvas.clipPath(shell);
    canvas.drawPath(arches, Paint()..color = const Color(0xFF020304));
    canvas.restore();
    canvas.drawPath(
        body,
        Paint()
          ..shader = ui.Gradient.linear(box.topCenter, box.bottomCenter, off
              ? const [Color(0xFF7E8C96), Color(0xFF55626B), Color(0xFF2C363D), Color(0xFF161C21)]
              : const [Color(0xFFF7FBFD), Color(0xFFC9D6DE), Color(0xFF72838F), Color(0xFF27323A)], const [0, 0.42, 0.68, 1]));
    canvas.save();
    canvas.clipPath(body);
    // shoulder line: light above, shade below
    final shoulder = Rect.fromPoints(p(0, 0.60), p(1, 0.47));
    canvas.drawRect(
        shoulder,
        Paint()
          ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
            Colors.white.withValues(alpha: off ? 0.10 : 0.55),
            Colors.white.withValues(alpha: 0),
          ]).createShader(shoulder));
    final crease = Paint()
      ..color = Colors.black.withValues(alpha: 0.22)
      ..strokeWidth = w * 0.0035;
    canvas.drawLine(p(0.02, 0.485), p(0.97, 0.475), crease);
    // sill in the brand's colours
    final sill = Rect.fromPoints(p(0.24, 0.205), p(0.75, 0.165));
    canvas.drawRect(sill, Paint()..shader = LinearGradient(colors: [C.blue.withValues(alpha: off ? 0.3 : 1), C.green.withValues(alpha: off ? 0.3 : 1)]).createShader(sill));
    canvas.restore();

    // ---- glass
    final glass = Path.combine(
        PathOperation.union,
        Path.combine(PathOperation.union, at([
          [0.082, 0.655],
          [0.128, 0.900],
          [0.136, 0.925, 0.160, 0.928],
          [0.205, 0.932],
          [0.205, 0.655],
        ]), at([
          [0.222, 0.655],
          [0.222, 0.933],
          [0.402, 0.935],
          [0.402, 0.655],
        ])),
        at([
          [0.422, 0.655],
          [0.422, 0.935],
          [0.520, 0.925],
          [0.552, 0.920, 0.568, 0.890],
          [0.672, 0.655],
        ]));
    final gb = glass.getBounds();
    canvas.drawPath(
        glass,
        Paint()
          ..shader = ui.Gradient.linear(gb.topLeft, gb.bottomRight,
              [Color.lerp(const Color(0xFF33424D), light, off ? 0 : 0.28)!, const Color(0xFF0B1116), const Color(0xFF05080A)], const [0, 0.55, 1]));
    canvas.save();
    canvas.clipPath(glass);
    final shine = Paint()
      ..color = Colors.white.withValues(alpha: off ? 0.05 : 0.13)
      ..strokeWidth = w * 0.028;
    canvas.drawLine(p(0.25, 0.60), p(0.34, 0.98), shine);
    canvas.drawLine(p(0.46, 0.60), p(0.55, 0.98), shine);
    canvas.restore();

    // ---- doors, handles, mirror
    final seam = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.7, w * 0.0026)
      ..color = Colors.black.withValues(alpha: 0.45);
    canvas.drawPath(
        Path()
          ..moveTo(p(0.412, 0.95).dx, p(0.412, 0.95).dy)
          ..lineTo(p(0.412, 0.215).dx, p(0.412, 0.215).dy),
        seam);
    canvas.drawLine(p(0.683, 0.63), p(0.676, 0.26), seam);
    canvas.drawPath(
        Path()
          ..moveTo(p(0.213, 0.93).dx, p(0.213, 0.93).dy)
          ..lineTo(p(0.213, 0.56).dx, p(0.213, 0.56).dy)
          ..quadraticBezierTo(p(0.236, 0.44).dx, p(0.236, 0.44).dy, p(0.285, 0.36).dx, p(0.285, 0.36).dy),
        seam);
    for (final x in [0.365, 0.625]) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: p(x, 0.545), width: w * 0.040, height: h * 0.026), const Radius.circular(3)),
          Paint()..color = Colors.black.withValues(alpha: 0.55));
    }
    canvas.drawPath(
        at([
          [0.655, 0.655],
          [0.652, 0.745, 0.672, 0.748],
          [0.700, 0.745, 0.700, 0.700],
          [0.698, 0.655],
        ]),
        Paint()..color = off ? const Color(0xFF39444C) : const Color(0xFF55646F));

    // ---- bumpers and lights
    canvas.save();
    canvas.clipPath(body);
    final dark = Paint()..color = const Color(0xFF12181D);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromPoints(p(0.905, 0.325), p(0.998, 0.215)), Radius.circular(w * 0.010)), dark);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromPoints(p(0.002, 0.335), p(0.075, 0.225)), Radius.circular(w * 0.010)), dark);
    final on = mode == CarMode.driving || mode == CarMode.on || charging;
    final lamp = RRect.fromRectAndRadius(Rect.fromPoints(p(0.925, 0.515), p(0.982, 0.385)), Radius.circular(w * 0.008));
    canvas.drawRRect(lamp, Paint()..color = on ? const Color(0xFFFDFBEF) : const Color(0xFF8FA0AB));
    final tail = RRect.fromRectAndRadius(Rect.fromPoints(p(0.012, 0.560), p(0.040, 0.370)), Radius.circular(w * 0.006));
    canvas.drawRRect(tail, Paint()..color = on ? const Color(0xFFFF3B46) : const Color(0xFF7A2A30));
    canvas.restore();
    if (on && !small) {
      canvas.drawRRect(
          tail,
          Paint()
            ..color = const Color(0xAAFF3B46)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.018));
      if (driving) {
        final beam = Path()
          ..moveTo(lamp.right, lamp.top)
          ..lineTo(lamp.right + w * 0.34, lamp.top - h * 0.03)
          ..lineTo(lamp.right + w * 0.34, ground)
          ..lineTo(lamp.right, lamp.bottom)
          ..close();
        canvas.drawPath(beam, Paint()..shader = LinearGradient(colors: [const Color(0xFFFDFBEF).withValues(alpha: 0.34), const Color(0x00FDFBEF)]).createShader(beam.getBounds()));
      }
    }
    // thin light along the roof
    canvas.drawPath(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.8, w * 0.003)
          ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
            Colors.white.withValues(alpha: off ? 0.35 : 0.95),
            light.withValues(alpha: off ? 0.12 : 0.55),
          ]).createShader(box));

    _battery(canvas, p, t, w, h, off, charging, driving);

    // ---- wheels
    final turn = driving ? road() / 14 : 0.3;
    for (final x in _wheels) {
      final c = Offset(x0 + x * w, ground - r);
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFF0B0E11));
      canvas.drawCircle(
          c,
          r * 0.96,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = r * 0.07
            ..color = const Color(0xFF2A333A));
      canvas.drawCircle(
          c,
          r * 0.68,
          Paint()
            ..shader = RadialGradient(colors: off ? const [Color(0xFF56636C), Color(0xFF2B343A)] : const [Color(0xFFDDE6EC), Color(0xFF7C8C97)])
                .createShader(Rect.fromCircle(center: c, radius: r * 0.68)));
      for (var k = 0; k < 7; k++) {
        final a = turn + k * 2 * math.pi / 7;
        canvas.drawLine(
            c + Offset(math.cos(a), math.sin(a)) * r * 0.24,
            c + Offset(math.cos(a), math.sin(a)) * r * 0.60,
            Paint()
              ..color = const Color(0xFF171D22)
              ..strokeWidth = r * 0.15
              ..strokeCap = StrokeCap.round);
      }
      canvas.drawCircle(c, r * 0.15, Paint()..color = off ? const Color(0xFF39444C) : light);
    }
  }

  /// 24 cells in the floor, lit up to the charge. While driving, energy runs to the front wheels.
  void _battery(Canvas canvas, Offset Function(double, double) p, double t, double w, double h, bool off, bool charging, bool driving) {
    final area = Rect.fromPoints(p(0.292, 0.425), p(0.700, 0.245));
    canvas.drawRRect(RRect.fromRectAndRadius(area, Radius.circular(w * 0.012)), Paint()..color = const Color(0xF0070B0E));
    canvas.drawRRect(
        RRect.fromRectAndRadius(area, Radius.circular(w * 0.012)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.white.withValues(alpha: 0.22));
    final col = soc <= 0.2 ? C.danger : (soc <= 0.35 ? C.warn : C.green);
    final pad = area.height * 0.20, step = (area.width - pad * 2) / _cells;
    final lit = soc * _cells;
    for (var i = 0; i < _cells; i++) {
      final k = (lit - i).clamp(0.0, 1.0);
      var a = 0.13 + 0.80 * k;
      if (off) a *= 0.75;
      if (charging && i <= lit) {
        final wave = (t * 13) % (_cells + 6) - i;
        if (wave > 0 && wave < 5) a = math.min(1, a + 0.35 * (1 - wave / 5));
        if (i == lit.floor()) a = 0.45 + 0.45 * math.sin(t * 5).abs();
      }
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(area.left + pad + i * step + step * 0.14, area.top + pad, step * 0.72, area.height - pad * 2), Radius.circular(step * 0.2)),
          Paint()..color = (k > 0 || a > 0.3 ? col : Colors.white).withValues(alpha: a.clamp(0.0, 1.0)));
    }
    if (!off && !small) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTRB(area.left, area.top, area.left + area.width * soc, area.bottom), Radius.circular(w * 0.012)),
          Paint()
            ..color = col.withValues(alpha: 0.28)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.022));
    }
    if (driving && !small) {
      final a = Offset(area.right + 3, area.center.dy), b = p(0.790, 0.255);
      for (var i = 0; i < 4; i++) {
        final f = (t * 1.5 + i / 4) % 1;
        canvas.drawCircle(Offset.lerp(a, b, f)!, w * 0.0062, Paint()..color = C.blue.withValues(alpha: math.sin(f * math.pi)));
      }
    }
  }

  void _cable(Canvas canvas, Offset Function(double, double) p, double t, double w, double h, Size size) {
    if (small) return;
    final b = p(0.016, 0.47);
    final a = Offset(math.max(0, b.dx - w * 0.16), b.dy - h * 0.62);
    final c1 = Offset(a.dx + w * 0.01, p(0, 0.02).dy), c2 = Offset(b.dx - w * 0.10, b.dy + h * 0.12);
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, b.dx, b.dy);
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.013
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF26313A));
    final m = path.computeMetrics().first;
    for (var i = 0; i < 6; i++) {
      final f = (t * 0.45 + i / 6) % 1;
      final q = m.getTangentForOffset(m.length * f)!.position;
      canvas.drawCircle(q, w * 0.0075, Paint()..color = C.green);
      canvas.drawCircle(q, w * 0.017, Paint()..color = C.green.withValues(alpha: 0.25));
    }
    canvas.drawCircle(b, w * 0.016, Paint()..color = C.green);
  }

  @override
  bool shouldRepaint(_CarPainter o) => o.mode != mode || o.soc != soc || o.small != small;
}
