import 'package:flutter/material.dart';

import '../analysis.dart';
import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';
import '../widgets/sections.dart';

/// Rated, measured and corrected capacity side by side, the settled battery %, and the owner's
/// corrections with their history.
class HealthPanel extends StatelessWidget {
  final Car car;
  final Map<String, dynamic>? analysis;
  final List<Map<String, dynamic>> history;
  final int version;
  final VoidCallback onChanged;
  const HealthPanel(
      {super.key, required this.car, required this.analysis, required this.history, required this.version, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final cap = asMap(analysis?['capacity']);
    final soc = asMap(analysis?['soc']);
    final rated = n(cap?['claimed_ah']) ?? n(asMap(car.pack?['health'])?['rated_ah']);
    final bms = n(car.pack?['nominal_ah']);
    final app = n(car.status['capacity_ah']);
    final real = n(cap?['real_ah']);
    final fixed = car.cal['capacity_ah'];
    final top = [rated, bms, app, real, fixed?.value].whereType<double>().fold<double>(1, (a, b) => b > a ? b : a);
    final conf = cap?['confidence'];
    final shown = n(soc?['shown']), settled = n(soc?['settled']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (rated != null) _bar('Rated when sold', rated, top, C.muted),
      if (bms != null) _bar('Set in the BMS', bms, top, C.muted),
      if (app != null) _bar('The customer\'s app says${cap?['app_wrong'] == true ? ' (wrong)' : ''}', app, top, C.warn),
      if (real != null) _bar('Really measured', real, top, C.green),
      if (fixed != null) _bar('Corrected by you', fixed.value, top, C.blue),
      if (rated == null && bms == null && app == null && real == null)
        const EmptyNote(Icons.battery_unknown_outlined, 'No capacity known yet.'),
      if (real != null)
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: Text(
              [
                if (rated != null && rated > 0) '${f0(real / rated * 100)}% of the rated capacity',
                if ('${cap?['basis'] ?? ''}'.isNotEmpty) '${cap!['basis']}',
                if ((n(cap?['sessions']) ?? 0) > 1) 'measured ${f0(n(cap!['sessions'])!)} times',
                if (conf != null) 'confidence: $conf',
              ].join(' · '),
              style: tSmall),
        )
      else if (version >= 7)
        Hint('${cap?['basis'] ?? cap?['note'] ?? 'The real capacity appears after a deep charge, from about 20% to full.'}')
      else
        const NeedServer('The real capacity'),
      if ('${cap?['app_note'] ?? ''}'.isNotEmpty) Hint('${cap!['app_note']}', color: C.warn, icon: Icons.warning_amber_rounded),
      if (shown != null && settled != null) ...[
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Stat('BMS shows', f0(shown), '%', color: (shown - settled).abs() >= 5 ? C.warn : null)),
          Expanded(child: Stat('Really', f0(settled), '%', color: C.green)),
        ]),
        if ('${soc?['note'] ?? ''}'.isNotEmpty) Hint('${soc!['note']}'),
      ],
      const SizedBox(height: 10),
      _health(),
      const SizedBox(height: 10),
      if (version >= 7)
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _correct(context),
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Correct a value'),
            ),
          ),
          if (history.isNotEmpty) ...[
            const SizedBox(width: 10),
            TextButton(onPressed: () => _showHistory(context), child: Text('History (${history.length})')),
          ],
        ]),
    ]);
  }

  Widget _health() {
    final soh = n(car.status['soh']), fix = car.cal['soh'], h = asMap(analysis?['health']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Health', style: tTitle.copyWith(fontSize: 15)),
      const SizedBox(height: 6),
      _pct('The BMS says', n(h?['bms']) ?? n(car.pack?['soh'])),
      _pct('Expected for its age and use', n(h?['expected'])),
      _pct('Really measured', n(h?['measured'])),
      _pct('The customer\'s app says', soh),
      if ('${h?['basis'] ?? ''}'.isNotEmpty) Hint('Expected: ${h!['basis']}'),
      if (n(h?['cycles']) != null || n(h?['years_left']) != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: StatGrid([
            Stat('Full cycles', n(h?['cycles']) == null ? '—' : f0(n(h!['cycles'])!), ''),
            Stat('Used a day', n(h?['used_per_day']) == null ? '—' : f0(n(h!['used_per_day'])!), '%'),
            Stat('Years left', n(h?['years_left']) == null ? '—' : f0(n(h!['years_left'])!), 'est.'),
          ]),
        ),
      if (fix != null) ...[
        KV('Health corrected by you', '${f0(fix.value)}%', color: C.blue),
        Text('${fix.reason}${fix.at == null ? '' : ' · ${dateTimeLabel(fix.at!)}'}', style: tSmall),
      ],
    ]);
  }

  static Widget _pct(String label, double? v) => KV(label, v == null ? 'not known yet' : '${f0(v)}%');

  static Widget _bar(String label, double v, double top, Color c) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(label, style: tSmall)),
            Text('${f0(v)} Ah', style: numStyle(15)),
          ]),
          const SizedBox(height: 4),
          Meter(v / top, color: c, height: 8),
        ]),
      );

  void _showHistory(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: C.card,
        showDragHandle: true,
        builder: (_) => SafeArea(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
            Text('Corrections', style: tTitle),
            for (final h in history)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                    '${h['field'] == 'soh' ? 'Health' : 'Capacity'}: '
                    '${h['value'] == null ? 'correction removed' : '${h['value']}${h['field'] == 'soh' ? '%' : ' Ah'}'}',
                    style: tBody),
                subtitle: Text(
                    'Measured ${h['measured'] ?? '—'} · ${h['reason'] ?? ''}'
                    '${asTime(h['t']) == null ? '' : ' · ${dateTimeLabel(asTime(h['t'])!)}'}',
                    style: tSmall),
              ),
          ]),
        ),
      );

  Future<void> _correct(BuildContext context) async {
    final done = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _CorrectDialog(car));
    if (done == null) return;
    onChanged();
    if (context.mounted) {
      toast(context, done['told'] == true ? 'Saved. The customer gets a message with both values.' : 'Saved.');
    }
  }
}

