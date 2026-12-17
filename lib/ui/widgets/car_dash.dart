import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import 'kit.dart';

/// What the car is doing, for the live dashboard.
enum CarDashMode { off, parked, on, driving, charging }

/// The customer's live car dashboard: an animated car (wheels turn and the road moves while
/// driving, energy flows in while charging, the battery glows with its charge), with a
/// speedometer and a power meter like a real car's instrument panel. Only paints, never
/// rebuilds, on each frame, and stands still (no animation) while the car is off.
class CarDash extends StatefulWidget {
  final CarDashMode mode;
  final int? soc;
  final double speedKmh;

  /// Battery power in kW: positive = into the battery (charging, regen), negative = to the motor.
  final double powerKw;
  final double? rangeKm, fullRangeKm;
  final String title, caption;
  const CarDash({
    super.key,
    required this.mode,
    required this.soc,
    required this.speedKmh,
    required this.powerKw,
    required this.title,
    this.caption = '',
    this.rangeKm,
    this.fullRangeKm,
  });

  static Color colorOf(CarDashMode m) => switch (m) {
        CarDashMode.driving => C.blue,
        CarDashMode.charging => C.green,
        CarDashMode.on => C.teal,
        CarDashMode.parked => C.muted,
        CarDashMode.off => C.faint,
      };

  static String labelOf(CarDashMode m) => switch (m) {
        CarDashMode.driving => 'DRIVING',
        CarDashMode.charging => 'CHARGING',
        CarDashMode.on => 'CAR ON',
        CarDashMode.parked => 'PARKED',
        CarDashMode.off => 'CAR OFF',
      };

  @override
  State<CarDash> createState() => _CarDashState();
}

class _CarDashState extends State<CarDash> with SingleTickerProviderStateMixin {
  final _clock = ValueNotifier<double>(0);
  late final Ticker _ticker;
  double _base = 0; // seconds already shown before the ticker was last started
  Duration _painted = const Duration(seconds: -1);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_frame);
    _sync();
  }

  /// 30 frames a second while driving or charging, 15 while standing: smooth, but easy on
  /// cheap phones' batteries.
  void _frame(Duration e) {
    final busy = widget.mode == CarDashMode.driving || widget.mode == CarDashMode.charging;
    if ((e - _painted).inMicroseconds < (busy ? 33000 : 66000)) return;
    _painted = e;
    _clock.value = _base + e.inMicroseconds / 1e6;
  }

  @override
  void didUpdateWidget(CarDash old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final animate = widget.mode != CarDashMode.off;
    if (animate && !_ticker.isActive) {
      _base = _clock.value;
      _painted = const Duration(seconds: -1);
      _ticker.start();
    } else if (!animate && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final col = CarDash.colorOf(w.mode);
    final soc = w.soc;
    final charging = w.mode == CarDashMode.charging;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: C.dark
              ? const [Color(0xE6132430), Color(0xE60C1821)]
              : const [Color(0xF2FFFFFF), Color(0xE6EAF4F8)],
        ),
        border: Border.all(color: col.withValues(alpha: w.mode == CarDashMode.off ? 0.18 : 0.45)),
        boxShadow: [
          ...C.glassShadow,
          if (w.mode != CarDashMode.off) BoxShadow(color: col.withValues(alpha: C.dark ? 0.16 : 0.12), blurRadius: 28, spreadRadius: -6),
        ],
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
          child: Row(children: [
            _Dot(col, live: w.mode != CarDashMode.off),
            const SizedBox(width: 8),
            Text(CarDash.labelOf(w.mode), style: tLabel.copyWith(color: col, letterSpacing: 2)),
            const Spacer(),
            Flexible(child: Text(w.title, style: tSmall, overflow: TextOverflow.ellipsis)),
          ]),
        ),
        RepaintBoundary(
          child: SizedBox(
            height: 196,
            width: double.infinity,
            child: CustomPaint(
              painter: _CarPainter(_clock, w.mode, soc, w.speedKmh, w.powerKw),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(soc == null ? '—' : '$soc', style: numStyle(52, weight: FontWeight.w700, color: _socColor(soc))),
            Padding(
              padding: const EdgeInsets.only(bottom: 9, left: 3),
              child: Text('%', style: numStyle(20, color: C.muted)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(w.rangeKm == null ? 'Range —' : 'Range ${f0(w.rangeKm!)} km',
                      style: tBody.copyWith(fontWeight: FontWeight.w600, color: C.text)),
                  if (w.fullRangeKm != null) Text('Full ≈ ${f0(w.fullRangeKm!)} km', style: tSmall),
                ]),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Row(children: [
            Expanded(
              child: _AnimatedGauge(
                value: w.speedKmh.clamp(0, 140).toDouble(),
                min: 0,
                max: 120,
                zero: 0,
                color: C.blue,
                label: 'km/h',
                text: f0(w.speedKmh),
                dim: w.mode == CarDashMode.off,
              ),
            ),
            Expanded(
              child: charging
                  ? _AnimatedGauge(
                      value: w.powerKw.clamp(0, 12).toDouble(),
                      min: 0,
                      max: 12,
                      zero: 0,
                      color: C.green,
                      label: 'kW charging',
                      text: f1(w.powerKw.abs()),
                    )
                  : _AnimatedGauge(
                      // to the motor on the right, regenerating (into the battery) on the left
                      value: (-w.powerKw).clamp(-20, 60).toDouble(),
                      min: -20,
                      max: 60,
                      zero: 0,
                      color: w.powerKw > 0.2 ? C.green : C.warn,
                      label: w.powerKw > 0.2 ? 'kW regen' : 'kW power',
                      text: f1(w.powerKw.abs()),
                      dim: w.mode == CarDashMode.off,
                    ),
            ),
          ]),
        ),
        if (w.caption.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
            child: Row(children: [
              Icon(Icons.info_outline, size: 14, color: C.faint),
              const SizedBox(width: 6),
              Expanded(child: Text(w.caption, style: tSmall)),
            ]),
          )
        else
          const SizedBox(height: 10),
      ]),
    );
  }
}

