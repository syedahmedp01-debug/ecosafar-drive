// The car on Home: a converted Suzuki Mehran in front of the Margalla hills, under the sky of the
// hour, with its 24 cells visible in the floor. Everything that does not move is drawn once into
// pictures; a frame only places them and draws the wheels, the road marks and the energy flow.
// Nothing runs while nothing moves.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/clock.dart';
import 'design.dart';

enum CarState { off, on, driving, charging }

/// The colours of the sky and the land at one time of the day.
class SkyLook {
  final Color top, low, far, near, ground, road;
  final bool night; // light text
  final bool stars;
  const SkyLook(this.top, this.low, this.far, this.near, this.ground, this.road, this.night, [this.stars = false]);

  static const _light = [
    // night, dawn, day, dusk
    SkyLook(Color(0xFF0E2233), Color(0xFF2A5068), Color(0xFF1C3C50), Color(0xFF142C3B), Color(0xFF10242F), Color(0xFF1B343F), true, true),
    SkyLook(Color(0xFFBFDDEA), Color(0xFFFBE6D2), Color(0xFFB4C9CF), Color(0xFF8DAFA4), Color(0xFFDCE6DF), Color(0xFFC3D0CE), false),
    SkyLook(Color(0xFFA9DCF0), Color(0xFFF1F9FB), Color(0xFFA8CBD3), Color(0xFF7FB08E), Color(0xFFDDE9DC), Color(0xFFC2D0CB), false),
    SkyLook(Color(0xFFAFC4DE), Color(0xFFFFD9B0), Color(0xFFB59FB0), Color(0xFF7F8493), Color(0xFFE2D9D2), Color(0xFFC9C1BE), false),
  ];
  static const _dark = [
    SkyLook(Color(0xFF081420), Color(0xFF173A4C), Color(0xFF12303F), Color(0xFF0D222E), Color(0xFF0B1B25), Color(0xFF16303C), true, true),
    SkyLook(Color(0xFF10273A), Color(0xFF6B5A5F), Color(0xFF2A4051), Color(0xFF172D39), Color(0xFF0E212B), Color(0xFF1B343F), true),
    SkyLook(Color(0xFF0E3044), Color(0xFF2F6E82), Color(0xFF21505F), Color(0xFF153A3E), Color(0xFF0E252C), Color(0xFF1B3841), true),
    SkyLook(Color(0xFF10233A), Color(0xFF9A5A3C), Color(0xFF3A3547), Color(0xFF1D2733), Color(0xFF101F29), Color(0xFF1F323C), true, true),
  ];

  static SkyLook at(DateTime t) {
    final h = t.hour + t.minute / 60;
    final i = h < 5.4 || h >= 19 ? 0 : (h < 7.6 ? 1 : (h < 16.8 ? 2 : 3));
    return (C.dark ? _dark : _light)[i];
  }

  static SkyLook now() => at(clockNow());

  Color get ink => night ? const Color(0xFFF1F8FB) : const Color(0xFF0F2430);
  Color get inkSoft => night ? const Color(0xFFB9D0DB) : const Color(0xFF3D5563);
}

class CarScene extends StatefulWidget {
  final CarState state;
  final double speed; // km/h
  final double kw; // + into the battery, - to the motor
  final double? soc; // 0..100
  final List<double> cells; // V
  final int? weak;
  final SkyLook look;
  const CarScene(
      {super.key, required this.state, required this.speed, required this.kw, required this.soc, required this.look, this.cells = const [], this.weak});
  @override
  State<CarScene> createState() => _CarSceneState();
}

class _CarSceneState extends State<CarScene> with SingleTickerProviderStateMixin {
  final _frame = ValueNotifier<int>(0);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  double _t = 0, _way = 0, _speed = 0;
  _Art? _art;

  bool get _moving => widget.state == CarState.driving || widget.state == CarState.charging || _speed > 0.5;

  /// 30 pictures a second are enough for this scene and half the work of 60.
  void _tick(Duration e) {
    if (e < _last) _last = Duration.zero; // the ticker was started again
    final dt = (e - _last).inMicroseconds / 1e6;
    if (dt < 0.031) return;
    _last = e;
    final d = math.min(dt, 0.1);
    final want = widget.state == CarState.driving ? widget.speed : 0.0;
    _speed += (want - _speed) * math.min(1, d * 2.2);
    _t += d;
    _way += _speed / 3.6 * d; // metres
    _frame.value++;
    if (!_moving) _ticker.stop();
  }

