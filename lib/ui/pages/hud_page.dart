import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_state.dart';
import '../../core/format.dart';
import '../../logic/engine.dart';
import '../../platform/native.dart';
import '../drive/car_now.dart';
import '../drive/design.dart';
import '../drive/scene.dart';

/// The driving display: the phone in a holder, sideways, screen always on. Mirror mode shows it
/// the right way round in the windscreen at night.
class HudPage extends StatefulWidget {
  const HudPage({super.key});
  @override
  State<HudPage> createState() => _HudPageState();
}

class _HudPageState extends State<HudPage> with WidgetsBindingObserver {
  static bool _mirror = false, _bright = false;
  bool _bar = true;
  Timer? _hide, _clock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _screen();
    _later();
    _clock = Timer.periodic(const Duration(seconds: 20), (_) => setState(() {}));
  }

  void _screen() => unawaited(Native.keepScreenOn(true, bright: _bright || _mirror ? 1 : null));

  void _later() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _bar = false);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _screen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hide?.cancel();
    _clock?.cancel();
    unawaited(Native.keepScreenOn(false));
    SystemChrome.setPreferredOrientations([]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            setState(() => _bar = !_bar);
            if (_bar) _later();
          },
          child: Stack(children: [
            Positioned.fill(
              child: Transform.flip(
                flipX: _mirror,
                child: SafeArea(
                  minimum: const EdgeInsets.fromLTRB(26, 14, 26, 16),
                  child: LiveBuilder(builder: (_) => HudFace(CarNow.read(), AppState.I.engine)),
                ),
              ),
            ),
            if (_bar)
              Positioned(
                left: 0,
                right: 0,
                top: 8,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFF1B2A33), borderRadius: BorderRadius.circular(30)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
                      _Switch('Windscreen', Icons.flip, _mirror, () {
                        setState(() => _mirror = !_mirror);
                        _screen();
                        _later();
                      }),
                      _Switch('Brightest', Icons.brightness_7, _bright, () {
                        setState(() => _bright = !_bright);
                        _screen();
                        _later();
                      }),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      );
}

class _Switch extends StatelessWidget {
  final String name;
  final IconData icon;
  final bool on;
  final VoidCallback tap;
  const _Switch(this.name, this.icon, this.on, this.tap);
  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: tap,
        icon: Icon(icon, size: 19, color: on ? const Color(0xFF97DD3F) : Colors.white70),
        label: Text(name, style: TextStyle(fontFamily: kFont, color: on ? const Color(0xFF97DD3F) : Colors.white, fontWeight: FontWeight.w600)),
      );
}

const _white = Color(0xFFF4FAFC), _grey = Color(0xFF8DA2AE), _green = Color(0xFF7ED321), _blue = Color(0xFF39CBF3), _amber = Color(0xFFFFB534), _red = Color(0xFFFF6166);

/// The face itself (also used for pictures in tests).
class HudFace extends StatelessWidget {
  final CarNow n;
  final Engine e;
  const HudFace(this.n, this.e, {super.key});

  TextStyle _l([double s = 15]) => TextStyle(fontFamily: kFont, fontSize: s, height: 1.15, color: _grey, fontWeight: FontWeight.w500);