Color _socColor(int? soc) {
  if (soc == null) return C.muted;
  if (soc <= 15) return C.danger;
  if (soc <= 35) return C.warn;
  return C.green;
}

class _Dot extends StatelessWidget {
  final Color c;
  final bool live;
  const _Dot(this.c, {required this.live});

  @override
  Widget build(BuildContext context) => Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          boxShadow: [if (live) BoxShadow(color: c.withValues(alpha: 0.7), blurRadius: 8)],
        ),
      );
}

/// The car scene. Coordinates are in "car units": the car is 1.0 long, its body bottom at 0.
class _CarPainter extends CustomPainter {
  final ValueNotifier<double> clock;
  final CarDashMode mode;
  final int? soc;
  final double speed, powerKw;
  _CarPainter(this.clock, this.mode, this.soc, this.speed, this.powerKw) : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final col = CarDash.colorOf(mode);
    final off = mode == CarDashMode.off;
    final driving = mode == CarDashMode.driving;
    final charging = mode == CarDashMode.charging;
    final roadY = size.height - 30;
    final carW = math.min(size.width * 0.66, 300.0);
    final carH = carW * 0.34;
    final x0 = (size.width - carW) / 2 + (charging ? carW * 0.06 : 0);
    final wheelR = carH * 0.2;
    final bodyBottom = roadY - wheelR * 0.95;
    Offset p(double x, double y) => Offset(x0 + x * carW, bodyBottom - y * carH);

    // ---- road with lane marks (they run backwards while driving)
    final dk = C.dark;
    final road = Paint()
      ..color = dk ? const Color(0xFF1C2E38) : const Color(0xFFC9D6DE)
      ..strokeWidth = 2;
    canvas.drawLine(Offset(0, roadY + 1), Offset(size.width, roadY + 1), road);
    final lane = Paint()
      ..color = dk ? const Color(0xFF2A4250) : const Color(0xFFB7C7D1)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    const gap = 46.0;
    final shift = driving ? (t * math.min(speed, 80) * 7) % gap : 0.0;
    for (var x = -gap; x < size.width + gap; x += gap) {
      canvas.drawLine(Offset(x - shift, roadY + 14), Offset(x - shift + 20, roadY + 14), lane);
    }

