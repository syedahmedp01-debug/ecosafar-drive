import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/theme.dart';

/// Rounded surface used for every section.
class Box extends StatelessWidget {
  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? accent;
  final Gradient? gradient;
  const Box({super.key, this.title, this.trailing, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.accent, this.gradient});

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: padding,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              Expanded(
                child: Text(title!.toUpperCase(),
                    style: const TextStyle(
                        fontFamily: kFont, color: C.muted, fontSize: 11.5, letterSpacing: 1.3, fontWeight: FontWeight.w600)),
              ),
              if (trailing != null) trailing!,
            ]),
          ),
        child,
      ]),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: gradient == null ? C.card : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent?.withValues(alpha: 0.55) ?? C.line),
      ),
      child: onTap == null
          ? body
          : Material(
              color: Colors.transparent,
              child: InkWell(borderRadius: BorderRadius.circular(20), onTap: onTap, child: body),
            ),
    );
  }
}

class Stat extends StatelessWidget {
  final String label, value, unit;
  final Color? color;
  final IconData? icon;
  final double size;
  const Stat(this.label, this.value, this.unit, {super.key, this.color, this.icon, this.size = 22});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        if (icon != null) ...[Icon(icon, size: 14, color: C.muted), const SizedBox(width: 4)],
        Flexible(child: Text(label, style: tLabel, overflow: TextOverflow.ellipsis)),
      ]),
      const SizedBox(height: 4),
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Flexible(child: Text(value, style: numStyle(size, color: color), overflow: TextOverflow.ellipsis)),
        if (unit.isNotEmpty) ...[const SizedBox(width: 3), Text(unit, style: tSmall)],
      ]),
    ]);
  }
}

/// Grid of stats, [cols] per row.
class StatGrid extends StatelessWidget {
  final List<Widget> items;
  final int cols;
  const StatGrid(this.items, {super.key, this.cols = 3});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += cols) {
      final slice = items.sublist(i, math.min(i + cols, items.length));
      rows.add(Padding(
        padding: EdgeInsets.only(bottom: i + cols < items.length ? 16 : 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var k = 0; k < cols; k++) Expanded(child: k < slice.length ? slice[k] : const SizedBox()),
        ]),
      ));
    }
    return Column(children: rows);
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Pill(this.text, {super.key, this.color = C.muted, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 5)],
          Text(text, style: TextStyle(fontFamily: kFont, color: color, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
      );
}

class KV extends StatelessWidget {
  final String label, value;
  final Color? color;
  const KV(this.label, this.value, {super.key, this.color});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(label, style: const TextStyle(fontFamily: kFont, color: C.muted, fontSize: 14))),
          const SizedBox(width: 12),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.right,
                style: TextStyle(fontFamily: kFont, color: color ?? C.text, fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ]),
      );
}

class Hint extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;
  const Hint(this.text, {super.key, this.color = C.muted, this.icon = Icons.info_outline});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: TextStyle(fontFamily: kFont, color: color, fontSize: 12.5, height: 1.3))),
        ]),
      );
}

class AlertBanner extends StatelessWidget {
  final String title, body;
  final int level;
  const AlertBanner(this.title, this.body, this.level, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = level >= 2 ? C.danger : (level == 1 ? C.warn : C.blue);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14), border: Border.all(color: c.withValues(alpha: 0.4))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(level >= 1 ? Icons.warning_amber_rounded : Icons.check_circle_outline, color: c, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontFamily: kFont, color: c, fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 2),
            Text(body, style: const TextStyle(fontFamily: kFont, color: C.text, fontSize: 13)),
          ]),
        ),
      ]),
    );
  }
}

/// Thin progress bar.
class Meter extends StatelessWidget {
  final double value;
  final Color color;
  final double height;
  const Meter(this.value, {super.key, this.color = C.green, this.height = 8});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: Stack(children: [
          Container(height: height, color: C.card2),
          FractionallySizedBox(
            widthFactor: value.isFinite ? value.clamp(0.0, 1.0).toDouble() : 0,
            child: Container(
              height: height,
              decoration: BoxDecoration(gradient: LinearGradient(colors: [color.withValues(alpha: 0.7), color])),
            ),
          ),
        ]),
      );
}