  void _sync() {
    if (_moving && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.state == CarState.driving) _speed = widget.speed;
    _sync();
  }

  @override
  void didUpdateWidget(CarScene old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _art?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = math.min(3.0, MediaQuery.devicePixelRatioOf(context));
    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      final a = _art;
      if (a == null || a.size != size || a.look != widget.look || a.dpr != dpr || a.lit != (widget.state != CarState.off) || a.plug != (widget.state == CarState.charging)) {
        a?.dispose();
        _art = _Art(size, dpr, widget.look, widget.state != CarState.off, widget.state == CarState.charging);
      }
      return RepaintBoundary(child: CustomPaint(size: size, painter: _ScenePainter(this, widget, _art!)));
    });
  }
}

/// Millimetres of the real car (Suzuki Mehran: 3300 long, 1410 high, wheelbase 2175).
class _Mm {
  final double x0, ground, k;
  _Mm(this.x0, this.ground, this.k);
  Offset p(double x, double y) => Offset(x0 + x * k, ground - y * k);
  Rect r(double l, double t, double rr, double b) => Rect.fromPoints(p(l, t), p(rr, b));

  static const rearAxle = 585.0, frontAxle = 2735.0, wheelR = 262.0;

  Path body() {
    Offset q(double x, double y) => p(x, y);
    final path = Path()..moveTo(q(78, 232).dx, q(78, 232).dy);
    void l(double x, double y) => path.lineTo(q(x, y).dx, q(x, y).dy);
    void c(double a, double b, double x, double y) => path.quadraticBezierTo(q(a, b).dx, q(a, b).dy, q(x, y).dx, q(x, y).dy);
    l(48, 320);
    c(30, 440, 44, 575);
    l(66, 805);
    c(74, 878, 116, 925);
    l(335, 1292);
    c(372, 1362, 462, 1380);
    c(900, 1418, 1500, 1410);
    c(1800, 1404, 1948, 1374);
    c(2026, 1356, 2074, 1300);
    l(2432, 918);
    c(2470, 884, 2545, 872);
    l(3118, 806);
    c(3222, 790, 3244, 716);
    l(3262, 560);
    c(3290, 486, 3280, 396);
    l(3264, 306);
    c(3250, 238, 3188, 232);
    path.close();
    final arches = Path();
    for (final x in [rearAxle, frontAxle]) {
      arches.addOval(Rect.fromCircle(center: p(x, 262), radius: 326 * k));
    }
    return Path.combine(PathOperation.difference, path, arches);
  }

  Path _poly(List<(double, double)> pts) =>
      Path()..addPolygon([for (final x in pts) p(x.$1, x.$2)], true);

  Path rearGlass() => _poly([(505, 935), (618, 1262), (690, 1310), (1286, 1332), (1286, 935)]);
  Path frontGlass() => _poly([(1372, 935), (1372, 1332), (1905, 1312), (1990, 1268), (2300, 935)]);
  Path screen() => _poly([(2092, 1262), (2040, 1322), (2010, 1334), (2386, 936), (2414, 916)]);
  Path tail() => _poly([(142, 942), (344, 1284), (372, 1318), (430, 1330), (205, 942)]);
}

/// The still pictures.
class _Art {
  final Size size;
  final double dpr;
  final SkyLook look;
  final bool lit, plug;
  late final ui.Image sky, far, near, car;
  late final _Mm mm;
  late final double roadY, carW;
  late final Rect carBox;
  static const farW = 1.6, nearW = 1.9; // width of the repeating hills, in scene widths