    // ---- glow under the car
    if (!off) {
      final pulse = 0.55 + 0.45 * math.sin(t * (charging ? 3.0 : 2.0));
      final glow = Paint()
        ..color = col.withValues(alpha: 0.28 + 0.22 * pulse)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
      canvas.drawOval(Rect.fromCenter(center: Offset(x0 + carW / 2, roadY), width: carW * 1.05, height: 22), glow);
    }

    // ---- speed streaks behind the car
    if (driving && speed > 4) {
      final k = (math.min(speed, 90) / 90).clamp(0.2, 1.0);
      for (var i = 0; i < 4; i++) {
        final y = bodyBottom - carH * (0.18 + i * 0.17);
        final len = carW * (0.18 + 0.12 * ((i * 37) % 5) / 5) * k;
        final ph = ((t * 1.6 + i * 0.27) % 1.0);
        final xEnd = x0 - 6 - ph * carW * 0.25;
        final s = Paint()
          ..shader = LinearGradient(colors: [col.withValues(alpha: 0), col.withValues(alpha: 0.55 * (1 - ph))])
              .createShader(Rect.fromLTWH(xEnd - len, y - 1, len, 2))
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(xEnd - len, y), Offset(xEnd, y), s);
      }
    }

    // ---- charging cable from a charger post into the car's rear, energy flowing in
    if (charging) {
      final post = Rect.fromLTWH(x0 - carW * 0.2, roadY - carH * 0.95, carW * 0.07, carH * 0.95);
      canvas.drawRRect(RRect.fromRectAndRadius(post, const Radius.circular(5)), Paint()..color = dk ? const Color(0xFF1F3542) : const Color(0xFF9DB0BB));
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(post.left + 3, post.top + 6, post.width - 6, 8), const Radius.circular(3)),
          Paint()..color = C.green.withValues(alpha: 0.7));
      final a = Offset(post.right, post.top + carH * 0.35);
      final b = p(0.005, 0.5);
      final c1 = Offset(a.dx + carW * 0.06, roadY - 4);
      final c2 = Offset(b.dx - carW * 0.08, b.dy + carH * 0.5);
      final cable = Path()
        ..moveTo(a.dx, a.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, b.dx, b.dy);
      canvas.drawPath(
          cable,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..color = dk ? const Color(0xFF263E4B) : const Color(0xFF7F95A1));
      for (var i = 0; i < 5; i++) {
        final f = (t * 0.55 + i / 5) % 1.0;
        final q = _cubic(a, c1, c2, b, f);
        canvas.drawCircle(
            q,
            3.2,
            Paint()
              ..color = C.green.withValues(alpha: 0.95)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
      }
    }

    // ---- body: a small three-box car (Suzuki Mehran) with wheel arches, door and window lines
    Offset q(double x, double y) => p(x, y);
    final shell = Path()
      ..moveTo(q(0.015, 0.06).dx, q(0.015, 0.06).dy)
      ..lineTo(q(0.0, 0.40).dx, q(0.0, 0.40).dy)
      ..quadraticBezierTo(q(0.0, 0.53).dx, q(0.0, 0.53).dy, q(0.05, 0.56).dx, q(0.05, 0.56).dy)
      // short boot
      ..lineTo(q(0.16, 0.60).dx, q(0.16, 0.60).dy)
      // rear screen, slightly sloped
      ..quadraticBezierTo(q(0.19, 0.63).dx, q(0.19, 0.63).dy, q(0.21, 0.72).dx, q(0.21, 0.72).dy)
      ..lineTo(q(0.25, 0.95).dx, q(0.25, 0.95).dy)
      ..quadraticBezierTo(q(0.26, 1.0).dx, q(0.26, 1.0).dy, q(0.31, 1.0).dx, q(0.31, 1.0).dy)
      // roof
      ..lineTo(q(0.60, 1.0).dx, q(0.60, 1.0).dy)
      ..quadraticBezierTo(q(0.645, 1.0).dx, q(0.645, 1.0).dy, q(0.665, 0.95).dx, q(0.665, 0.95).dy)
      // windscreen
      ..lineTo(q(0.765, 0.63).dx, q(0.765, 0.63).dy)
      // bonnet
      ..quadraticBezierTo(q(0.78, 0.60).dx, q(0.78, 0.60).dy, q(0.83, 0.59).dx, q(0.83, 0.59).dy)
      ..lineTo(q(0.965, 0.55).dx, q(0.965, 0.55).dy)
      ..quadraticBezierTo(q(1.0, 0.54).dx, q(1.0, 0.54).dy, q(1.0, 0.44).dx, q(1.0, 0.44).dy)
      ..lineTo(q(0.99, 0.06).dx, q(0.99, 0.06).dy)
      ..close();
    // wheel arches cut out of the body
    final arches = Path();
    for (final wx in [0.205, 0.80]) {
      arches.addOval(Rect.fromCircle(center: Offset(x0 + wx * carW, roadY - wheelR), radius: wheelR * 1.28));
    }
    final body = Path.combine(PathOperation.difference, shell, arches);
    final bodyRect = Rect.fromPoints(p(0, 0), p(1, 1));
    // paint: white pearl in the light look, deep slate in the dark look
    final paint = off
        ? (dk ? const [Color(0xFF223440), Color(0xFF16242D)] : const [Color(0xFFE9EFF3), Color(0xFFCCD8DF)])
        : (dk ? const [Color(0xFF34576A), Color(0xFF1A2E3A)] : const [Color(0xFFFFFFFF), Color(0xFFD5E1E8)]);
    canvas.drawPath(
        body,
        Paint()
          ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: paint)
              .createShader(bodyRect));
    // soft reflection along the upper body
    canvas.save();
    canvas.clipPath(body);
    canvas.drawRect(
        Rect.fromLTRB(p(0, 0).dx, p(0, 0.62).dy, p(1, 0).dx, p(0, 0.50).dy),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white.withValues(alpha: dk ? 0.10 : 0.75), Colors.white.withValues(alpha: 0)],
          ).createShader(Rect.fromLTRB(p(0, 0).dx, p(0, 0.62).dy, p(1, 0).dx, p(0, 0.50).dy)));
    // brand stripe along the side
    final stripe = Rect.fromLTRB(p(0.02, 0).dx, p(0, 0.47).dy, p(0.985, 0).dx, p(0, 0.43).dy);
    canvas.drawRect(
        stripe,
        Paint()
          ..shader = LinearGradient(colors: [C.blue.withValues(alpha: off ? 0.25 : 0.9), C.green.withValues(alpha: off ? 0.25 : 0.9)])
              .createShader(stripe));
    canvas.restore();
    if (!off) {
      canvas.drawPath(
          body,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..color = col.withValues(alpha: dk ? 0.22 : 0.16)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    }
    canvas.drawPath(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = off ? (dk ? const Color(0xFF2E4350) : const Color(0xFFB4C3CC)) : col.withValues(alpha: dk ? 0.85 : 0.7));

    // ---- windows (rear and front, with the pillar between) and the door line
    final glass = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: off
            ? (dk ? const [Color(0xFF16242C), Color(0xFF101B21)] : const [Color(0xFFB8C8D1), Color(0xFF93A9B5)])
            : (dk
                ? [col.withValues(alpha: 0.35), const Color(0xFF0C171D)]
                : [const Color(0xFFBFE6F5), const Color(0xFF3F6577)]),
      ).createShader(bodyRect);
    final rearWin = Path()
      ..moveTo(q(0.235, 0.66).dx, q(0.235, 0.66).dy)
      ..lineTo(q(0.27, 0.93).dx, q(0.27, 0.93).dy)
      ..lineTo(q(0.44, 0.93).dx, q(0.44, 0.93).dy)
      ..lineTo(q(0.44, 0.66).dx, q(0.44, 0.66).dy)
      ..close();
    final frontWin = Path()
      ..moveTo(q(0.47, 0.66).dx, q(0.47, 0.66).dy)
      ..lineTo(q(0.47, 0.93).dx, q(0.47, 0.93).dy)
      ..lineTo(q(0.62, 0.93).dx, q(0.62, 0.93).dy)
      ..lineTo(q(0.725, 0.66).dx, q(0.725, 0.66).dy)
      ..close();
    canvas.drawPath(rearWin, glass);
    canvas.drawPath(frontWin, glass);
    // a light streak across the glass
    final streak = Paint()
      ..color = Colors.white.withValues(alpha: dk ? 0.10 : 0.45)
      ..strokeWidth = carH * 0.05
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipPath(Path.combine(PathOperation.union, rearWin, frontWin));
    canvas.drawLine(q(0.30, 0.66), q(0.40, 0.95), streak);
    canvas.drawLine(q(0.52, 0.66), q(0.62, 0.95), streak);
    canvas.restore();
    final trim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = dk ? const Color(0x553C5A6A) : const Color(0x55607986);
    // door line and handle
    canvas.drawLine(q(0.455, 0.62), q(0.455, 0.14), trim);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: q(0.52, 0.55), width: carW * 0.04, height: carH * 0.035), const Radius.circular(2)),
        Paint()..color = dk ? const Color(0xFF4E6B7A) : const Color(0xFF9AAEB9));
    // side mirror
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: q(0.745, 0.66), width: carW * 0.035, height: carH * 0.08), const Radius.circular(3)),
        Paint()..color = dk ? const Color(0xFF2B4554) : const Color(0xFFC3D2DA));
    // bumpers
    final bumper = Paint()..color = dk ? const Color(0xFF0F1B22) : const Color(0xFF55707E);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(q(0.94, 0).dx, q(0, 0.22).dy, q(1.005, 0).dx, q(0, 0.10).dy), const Radius.circular(3)), bumper);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(q(0.005, 0).dx, q(0, 0.22).dy, q(0.07, 0).dx, q(0, 0.10).dy), const Radius.circular(3)), bumper);

    // ---- lights: headlight (front), tail light (rear)
    final lightsOn = !off && mode != CarDashMode.parked;
    final head = Rect.fromCenter(center: p(0.975, 0.36), width: carW * 0.035, height: carH * 0.12);
    canvas.drawRRect(RRect.fromRectAndRadius(head, const Radius.circular(3)),
        Paint()..color = lightsOn ? const Color(0xFFFFF6D6) : (dk ? const Color(0xFF3A4E58) : const Color(0xFFB4C3CC)));
    if (lightsOn && driving) {
      final beam = Path()
        ..moveTo(head.right, head.top)
        ..lineTo(head.right + carW * 0.32, head.top - carH * 0.12)
        ..lineTo(head.right + carW * 0.32, head.bottom + carH * 0.30)
        ..lineTo(head.right, head.bottom)
        ..close();
      canvas.drawPath(
          beam,
          Paint()
            ..shader = LinearGradient(colors: [const Color(0x66E8F6FF), const Color(0x00E8F6FF)])
                .createShader(Rect.fromLTWH(head.right, head.top - carH * 0.12, carW * 0.32, carH * 0.5)));
    }
    final tail = Rect.fromCenter(center: p(0.012, 0.36), width: carW * 0.025, height: carH * 0.14);
    canvas.drawRRect(RRect.fromRectAndRadius(tail, const Radius.circular(3)),
        Paint()..color = lightsOn ? const Color(0xFFFF4D57) : (dk ? const Color(0xFF4A2F33) : const Color(0xFFD9A1A4)));
    if (lightsOn) {
      canvas.drawCircle(
          tail.center,
          carH * 0.1,
          Paint()
            ..color = const Color(0x55FF4D57)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    }

    // ---- the battery inside the car: fills with the charge, glows while charging
    final cap = Rect.fromLTRB(p(0.31, 0).dx, p(0, 0.38).dy, p(0.69, 0).dx, p(0, 0.18).dy);
    final capR = RRect.fromRectAndRadius(cap, Radius.circular(cap.height / 2));
    canvas.drawRRect(capR, Paint()..color = dk ? const Color(0xFF0A1419) : const Color(0xFFE6EEF2));
    final frac = ((soc ?? 0) / 100).clamp(0.0, 1.0);
    final sc = _socColor(soc);
    if (frac > 0) {
      final fill = RRect.fromRectAndRadius(
          Rect.fromLTWH(cap.left + 2, cap.top + 2, (cap.width - 4) * frac, cap.height - 4), Radius.circular(cap.height / 2));
      final shimmer = charging ? (t * 0.8) % 1.0 : 0.0;
      canvas.drawRRect(
          fill,
          Paint()
            ..shader = LinearGradient(
              colors: [sc.withValues(alpha: off ? 0.45 : 0.75), sc.withValues(alpha: off ? 0.55 : 1.0)],
            ).createShader(fill.outerRect));
      if (charging) {
        // a bright band running along the filled part
        final bx = fill.left + fill.width * shimmer;
        canvas.save();
        canvas.clipRRect(fill);
        canvas.drawRect(
            Rect.fromLTWH(bx - 16, fill.top, 32, fill.height),
            Paint()
              ..shader = const LinearGradient(colors: [Color(0x00FFFFFF), Color(0x88FFFFFF), Color(0x00FFFFFF)])
                  .createShader(Rect.fromLTWH(bx - 16, fill.top, 32, fill.height)));
        canvas.restore();
      }
      if (!off) {
        canvas.drawRRect(
            fill,
            Paint()
              ..color = sc.withValues(alpha: 0.35)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
      }
    }
    canvas.drawRRect(
        capR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = dk ? const Color(0xFF34505E) : const Color(0xFFB0C1CA));
    if (charging) _bolt(canvas, Offset(cap.center.dx, cap.center.dy), cap.height * 0.8);

    // ---- wheels (they turn with the speed)
    final ang = driving ? t * (math.min(speed, 35) * 0.45) : 0.0;
    for (final wx in [0.205, 0.80]) {
      final c = Offset(x0 + wx * carW, roadY - wheelR);
      canvas.drawCircle(c, wheelR * 1.16, Paint()..color = dk ? const Color(0xFF071015) : const Color(0xFF2A3A43)); // arch shadow
      canvas.drawCircle(c, wheelR, Paint()..color = const Color(0xFF151F25)); // tyre
      canvas.drawCircle(
          c,
          wheelR,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = wheelR * 0.28
            ..color = const Color(0xFF222F36));
      // alloy rim
      canvas.drawCircle(
          c,
          wheelR * 0.66,
          Paint()
            ..shader = RadialGradient(colors: off ? const [Color(0xFF5B6E78), Color(0xFF34444D)] : const [Color(0xFFE3ECF1), Color(0xFF8FA4AF)])
                .createShader(Rect.fromCircle(center: c, radius: wheelR * 0.66)));
      final rim = Paint()
        ..color = off ? const Color(0xFF27343B) : const Color(0xFF4F6571)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      for (var k = 0; k < 5; k++) {
        final a = ang + k * 2 * math.pi / 5;
        canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * wheelR * 0.18,
            c + Offset(math.cos(a), math.sin(a)) * wheelR * 0.62, rim);
      }
      canvas.drawCircle(c, wheelR * 0.2, Paint()..color = off ? const Color(0xFF3A4E58) : col.withValues(alpha: 0.9));
    }

    // ---- car off: a quiet "z z"
    if (off) {
      final tp = TextPainter(
        text: TextSpan(text: 'z z', style: TextStyle(fontFamily: kFont, fontSize: 15, color: C.faint.withValues(alpha: 0.8))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p(0.66, 1.12) - Offset(0, tp.height));
      tp.dispose();
    }
  }

  static Offset _cubic(Offset a, Offset b, Offset c, Offset d, double t) {
    final u = 1 - t;
    return a * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + d * (t * t * t);
  }

  void _bolt(Canvas canvas, Offset c, double h) {
    final w = h * 0.55;
    final path = Path()
      ..moveTo(c.dx + w * 0.10, c.dy - h * 0.5)
      ..lineTo(c.dx - w * 0.45, c.dy + h * 0.08)
      ..lineTo(c.dx - w * 0.02, c.dy + h * 0.08)
      ..lineTo(c.dx - w * 0.12, c.dy + h * 0.5)
      ..lineTo(c.dx + w * 0.45, c.dy - h * 0.1)
      ..lineTo(c.dx + w * 0.02, c.dy - h * 0.1)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFF062010));
  }

  @override
  bool shouldRepaint(_CarPainter o) =>
      o.mode != mode || o.soc != soc || o.speed != speed || o.powerKw != powerKw || o.clock != clock;
}