class _CorrectDialog extends StatefulWidget {
  final Car car;
  const _CorrectDialog(this.car);
  @override
  State<_CorrectDialog> createState() => _CorrectDialogState();
}

class _CorrectDialogState extends State<_CorrectDialog> {
  String field = 'soh';
  final value = TextEditingController(), reason = TextEditingController();
  String? err;
  bool busy = false;

  @override
  void dispose() {
    value.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> _save({bool remove = false}) async {
    final v = parseNum(value.text);
    if (!remove && v == null) {
      setState(() => err = 'Enter the new value');
      return;
    }
    if (reason.text.trim().length < 5) {
      setState(() => err = 'Write the reason (the customer sees it)');
      return;
    }
    setState(() {
      busy = true;
      err = null;
    });
    try {
      final r = await Api.I.calibrate(widget.car.id, field, remove ? null : v, reason.text.trim());
      if (mounted) Navigator.pop(context, r);
    } catch (e) {
      if (mounted) {
        setState(() {
          err = '$e';
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = field == 'soh' ? '%' : 'Ah';
    final measured = n(widget.car.status[field]);
    return AlertDialog(
      backgroundColor: C.card,
      title: Text('Correct a health value', style: tTitle),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'soh', label: Text('Health')), ButtonSegment(value: 'capacity_ah', label: Text('Capacity'))],
            selected: {field},
            onSelectionChanged: busy ? null : (v) => setState(() => field = v.first),
          ),
          const SizedBox(height: 12),
          Text('Measured by the app: ${measured == null ? 'nothing yet' : '${f0(measured)} $unit'}', style: tSmall),
          const SizedBox(height: 12),
          NumField(value, 'Corrected value ($unit)'),
          TextIn(reason, 'Reason', hint: 'e.g. Capacity test at the workshop'),
          const Hint('The measured value and your reason are kept. The customer gets a message with both values.'),
          if (err != null) Hint(err!, color: C.danger, icon: Icons.error_outline),
        ]),
      ),
      actions: [
        if (widget.car.cal[field] != null)
          TextButton(onPressed: busy ? null : () => _save(remove: true), child: const Text('Remove correction')),
        TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: busy ? null : _save, child: Text(busy ? 'Saving…' : 'Save')),
      ],
    );
  }
}