  _Art(this.size, this.dpr, this.look, this.lit, this.plug) {
    carW = math.min(size.width * 0.80, 380);
    roadY = size.height - 34;
    mm = _Mm((size.width - carW) / 2 + (plug ? math.min(26, (size.width - carW) / 2 - 8) : 0), roadY, carW / 3300);
    carBox = Rect.fromLTRB(mm.x0 - 24, roadY - 1500 * mm.k, mm.x0 + carW + 24, roadY + 16);
    sky = _img(size, _drawSky);
    far = _img(Size(size.width * farW, size.height), (c) => _hills(c, size.width * farW, roadY - size.height * 0.20, size.height * 0.20, look.far, 5, 11, city: true));
    near = _img(Size(size.width * nearW, size.height), (c) => _hills(c, size.width * nearW, roadY - size.height * 0.055, size.height * 0.095, look.near, 23, 3, trees: true));
    car = _img(carBox.size, (c) {
      c.translate(-carBox.left, -carBox.top);
      _drawCar(c);
    });
  }

  ui.Image _img(Size s, void Function(Canvas c) draw) {
    final r = ui.PictureRecorder();
    final c = Canvas(r)..scale(dpr);
    draw(c);
    final pic = r.endRecording();
    final im = pic.toImageSync(math.max(1, (s.width * dpr).ceil()), math.max(1, (s.height * dpr).ceil()));
    pic.dispose();
    return im;
  }

  void dispose() {
    for (final i in [sky, far, near, car]) {
      i.dispose();
    }
  }

