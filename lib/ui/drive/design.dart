// The driver app's design pieces: panels, figures, tags, live and history builders.
import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/theme.dart';
import '../../logic/track.dart';

export '../../core/theme.dart';

/// Colours for text and marks that must be readable on both looks (the brand green and blue are
/// too light for small text on white).
class Hue {
  static Color get green => C.dark ? const Color(0xFF97DD3F) : const Color(0xFF3B8000);
  static Color get blue => C.dark ? const Color(0xFF52CDEE) : const Color(0xFF00749B);
  static Color get warn => C.dark ? const Color(0xFFFFC357) : const Color(0xFF8F5B00);
  static Color get red => C.dark ? const Color(0xFFFF8A8D) : const Color(0xFFBE2B31);

  /// Chart marks (checked for colour-blind readers against both surfaces).
  static Color get mGreen => C.dark ? const Color(0xFF6ABF00) : const Color(0xFF5AA800);
  static Color get mBlue => C.dark ? const Color(0xFF00A6D6) : const Color(0xFF0090C8);
  static Color get mAmber => C.dark ? const Color(0xFFE0961A) : const Color(0xFFD98A00);
  static Color get mRed => const Color(0xFFE5484D);
  static Color get mViolet => C.dark ? const Color(0xFF9A7BEA) : const Color(0xFF7A5AD6);
  static Color get mGrey => C.dark ? const Color(0xFF4A6272) : const Color(0xFFB4C2CB);

  /// Panels: flat and solid, so that a slow phone draws them quickly.
  static Color get panel => C.dark ? const Color(0xFF14232E) : const Color(0xFFFFFFFF);
  static Color get well => C.dark ? const Color(0xFF0F1C26) : const Color(0xFFF1F5F8);
  static Color get rim => C.dark ? const Color(0xFF213643) : const Color(0xFFE1E9EE);
}

/// Route and speed colours: 0-30, 30-60, 60-90 and 90+ km/h, the same in every EcoSafar app.
const kSpeedColors = [Color(0xFF5AA800), Color(0xFF0090C8), Color(0xFFD98A00), Color(0xFFE5484D)];
const kSpeedNames = ['0–30', '30–60', '60–90', '90+'];
Color speedColor(double kmh) => kSpeedColors[speedBand(kmh)];

Color socColor(num? soc) {
  if (soc == null) return C.muted;
  if (soc <= 12) return Hue.mRed;
  if (soc <= 25) return Hue.mAmber;
  return Hue.mGreen;
}

TextStyle get dTitle => TextStyle(fontFamily: kFont, fontSize: 16.5, height: 1.2, color: C.text, fontWeight: FontWeight.w600);
TextStyle get dBody => TextStyle(fontFamily: kFont, fontSize: 14.5, height: 1.38, color: C.text);
TextStyle get dSub => TextStyle(fontFamily: kFont, fontSize: 13, height: 1.35, color: C.muted);
TextStyle get dTiny => TextStyle(fontFamily: kFont, fontSize: 11.5, height: 1.25, color: C.muted);
TextStyle dNum(double size, {Color? color, FontWeight w = FontWeight.w600}) => TextStyle(
    fontFamily: kFont, fontSize: size, height: 1, fontWeight: w, color: color ?? C.text, letterSpacing: size > 30 ? -size * 0.018 : 0,
    fontFeatures: const [FontFeature.tabularFigures()]);

/// Built again when a live value changes (at most twice a second), and only while it can be seen.
class LiveBuilder extends StatefulWidget {
  final Widget Function(BuildContext context) builder;

  /// More to listen to (Bluetooth state, cloud …).
  final Listenable? also;
  const LiveBuilder({super.key, required this.builder, this.also});
  @override
  State<LiveBuilder> createState() => _LiveBuilderState();
}

class _LiveBuilderState extends State<LiveBuilder> {
  late final Listenable _l = widget.also == null ? AppState.I.engine.live : Listenable.merge([AppState.I.engine.live, widget.also!]);
  bool _on = false;

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = TickerMode.valuesOf(context).enabled;
    if (on == _on) return;
    _on = on;
    on ? _l.addListener(_tick) : _l.removeListener(_tick);
  }

  @override
  void dispose() {
    if (_on) _l.removeListener(_tick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// Built again when history changes (a trip ended, new figures, a cloud sync): seldom.
class HistoryBuilder extends StatelessWidget {
  final Widget Function(BuildContext context) builder;
  const HistoryBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(listenable: Listenable.merge([a.engine, a.engine.book, a.cloud]), builder: (c, _) => builder(c));
  }
}

/// One section of a page. With [fold], a tap on its title opens and closes it (remembered while
/// the app runs).
class Panel extends StatefulWidget {
  final String? title, sub;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? edge;
  final String? fold;
  final bool open;
  const Panel(
      {super.key, this.title, this.sub, this.trailing, required this.child, this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 16),
      this.onTap, this.edge, this.fold, this.open = true});

  static final Map<String, bool> _folds = {};
  @override
  State<Panel> createState() => _PanelState();
}