/// A round gauge like a car's: the needle moves smoothly to the new value.
class _AnimatedGauge extends StatelessWidget {
  final double value, min, max, zero;
  final Color color;
  final String label, text;
  final bool dim;
  const _AnimatedGauge({
    required this.value,
    required this.min,
    required this.max,
    required this.zero,
    required this.color,
    required this.label,
    required this.text,
    this.dim = false,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => AspectRatio(
        aspectRatio: 1.35,
        child: CustomPaint(
          painter: _GaugePainter(v, min, max, zero, dim ? C.faint : color),
          child: Align(
            alignment: const Alignment(0, 0.35),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(text, style: numStyle(26, weight: FontWeight.w700, color: dim ? C.faint : C.text)),
              Text(label, style: tSmall.copyWith(fontSize: 11)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double v, min, max, zero;
  final Color color;
  _GaugePainter(this.v, this.min, this.max, this.zero, this.color);

  static const _start = math.pi * 0.80; // 144°
  static const _sweep = math.pi * 1.40; // 252°

  double _ang(double x) => _start + _sweep * ((x - min) / (max - min)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width / 2, size.height / 1.55) - 8;
    final c = Offset(size.width / 2, r + 10);
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(
        rect,
        _start,
        _sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..strokeCap = StrokeCap.round
          ..color = C.dark ? const Color(0xFF16262F) : const Color(0xFFDDE7ED));
    // ticks
    final tick = Paint()
      ..strokeWidth = 1.4
      ..color = C.dark ? const Color(0xFF34505E) : const Color(0xFFA9BAC4);
    for (var i = 0; i <= 12; i++) {
      final a = _start + _sweep * i / 12;
      final o = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + o * (r - 13), c + o * (r - (i % 3 == 0 ? 21 : 17)), tick);
    }
    // value arc from zero to the value, with a glow
    final a0 = _ang(zero), a1 = _ang(v);
    final sweep = a1 - a0;
    if (sweep.abs() > 0.001) {
      canvas.drawArc(
          rect,
          a0,
          sweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 9
            ..strokeCap = StrokeCap.round
            ..color = color.withValues(alpha: 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
      canvas.drawArc(
          rect,
          a0,
          sweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 9
            ..strokeCap = StrokeCap.round
            ..color = color);
    }
    // needle
    final o = Offset(math.cos(a1), math.sin(a1));
    canvas.drawLine(
        c + o * (r * 0.22),
        c + o * (r - 6),
        Paint()
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..color = C.dark ? Colors.white.withValues(alpha: 0.9) : const Color(0xFF1C3442));
    canvas.drawCircle(c, 4, Paint()..color = C.dark ? Colors.white.withValues(alpha: 0.9) : const Color(0xFF1C3442));
  }

  @override
  bool shouldRepaint(_GaugePainter o) => o.v != v || o.color != color || o.min != min || o.max != max;
}

/// A small coloured label for the car's state (used on Home).
class CarStatePill extends StatelessWidget {
  final CarDashMode mode;
  const CarStatePill(this.mode, {super.key});

  @override
  Widget build(BuildContext context) => Pill(
        switch (mode) {
          CarDashMode.driving => 'Driving',
          CarDashMode.charging => 'Charging',
          CarDashMode.on => 'Car on',
          CarDashMode.parked => 'Parked',
          CarDashMode.off => 'Car off',
        },
        color: CarDash.colorOf(mode),
        icon: mode == CarDashMode.off ? Icons.power_settings_new : Icons.electric_car,
      );
}