  void _drawSky(Canvas c) {
    final all = Offset.zero & size;
    c.drawRect(all, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, roadY), [look.top, look.low], const [0.0, 0.92]));
    if (look.stars) {
      final r = math.Random(7), p = Paint();
      for (var i = 0; i < 46; i++) {
        final y = r.nextDouble() * roadY * 0.55;
        p.color = Colors.white.withValues(alpha: (0.10 + r.nextDouble() * 0.38) * (1 - y / roadY));
        c.drawCircle(Offset(r.nextDouble() * size.width, y), 0.5 + r.nextDouble() * 0.7, p);
      }
    }
  }

  /// A ridge that joins itself at both ends (whole waves over the width).
  void _hills(Canvas c, double w, double base, double amp, Color col, int seed, int waves, {bool city = false, bool trees = false}) {
    final r = math.Random(seed);
    final ph = [for (var i = 0; i < 6; i++) r.nextDouble() * math.pi * 2];
    double y(double x) {
      final u = x / w * math.pi * 2;
      var v = 0.52 * math.sin(u * (waves == 11 ? 2 : 3) + ph[0]) + 0.26 * math.sin(u * 5 + ph[1]) + 0.13 * math.sin(u * waves + ph[2]) + 0.06 * math.sin(u * 19 + ph[3]);
      if (!trees) v += 0.03 * math.sin(u * 41 + ph[4]);
      return base - amp * (0.55 + 0.5 * v);
    }

    final path = Path()..moveTo(0, size.height);
    for (var x = 0.0; x <= w; x += 2) {
      path.lineTo(x, y(x));
    }
    path
      ..lineTo(w, size.height)
      ..close();
    c.drawPath(path, Paint()..shader = ui.Gradient.linear(Offset(0, base - amp), Offset(0, base + amp * 1.2), [col, Color.lerp(col, look.ground, 0.75)!]));
    if (city) _mosque(c, w * 0.63, y(w * 0.63) + 5, size.height * 0.085, Color.lerp(col, look.low, 0.45)!);
    if (trees) {
      final p = Paint()..color = Color.lerp(col, look.night ? Colors.black : const Color(0xFF2E5A44), look.night ? 0.28 : 0.30)!;
      for (var i = 0; i < 34; i++) {
        final x = 8 + r.nextDouble() * (w - 16), h = 5 + r.nextDouble() * 9, b = y(x) + 2 + r.nextDouble() * 8;
        c.drawOval(Rect.fromCenter(center: Offset(x, b - h * 0.6), width: h * (0.8 + r.nextDouble() * 0.6), height: h * 1.2), p);
        c.drawRect(Rect.fromLTWH(x - 0.6, b - h * 0.2, 1.2, h * 0.5), p);
      }
    }
  }

  /// Faisal Mosque under the hills: the tent roof and its four minarets.
  void _mosque(Canvas c, double x, double y, double h, Color col) {
    final p = Paint()..color = col;
    c.drawPath(Path()..addPolygon([Offset(x - h * 0.62, y), Offset(x - h * 0.10, y - h * 0.50), Offset(x + h * 0.10, y - h * 0.50), Offset(x + h * 0.62, y)], true), p);
    for (final dx in [-0.80, -0.52, 0.52, 0.80]) {
      final m = x + dx * h, tall = dx.abs() > 0.6 ? 1.0 : 0.92;
      c.drawPath(Path()..addPolygon([Offset(m - 1.4, y), Offset(m - 0.9, y - h * tall * 0.86), Offset(m, y - h * tall), Offset(m + 0.9, y - h * tall * 0.86), Offset(m + 1.4, y)], true), p);
    }
  }

  void _drawCar(Canvas c) {
    final k = mm.k, night = look.night;
    // soft shadow on the road
    final sh = Rect.fromCenter(center: mm.p(1650, 6), width: 3500 * k, height: 190 * k);
    c.save();
    c.translate(sh.center.dx, sh.center.dy);
    c.scale(1, sh.height / sh.width);
    c.drawCircle(Offset.zero, sh.width / 2,
        Paint()..shader = ui.Gradient.radial(Offset.zero, sh.width / 2, [Colors.black.withValues(alpha: night ? 0.62 : 0.34), Colors.black.withValues(alpha: 0)], const [0.35, 1]));
    c.restore();
    // dark wheel houses and floor behind the body
    final dark = Paint()..color = const Color(0xFF0B1419);
    c.drawRRect(RRect.fromRectAndRadius(mm.r(300, 640, 3020, 215), Radius.circular(30 * k)), dark);

    final body = mm.body();
    final top = mm.p(0, 1410).dy, low = mm.p(0, 232).dy;
    final paint = night
        ? (lit
            ? const [Color(0xFFF2F8FA), Color(0xFFC6D6DE), Color(0xFF8CA3B0), Color(0xFF566C79)]
            : const [Color(0xFFB9C9D1), Color(0xFF93A8B3), Color(0xFF647A87), Color(0xFF3F525D)])
        : const [Color(0xFFFFFFFF), Color(0xFFF4F8FA), Color(0xFFD3DEE4), Color(0xFFA3B4BD)];
    c.drawPath(body, Paint()..shader = ui.Gradient.linear(Offset(0, top), Offset(0, low), paint, const [0, 0.42, 0.70, 1]));
    c.save();
    c.clipPath(body);
    // shoulder light and the crease under it
    c.drawRect(mm.r(0, 905, 3300, 800),
        Paint()..shader = ui.Gradient.linear(mm.p(0, 905), mm.p(0, 800), [Colors.white.withValues(alpha: night ? 0.35 : 0.9), Colors.white.withValues(alpha: 0)]));
    c.drawLine(mm.p(70, 792), mm.p(3240, 742), Paint()..color = Colors.black.withValues(alpha: 0.13)..strokeWidth = math.max(0.7, 11 * k));
    // the stripe in EcoSafar's colours along the doors
    final st = mm.r(700, 604, 2405, 566);
    c.drawRect(st, Paint()..shader = ui.Gradient.linear(st.centerLeft, st.centerRight, const [C.blue, C.green]));
    // bonnet edge, and shade at both ends
    c.drawLine(mm.p(2424, 905), mm.p(2436, 610), Paint()..color = Colors.black.withValues(alpha: 0.16)..strokeWidth = math.max(0.6, 9 * k));
    c.drawRect(mm.r(0, 1410, 260, 232),
        Paint()..shader = ui.Gradient.linear(mm.p(0, 0), mm.p(260, 0), [Colors.black.withValues(alpha: 0.20), Colors.black.withValues(alpha: 0)]));
    c.restore();
    c.drawPath(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = night ? Colors.white.withValues(alpha: 0.35) : const Color(0x558097A3));

    // glass
    final gl = Paint()
      ..shader = ui.Gradient.linear(mm.p(500, 1340), mm.p(1200, 900),
          night ? const [Color(0xFF274A5B), Color(0xFF0C1B24)] : const [Color(0xFF7FAFC4), Color(0xFF27485A)]);
    for (final g in [mm.rearGlass(), mm.frontGlass(), mm.screen(), mm.tail()]) {
      c.drawPath(g, gl);
    }
    c.save();
    c.clipPath(Path.combine(PathOperation.union, mm.rearGlass(), mm.frontGlass()));
    final glint = Paint()..color = Colors.white.withValues(alpha: night ? 0.10 : 0.26);
    for (final x in [760.0, 930.0, 1610.0]) {
      final wide = x == 930 ? 34.0 : 110.0;
      c.drawPath(Path()..addPolygon([mm.p(x, 900), mm.p(x + wide, 900), mm.p(x + wide + 250, 1360), mm.p(x + 250, 1360)], true), glint);
    }
    // the driver's seat and wheel, just visible
    final inside = Paint()..color = Colors.black.withValues(alpha: 0.30);
    c.drawRRect(RRect.fromRectAndRadius(mm.r(1470, 1230, 1580, 900), Radius.circular(50 * k)), inside);
    c.drawRRect(RRect.fromRectAndRadius(mm.r(760, 1180, 860, 900), Radius.circular(50 * k)), inside);
    c.restore();

    // doors, handles, mirror
    final seam = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.7, 9 * k)
      ..color = const Color(0xFF33464F).withValues(alpha: night ? 0.55 : 0.34);
    c.drawLine(mm.p(1329, 930), mm.p(1329, 272), seam);
    final front = Path()..moveTo(mm.p(2310, 930).dx, mm.p(2310, 930).dy);
    front.quadraticBezierTo(mm.p(2372, 700).dx, mm.p(2372, 700).dy, mm.p(2356, 272).dx, mm.p(2356, 272).dy);
    c.drawPath(front, seam);
    final rear = Path()..moveTo(mm.p(498, 930).dx, mm.p(498, 930).dy);
    rear.quadraticBezierTo(mm.p(520, 700).dx, mm.p(520, 700).dy, mm.p(850, 480).dx, mm.p(850, 480).dy);
    rear.lineTo(mm.p(905, 272).dx, mm.p(905, 272).dy);
    c.drawPath(rear, seam);
    final handle = Paint()..color = const Color(0xFF22323A);
    for (final x in [1375.0, 560.0]) {
      c.drawRRect(RRect.fromRectAndRadius(mm.r(x, 842, x + 125, 812), Radius.circular(12 * k)), handle);
    }
    c.drawRRect(RRect.fromRectAndRadius(mm.r(2230, 1010, 2345, 912), Radius.circular(24 * k)), handle);

    // bumpers, lights, grille
    c.drawRRect(RRect.fromRectAndRadius(mm.r(2985, 458, 3292, 330), Radius.circular(34 * k)), Paint()..color = const Color(0xFF2B3C45));
    c.drawRRect(RRect.fromRectAndRadius(mm.r(28, 470, 300, 340), Radius.circular(34 * k)), Paint()..color = const Color(0xFF2B3C45));
    c.drawRRect(RRect.fromRectAndRadius(mm.r(3150, 742, 3250, 612), Radius.circular(22 * k)),
        Paint()..color = lit ? const Color(0xFFFFFBEA) : const Color(0xFFCBD7DC));
    c.drawRRect(RRect.fromRectAndRadius(mm.r(3092, 735, 3146, 615), Radius.circular(14 * k)), Paint()..color = const Color(0xFFE59A3C));
    c.drawRRect(RRect.fromRectAndRadius(mm.r(52, 800, 128, 610), Radius.circular(18 * k)),
        Paint()..color = lit ? const Color(0xFFF4454C) : const Color(0xFF9A3A3F));
  }
}

