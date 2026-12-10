import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'widgets/common.dart';

/// Opening animation: the EcoSafar mark fades in and glows, then the wordmark.
class Splash extends StatefulWidget {
  final VoidCallback onDone;
  const Splash({super.key, required this.onDone});

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void initState() {
    super.initState();
    c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0).toDouble();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.bg,
      body: AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          final t = c.value;
          final appear = Curves.easeOutCubic.transform(_seg(t, 0.0, 0.35));
          final glow = math.sin(_seg(t, 0.15, 0.85) * math.pi); // rises and falls
          final word = Curves.easeOut.transform(_seg(t, 0.40, 0.70));
          final tag = Curves.easeOut.transform(_seg(t, 0.60, 0.90));
          final out = _seg(t, 0.92, 1.0);
          return Opacity(
            opacity: 1 - out,
            child: Container(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.15),
                  radius: 0.9,
                  colors: [Color.lerp(C.bg2, C.green.withOpacity(0.18), glow)!, C.bg],
                ),
              ),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Transform.scale(
                    scale: 0.82 + 0.18 * appear,
                    child: Opacity(
                      opacity: appear,
                      child: SizedBox(
                        width: 190,
                        height: 190,
                        child: Stack(alignment: Alignment.center, children: [
                          Opacity(
                            opacity: 0.85 * glow,
                            child: ImageFiltered(
                              imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                              child: const BrandMark(size: 170),
                            ),
                          ),
                          const BrandMark(size: 170),
                        ]),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Opacity(
                    opacity: word,
                    child: Transform.translate(
                      offset: Offset(0, 12 * (1 - word)),
                      child: Container(
                        decoration: BoxDecoration(boxShadow: [
                          BoxShadow(color: C.green.withOpacity(0.35 * glow), blurRadius: 40, spreadRadius: 2),
                        ]),
                        child: const BrandWordmark(size: 44),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Opacity(
                    opacity: tag,
                    child: const Text('Drive Electric. Drive Clean.',
                        style: TextStyle(fontFamily: kFont, color: C.muted, fontSize: 14, letterSpacing: 1.2)),
                  ),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}