class _PanelState extends State<Panel> {
  @override
  Widget build(BuildContext context) {
    final w = widget;
    final foldable = w.fold != null;
    final open = !foldable || (Panel._folds[w.fold!] ?? w.open);
    Widget? head;
    if (w.title != null) {
      head = Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(w.title!, style: dTitle),
            if (w.sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(w.sub!, style: dSub)),
          ]),
        ),
        if (w.trailing != null) ...[const SizedBox(width: 10), w.trailing!],
        if (foldable)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: AnimatedRotation(
              turns: open ? 0.5 : 0,
              duration: const Duration(milliseconds: 180),
              child: Icon(Icons.expand_more, size: 22, color: C.muted),
            ),
          )
        else if (w.onTap != null && w.trailing == null)
          Icon(Icons.chevron_right, size: 20, color: C.faint),
      ]);
      if (foldable) {
        head = InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => Panel._folds[w.fold!] = !open),
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: head),
        );
      }
    }
    final body = Padding(
      padding: open ? w.padding : EdgeInsets.fromLTRB(w.padding.left, w.padding.top, w.padding.right, w.padding.top),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (head != null) head,
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          curve: Curves.easeOut,
          child: open ? Padding(padding: EdgeInsets.only(top: head == null ? 0 : 12), child: w.child) : const SizedBox(width: double.infinity),
        ),
      ]),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Hue.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: w.edge ?? Hue.rim, width: w.edge == null ? 1 : 1.4),
        ),
        clipBehavior: Clip.antiAlias,
        child: w.onTap == null || foldable ? body : InkWell(onTap: w.onTap, child: body),
      ),
    );
  }
}

/// A figure with its name. [mark] is a small coloured dot in front of the name.
class Fig extends StatelessWidget {
  final String label, value, unit;
  final Color? mark, color;
  final double size;
  final String? note;
  const Fig(this.label, this.value, {super.key, this.unit = '', this.mark, this.color, this.size = 21, this.note});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          if (mark != null) ...[Dot(mark!), const SizedBox(width: 5)],
          Flexible(child: Text(label, style: dTiny.copyWith(fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(value, style: dNum(size, color: color)),
            if (unit.isNotEmpty) ...[const SizedBox(width: 3), Text(unit, style: dTiny.copyWith(fontSize: 12.5))],
          ]),
        ),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(note!, style: dTiny)),
      ]);
}

/// Figures in columns, with air between the rows.
class Figs extends StatelessWidget {
  final List<Widget> items;
  final int cols;
  final double gap;
  const Figs(this.items, {super.key, this.cols = 3, this.gap = 16});

  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < items.length; i += cols)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var k = 0; k < cols; k++) ...[
                if (k > 0) const SizedBox(width: 12),
                Expanded(child: i + k < items.length ? items[i + k] : const SizedBox()),
              ],
            ]),
          ),
      ]);
}

class Dot extends StatelessWidget {
  final Color color;
  final double size;
  const Dot(this.color, {super.key, this.size = 8});
  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// A small label: the meaning is in the words, the colour only supports it.
class Tag extends StatelessWidget {
  final String text;
  final Color? color;
  final IconData? icon;
  final VoidCallback? onTap;
  const Tag(this.text, {super.key, this.color, this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = color ?? C.muted;
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 14, color: c), const SizedBox(width: 5)] else if (color != null) ...[Dot(c, size: 7), const SizedBox(width: 6)],
        Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: kFont, color: C.text, fontSize: 12.5, fontWeight: FontWeight.w600))),
      ]),
    );
    return Material(
      color: c.withValues(alpha: C.dark ? 0.18 : 0.12),
      borderRadius: BorderRadius.circular(20),
      child: onTap == null ? child : InkWell(borderRadius: BorderRadius.circular(20), onTap: onTap, child: child),
    );
  }
}

/// One line of explanation under a chart or figure.
class Note extends StatelessWidget {
  final String text;
  final IconData? icon;
  final Color? color;
  const Note(this.text, {super.key, this.icon, this.color});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (icon != null) ...[Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 16, color: color ?? C.muted)), const SizedBox(width: 7)],
          Expanded(child: Text(text, style: dSub)),
        ]),
      );
}