class _ScenePainter extends CustomPainter {
  final _CarSceneState s;
  final CarScene w;
  final _Art a;
  _ScenePainter(this.s, this.w, this.a) : super(repaint: s._frame);

  void _strip(Canvas c, ui.Image im, double width, double shift) {
    final d = a.dpr, off = shift % width;
    final p = Paint()..filterQuality = FilterQuality.low;
    for (var x = -off; x < a.size.width; x += width) {
      c.drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()), Rect.fromLTWH(x, 0, im.width / d, im.height / d), p);
    }
  }

  @override
  void paint(Canvas c, Size size) {
    final mm = a.mm, k = mm.k, look = w.look, d = a.dpr;
    final pxM = 1000 * k; // pixels per metre at the car
    final way = s._way;
    c.save();
    c.clipRect(Offset.zero & size);
    c.drawImageRect(a.sky, Rect.fromLTWH(0, 0, a.sky.width.toDouble(), a.sky.height.toDouble()), Rect.fromLTWH(0, 0, a.sky.width / d, a.sky.height / d), Paint());
    _strip(c, a.far, size.width * _Art.farW, way * pxM * 0.015);
    _strip(c, a.near, size.width * _Art.nearW, way * pxM * 0.09);
    // ground and road
    c.drawRect(Rect.fromLTRB(0, a.roadY - 7, size.width, size.height), Paint()..color = look.ground);
    c.drawRect(Rect.fromLTRB(0, a.roadY - 5, size.width, size.height), Paint()..color = look.road);
    c.drawRect(Rect.fromLTRB(0, a.roadY - 5, size.width, a.roadY - 4), Paint()..color = look.ink.withValues(alpha: 0.10));
    final mark = Paint()
      ..color = look.ink.withValues(alpha: look.night ? 0.30 : 0.26)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    const gap = 92.0;
    // the marks may not seem to stand still or run backwards at speed: their pace is limited
    final shift = (way * pxM * 0.55) % gap;
    for (var x = -shift; x < size.width + gap; x += gap) {
      c.drawLine(Offset(x, a.roadY + 21), Offset(x + 40, a.roadY + 21), mark);
    }

    final driving = w.state == CarState.driving, charging = w.state == CarState.charging, off = w.state == CarState.off;
    // the car breathes a little with the road
    final bob = s._speed > 3 ? math.sin(s._t * 9) * math.min(0.6, s._speed / 90) : 0.0;
    c.save();
    c.translate(0, bob);
    c.drawImageRect(a.car, Rect.fromLTWH(0, 0, a.car.width.toDouble(), a.car.height.toDouble()),
        Rect.fromLTWH(a.carBox.left, a.carBox.top, a.car.width / d, a.car.height / d), Paint()..filterQuality = FilterQuality.medium);
    _pack(c, off);
    if (driving && w.kw.abs() > 0.3) _flow(c);
    if (look.night && !off) _beam(c);
    c.restore();
    if (charging) _charger(c);
    for (final x in [_Mm.rearAxle, _Mm.frontAxle]) {
      _wheel(c, mm.p(x, _Mm.wheelR), _Mm.wheelR * k, way / (_Mm.wheelR / 1000));
    }
    c.restore();
  }

  void _wheel(Canvas c, Offset o, double r, double angle) {
    c.drawCircle(o, r, Paint()..color = const Color(0xFF12191D));
    c.drawCircle(
        o,
        r * 0.88,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.05
          ..color = const Color(0xFF2B363C));
    c.drawCircle(o, r * 0.66, Paint()..color = const Color(0xFFB9C7CE));
    c.drawCircle(o, r * 0.58, Paint()..color = const Color(0xFF6F828C));
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(angle % (math.pi * 2));
    final p = Paint()
      ..color = const Color(0xFFDCE6EB)
      ..strokeWidth = r * 0.15
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 5; i++) {
      final t = i * math.pi * 2 / 5;
      c.drawLine(Offset.zero, Offset(math.cos(t), math.sin(t)) * r * 0.55, p);
    }
    c.restore();
    c.drawCircle(o, r * 0.15, Paint()..color = const Color(0xFF3B4C55));
  }

  /// The 24 cells in the floor. Height of the colour = charge; the lowest cell has a light top.
  void _pack(Canvas c, bool off) {
    final mm = a.mm, k = mm.k;
    final tray = mm.r(925, 512, 2342, 262);
    c.drawRRect(RRect.fromRectAndRadius(tray.inflate(24 * k), Radius.circular(46 * k)), Paint()..color = const Color(0xF00A161D));
    final n = w.cells.isEmpty ? 24 : w.cells.length;
    final f = ((w.soc ?? 0) / 100).clamp(0.0, 1.0);
    final slot = tray.width / n, g = math.max(0.7, slot * 0.16);
    final col = off ? Color.lerp(socColor(w.soc), const Color(0xFF7D919C), 0.55)! : socColor(w.soc);
    final empty = Paint()..color = const Color(0xFF223640), fill = Paint()..color = w.soc == null ? const Color(0xFF223640) : col;
    final wave = w.state == CarState.charging ? (s._t * 0.55) % 1.35 * n : -9.0;
    for (var i = 0; i < n; i++) {
      final r = Rect.fromLTWH(tray.left + i * slot + g / 2, tray.top, slot - g, tray.height);
      c.drawRect(r, empty);
      final near = (1 - (i - wave).abs() / 3.2).clamp(0.0, 1.0);
      c.drawRect(Rect.fromLTRB(r.left, r.bottom - r.height * f, r.right, r.bottom), near > 0 ? (Paint()..color = Color.lerp(col, Colors.white, near * 0.65)!) : fill);
      if (i == w.weak) c.drawRect(Rect.fromLTWH(r.left, r.top - 2.4, r.width, 1.6), Paint()..color = Hue.mAmber);
    }
  }

  /// Energy on its way between the pack and the motor in front: blue out, green back.
  void _flow(Canvas c) {
    final mm = a.mm, k = mm.k, regen = w.kw > 0;
    final from = mm.p(2368, 392), to = mm.p(2735, 640);
    final path = Path()
      ..moveTo(from.dx, from.dy)
      ..quadraticBezierTo(mm.p(2470, 392).dx, mm.p(2470, 392).dy, mm.p(2480, 520).dx, mm.p(2480, 520).dy)
      ..quadraticBezierTo(mm.p(2500, 640).dx, mm.p(2500, 640).dy, to.dx, to.dy);
    final col = regen ? const Color(0xFF8BE02B) : const Color(0xFF39CBF3);
    c.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.6, 30 * k)
          ..color = const Color(0xCC0A161D));
    final m = path.computeMetrics().first;
    final kw = w.kw.abs(), pace = 0.5 + math.min(2.2, kw / 14);
    for (var i = 0; i < 5; i++) {
      var u = (s._t * pace + i / 5) % 1.0;
      if (regen) u = 1 - u;
      final o = m.getTangentForOffset(m.length * u)!.position;
      c.drawCircle(o, math.max(1.3, 20 * k), Paint()..color = col);
    }
    c.drawCircle(to, 92 * k, Paint()..color = const Color(0xE60A161D));
    c.drawCircle(
        to,
        74 * k,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, 24 * k)
          ..color = col);
    c.drawCircle(to, 26 * k, Paint()..color = col);
  }

  void _beam(Canvas c) {
    final mm = a.mm, o = mm.p(3245, 680);
    for (final z in const [(900.0, 5.0, 0.10), (800.0, 140.0, 0.14), (720.0, 300.0, 0.18)]) {
      final up = mm.p(4900, z.$1), low = mm.p(4900, z.$2);
      c.drawPath(
          Path()..addPolygon([o, up, low], true),
          Paint()
            ..shader = ui.Gradient.linear(
                o, Offset(up.dx, o.dy), [const Color(0xFFFFF6D8).withValues(alpha: z.$3), const Color(0x00FFF6D8)], const [0, 0.85]));
    }
  }

  void _charger(Canvas c) {
    final mm = a.mm;
    final x = math.max(18.0, mm.p(0, 0).dx - 22);
    final post = RRect.fromRectAndRadius(Rect.fromLTRB(x - 13, mm.p(0, 1180).dy, x + 9, a.roadY - 2), const Radius.circular(5));
    c.drawRRect(post, Paint()..color = w.look.night ? const Color(0xFF29444F) : const Color(0xFF5E7885));
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 9, post.top + 5, 14, 9), const Radius.circular(2)), Paint()..color = Hue.mGreen);
    final from = Offset(x + 9, post.top + 26), to = mm.p(205, 700);
    final cable = Path()
      ..moveTo(from.dx, from.dy)
      ..cubicTo(from.dx + 14, a.roadY - 4, to.dx - 6, a.roadY + 4, to.dx, to.dy);
    c.drawPath(
        cable,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.4
          ..color = const Color(0xFF14232B));
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: to, width: 9, height: 7), const Radius.circular(2.5)), Paint()..color = const Color(0xFF14232B));
    final m = cable.computeMetrics().first;
    for (var i = 0; i < 6; i++) {
      final o = m.getTangentForOffset(m.length * ((s._t * 0.5 + i / 6) % 1.0))!.position;
      c.drawCircle(o, 2.1, Paint()..color = const Color(0xFF97E33C));
    }
  }

  @override
  bool shouldRepaint(_ScenePainter o) => o.w != w || o.a != a;
}