/// Battery gauge: a 270° ring with a brand gradient and a soft glow.
class GaugeRing extends StatelessWidget {
  final double value;
  final double size;
  final Widget child;
  final Color? color;
  const GaugeRing({super.key, required this.value, required this.child, this.size = 160, this.color});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _RingPainter(value.isFinite ? value.clamp(0.0, 1.0).toDouble() : 0, color), child: Center(child: child)),
      );
}

class _RingPainter extends CustomPainter {
  final double v;
  final Color? color;
  _RingPainter(this.v, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final w = size.shortestSide * 0.075;
    final r = size.shortestSide / 2 - w;
    const start = math.pi * 0.75, sweep = math.pi * 1.5;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..color = C.card2
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round);
    if (v <= 0) return;
    final shader = (color == null
            ? const SweepGradient(startAngle: start, endAngle: start + sweep, colors: [C.blue, C.green])
            : SweepGradient(startAngle: start, endAngle: start + sweep, colors: [color!.withValues(alpha: 0.7), color!]))
        .createShader(rect);
    canvas.drawArc(
        rect,
        start,
        sweep * v,
        false,
        Paint()
          ..shader = shader
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 2.0
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: 0.16));
    canvas.drawArc(
        rect,
        start,
        sweep * v,
        false,
        Paint()
          ..shader = shader
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.color != color;
}

class BrandWordmark extends StatelessWidget {
  final double size;
  const BrandWordmark({super.key, this.size = 24});

  @override
  Widget build(BuildContext context) {
    final s = TextStyle(fontFamily: kBrandFont, fontSize: size, height: 1.0, letterSpacing: 0.3);
    return RichText(
      text: TextSpan(children: [
        TextSpan(text: 'Eco', style: s.copyWith(color: C.green)),
        TextSpan(text: 'Safar', style: s.copyWith(color: C.blue)),
      ]),
    );
  }
}

class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 40});

  @override
  Widget build(BuildContext context) => Image.asset('assets/brand/mark.png', width: size, height: size, filterQuality: FilterQuality.high);
}

class EmptyNote extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyNote(this.icon, this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(children: [
          Icon(icon, color: C.faint, size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontFamily: kFont, color: C.muted, fontSize: 13.5))),
        ]),
      );
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// Asks for the EcoSafar admin password if it isn't unlocked yet.
Future<bool> requireAdmin(BuildContext context) async {
  final a = AppState.I.admin;
  if (a.unlocked) return true;
  final ctrl = TextEditingController();
  String? err;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setS) {
      void go() {
        final e = a.unlock(ctrl.text);
        if (e == null) {
          Navigator.pop(c, true);
        } else {
          setS(() => err = e);
        }
      }

      return AlertDialog(
        backgroundColor: C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(children: [
          Icon(Icons.lock_outline, color: C.green),
          SizedBox(width: 8),
          Text('EcoSafar admin', style: tTitle),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Settings are locked. Enter the EcoSafar admin password.', style: tSmall),
          const SizedBox(height: 14),
          TextField(
            controller: ctrl,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(labelText: 'Admin password', errorText: err),
            onSubmitted: (_) => go(),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: go, child: const Text('Unlock')),
        ],
      );
    }),
  );
  return ok == true;
}

Future<bool> confirm(BuildContext context, String title, String body, {String yes = 'Yes', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(title, style: tTitle),
      content: Text(body, style: tBody),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: C.danger, foregroundColor: Colors.white) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return r == true;
}

class NumField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool decimal;
  const NumField(this.controller, this.label, {super.key, this.hint, this.decimal = true});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: hint == null ? 14 : 22),
        child: TextField(
          controller: controller,
          keyboardType: TextInputType.numberWithOptions(decimal: decimal, signed: true),
          decoration: InputDecoration(labelText: label, helperText: hint, helperMaxLines: 3),
        ),
      );
}

class TextIn extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final TextInputType? type;
  final bool obscure;
  const TextIn(this.controller, this.label, {super.key, this.hint, this.type, this.obscure = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: hint == null ? 14 : 22),
        child: TextField(
          controller: controller,
          keyboardType: type,
          obscureText: obscure,
          decoration: InputDecoration(labelText: label, helperText: hint, helperMaxLines: 3),
        ),
      );
}

double? parseNum(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