/// Name on the left, value on the right.
class Line extends StatelessWidget {
  final String label, value;
  final Color? mark;
  final String? sub;
  final VoidCallback? onTap;
  const Line(this.label, this.value, {super.key, this.mark, this.sub, this.onTap});
  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        if (mark != null) ...[Dot(mark!), const SizedBox(width: 8)],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: dBody.copyWith(color: sub == null ? C.muted : C.text)),
            if (sub != null) Text(sub!, style: dTiny),
          ]),
        ),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.5),
          child: Text(value, textAlign: TextAlign.right, style: dBody.copyWith(fontWeight: FontWeight.w600)),
        ),
        if (onTap != null) Icon(Icons.chevron_right, size: 18, color: C.faint),
      ]),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}

/// Small choice between a few views of the same thing.
class Choice<T> extends StatelessWidget {
  final Map<T, String> items;
  final T value;
  final ValueChanged<T> onChanged;
  const Choice({super.key, required this.items, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Hue.well, borderRadius: BorderRadius.circular(12), border: Border.all(color: Hue.rim)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final e in items.entries)
            Flexible(
              child: Semantics(
                button: true,
                selected: e.key == value,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(e.key),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: e.key == value ? (C.dark ? const Color(0xFF23404F) : Colors.white) : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(e.value,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: TextStyle(
                            fontFamily: kFont, fontSize: 13, fontWeight: FontWeight.w600, color: e.key == value ? C.text : C.muted)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// Nothing there yet: says what will appear and when.
class Blank extends StatelessWidget {
  final IconData icon;
  final String text;
  const Blank(this.icon, this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Icon(icon, color: C.faint, size: 24),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: dSub.copyWith(fontSize: 14))),
        ]),
      );
}

/// A page opened from another one.
class SubPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  const SubPage({super.key, required this.title, required this.children, this.actions});
  @override
  Widget build(BuildContext context) => PageBackground(
        child: Scaffold(
          appBar: AppBar(title: Text(title), actions: actions),
          body: ListView(padding: EdgeInsets.fromLTRB(14, 4, 14, 24 + MediaQuery.paddingOf(context).bottom), children: children),
        ),
      );
}

/// The head of a tab: its name, and something on the right.
class TabHead extends StatelessWidget {
  final String title;
  final Widget? right;
  const TabHead(this.title, {super.key, this.right});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 0, 14),
        child: Row(children: [
          Expanded(child: Text(title, style: TextStyle(fontFamily: kFont, fontSize: 27, height: 1.1, color: C.text, fontWeight: FontWeight.w700))),
          if (right != null) right!,
        ]),
      );
}

Future<T?> go<T>(BuildContext context, Widget page) => Navigator.push<T>(context, MaterialPageRoute<T>(builder: (_) => page));

/// A bar from 0 to 1, drawn flat.
class Bar extends StatelessWidget {
  final double value;
  final Color color;
  final double height;
  const Bar(this.value, {super.key, required this.color, this.height = 8});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: SizedBox(
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            ColoredBox(color: Hue.well),
            FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: value.isFinite ? value.clamp(0.0, 1.0) : 0,
                child: DecoratedBox(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height / 2)))),
          ]),
        ),
      );
}

/// One line that is made a little smaller when the phone is too narrow for it.
class Fits extends StatelessWidget {
  final Widget child;
  final Alignment at;
  const Fits(this.child, {super.key, this.at = Alignment.centerLeft});
  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, alignment: at, child: child);
}

/// [left] and [right] on one line, or below each other when both do not fit.
class SidePair extends StatelessWidget {
  final Widget left, right;
  const SidePair(this.left, this.right, {super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 8, spacing: 12, children: [left, right]),
      );
}

/// "17 → 98 %", the percentage before and after a charge.
class FromTo extends StatelessWidget {
  final int from, to;
  final double size;
  const FromTo(this.from, this.to, this.size, {super.key});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('$from', style: dNum(size)),
        Padding(
            padding: EdgeInsets.symmetric(horizontal: size * 0.2, vertical: size * 0.11), child: Icon(Icons.arrow_forward, color: C.muted, size: size * 0.56)),
        Text('$to', style: dNum(size)),
        Padding(padding: EdgeInsets.only(left: 3, bottom: size * 0.09), child: Text('%', style: dNum(size * 0.45, color: C.muted))),
      ]);
}
