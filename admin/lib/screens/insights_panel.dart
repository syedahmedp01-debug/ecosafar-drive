import 'package:flutter/material.dart';

import '../analysis.dart';
import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';
import '../widgets/allow_card.dart';
import '../widgets/sections.dart';

class FindingTile extends StatelessWidget {
  final Finding f;
  final String? car;
  final VoidCallback? onTap;
  const FindingTile(this.f, {super.key, this.car, this.onTap});

  @override
  Widget build(BuildContext context) {
    final (icon, col) = switch (f.level) {
      Level.act => (Icons.error_outline, C.danger),
      Level.watch => (Icons.warning_amber_rounded, C.warn),
      Level.good => (Icons.check_circle_outline, C.green),
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: col, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(car == null ? f.title : '$car · ${f.title}', style: tBody.copyWith(fontWeight: FontWeight.w600)),
              if (f.detail.isNotEmpty) Text(f.detail, style: tSmall),
              if (f.action.isNotEmpty) Text(f.action, style: tSmall.copyWith(color: C.text)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// The app's own checks, and the AI's view when the owner has added a key.
class InsightsPanel extends StatefulWidget {
  final String vehicle;
  final int version;
  final List<Finding> findings;
  const InsightsPanel({super.key, required this.vehicle, required this.version, required this.findings});
  @override
  State<InsightsPanel> createState() => _InsightsPanelState();
}

class _InsightsPanelState extends State<InsightsPanel> {
  Map<String, dynamic>? ai;
  bool busy = false;
  String? err;
  NetBlock? block;

  @override
  void initState() {
    super.initState();
    if (widget.version >= 7) _load(peek: true);
  }

  @override
  void didUpdateWidget(InsightsPanel old) {
    super.didUpdateWidget(old);
    if (old.version < 7 && widget.version >= 7) _load(peek: true);
  }

  Future<void> _load({bool peek = false}) async {
    if (!peek) {
      setState(() {
        busy = true;
        err = block = null;
      });
    }
    try {
      final r = await Api.I.insights(widget.vehicle, peek: peek, fresh: !peek);
      if (mounted && r['summary'] != null) setState(() => ai = r);
    } catch (e) {
      if (mounted && !peek) {
        setState(() {
          block = e is ApiError ? e.block : null;
          if (block == null) err = '$e';
        });
      }
    } finally {
      if (mounted && !peek) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final at = asTime(ai?['t']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final f in widget.findings) FindingTile(f),
      Divider(color: C.line, height: 24),
      Row(children: [
        const Icon(Icons.auto_awesome, size: 18, color: C.blue),
        const SizedBox(width: 8),
        Expanded(child: Text(at == null ? 'AI view' : 'AI view · ${ago(at)}', style: tBody.copyWith(fontWeight: FontWeight.w600))),
        if (widget.version >= 7)
          TextButton(
            onPressed: busy ? null : _load,
            child: busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(ai == null ? 'Ask AI' : 'Ask again'),
          ),
      ]),
      if (widget.version < 7) const NeedServer('The AI view'),
      if (ai != null) ...[
        const SizedBox(height: 4),
        Text('${ai!['summary']}', style: tBody),
        for (final f in asMaps(ai!['findings'])) FindingTile(Finding.from(f)),
        const Hint('Written by AI from this car\'s numbers. Check it before you act on it.'),
      ] else if (widget.version >= 7 && err == null && block == null)
        Text('Google\'s Gemini reads this car\'s battery, trips and charging and tells you what stands out. No names, numbers or places are sent.',
            style: tSmall),
      if (block != null) AllowCard(block!, onAllowed: _load),
      if (err != null) Hint(err!, color: C.warn, icon: Icons.info_outline),
    ]);
  }
}