  @override
  Widget build(BuildContext context) {
    final soc = n.soc, col = soc == null ? _grey : (soc <= 12 ? _red : (soc <= 25 ? _amber : _green));
    final alert = e.active.where((a) => a.level >= 1).firstOrNull;
    final use = e.recentWhKm(5) ?? e.tripWhKm, trip = e.tripActive;
    Widget fig(String label, String v, String unit, {CrossAxisAlignment at = CrossAxisAlignment.end}) => Column(crossAxisAlignment: at, children: [
          Text(label, style: _l()),
          const SizedBox(height: 3),
          Text.rich(TextSpan(children: [TextSpan(text: v, style: dNum(30, color: _white)), TextSpan(text: ' $unit', style: _l(16))])),
        ]);
    return Column(children: [
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 190,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(hm(DateTime.now()), style: dNum(24, color: _white)),
              Row(children: [
                SizedBox(width: 34, height: 104, child: CustomPaint(painter: _CellTower(soc ?? 0, col))),
                const SizedBox(width: 14),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text.rich(TextSpan(children: [TextSpan(text: soc == null ? '—' : f0(soc), style: dNum(48, color: _white)), TextSpan(text: ' %', style: _l(20))])),
                      const SizedBox(height: 6),
                      Text.rich(TextSpan(children: [TextSpan(text: n.range == null ? '—' : f0(n.range!), style: dNum(28, color: _white)), TextSpan(text: ' km', style: _l(17))])),
                    ]),
                  ),
                ),
              ]),
              Text(n.temp == null ? '' : 'Battery ${f0(n.temp!)} °C', style: _l()),
            ]),
          ),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Expanded(
                child: FittedBox(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: n.speed),
                    duration: const Duration(milliseconds: 500),
                    builder: (_, v, __) => Text(f0(v), style: dNum(200, color: _white, w: FontWeight.w700)),
                  ),
                ),
              ),
              if (alert != null)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.warning_amber_rounded, color: alert.level >= 2 ? _red : _amber, size: 24),
                  const SizedBox(width: 8),
                  Flexible(child: Text(alert.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: kFont, fontSize: 20, fontWeight: FontWeight.w700, color: alert.level >= 2 ? _red : _amber))),
                ])
              else
                Text(n.live ? (n.state == CarState.driving ? 'km/h' : n.label) : n.label, style: _l(18)),
            ]),
          ),
          SizedBox(
            width: 170,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              fig('This trip', trip ? f1(e.tripKm) : '0.0', 'km'),
              fig('Use, last 5 km', use == null ? '—' : f0(use), 'Wh/km'),
              fig('Regained', trip ? f0(e.tripRegenWh) : '0', 'Wh'),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      Row(children: [
        SizedBox(width: 92, child: Text(n.kw > 0.05 ? '${f1(n.kw)} kW in' : '', style: dNum(19, color: _green))),
        Expanded(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: n.kw),
            duration: const Duration(milliseconds: 350),
            builder: (_, v, __) => CustomPaint(size: const Size(double.infinity, 16), painter: _HudPower(v)),
          ),
        ),
        SizedBox(width: 92, child: Text(n.kw < -0.05 ? '${f1(-n.kw)} kW' : '', textAlign: TextAlign.right, style: dNum(19, color: _white))),
      ]),
    ]);
  }
}

/// 24 cells as a tower, filled from below.
class _CellTower extends CustomPainter {
  final double soc;
  final Color col;
  _CellTower(this.soc, this.col);
  @override
  void paint(Canvas canvas, Size size) {
    const n = 24;
    final h = size.height / n, on = (soc / 100 * n).ceil();
    for (var i = 0; i < n; i++) {
      canvas.drawRect(Rect.fromLTWH(0, size.height - (i + 1) * h, size.width, h - 1.4), Paint()..color = i < on ? col : const Color(0xFF1C2B34));
    }
  }

  @override
  bool shouldRepaint(_CellTower o) => o.soc != soc || o.col != col;
}

class _HudPower extends CustomPainter {
  final double kw;
  _HudPower(this.kw);
  static const back = 15.0, out = 40.0;
  @override
  void paint(Canvas canvas, Size size) {
    final zero = size.width * back / (back + out);
    const n = 55;
    final w = size.width / n;
    for (var i = 0; i < n; i++) {
      final v = (i + 0.5) * w;
      final lit = kw < 0 ? v > zero && v <= zero + (size.width - zero) * math.min(1, -kw / out) + w / 2 : v < zero && v >= zero - zero * math.min(1, kw / back) - w / 2 && kw > 0.05;
      final c = v < zero ? _green : (v > size.width * 0.82 ? _amber : _blue);
      canvas.drawRect(Rect.fromLTWH(i * w, 0, w - 2.5, size.height), Paint()..color = lit ? c : const Color(0xFF17242C));
    }
    canvas.drawRect(Rect.fromLTWH(zero - 1.5, -4, 2, size.height + 8), Paint()..color = _white);
  }

  @override
  bool shouldRepaint(_HudPower o) => o.kw != kw;
}
