import 'package:flutter/material.dart';

import '../analysis.dart';
import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';
import '../widgets/sections.dart';
import '../widgets/time_chart.dart';

/// Cell voltage and resistance at every percent of charge. Slide along the chart to see all cells
/// at that percent.
class SocMapPanel extends StatefulWidget {
  final String vehicle;
  final int version;
  const SocMapPanel({super.key, required this.vehicle, required this.version});
  @override
  State<SocMapPanel> createState() => _SocMapPanelState();
}

class _SocMapPanelState extends State<SocMapPanel> {
  // kept while the app runs: opening the section again does not load it again
  static final Map<String, ({DateTime at, SocMap map})> _kept = {};
  SocMap? map;
  String? err;
  int show = 0; // 0 voltage, 1 resistance, 2 each cell
  int? at; // chosen percent
  bool table = false;

  @override
  void initState() {
    super.initState();
    map = _kept[widget.vehicle]?.map;
    final old = _kept[widget.vehicle];
    if (widget.version >= 7 && (old == null || DateTime.now().difference(old.at).inMinutes >= 10)) _load();
  }

  Future<void> _load() async {
    if (err != null) setState(() => err = null);
    try {
      final m = await Api.I.socMap(widget.vehicle);
      _kept[widget.vehicle] = (at: DateTime.now(), map: m);
      if (mounted) setState(() => map = m);
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.version < 7) return const NeedServer('Cells by battery %');
    final m = map;
    if (m == null) {
      return err == null
          ? const SizedBox(height: 240, child: Center(child: CircularProgressIndicator()))
          : Column(children: [
              Hint(err!, color: C.warn, icon: Icons.cloud_off_outlined),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ]);
    }
    if (m.rows.isEmpty) return const EmptyNote(Icons.battery_unknown_outlined, 'No readings by battery % yet.');
    final row = m.nearest(at ?? m.rows.last.soc);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (i, s) in ['Cell voltage', 'Resistance', 'Weak cells'].indexed)
            Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: Text(s), selected: show == i, onSelected: (_) => setState(() => show = i))),
        ]),
      ),
      const SizedBox(height: 10),
      if (show == 2)
        _weak(m)
      else ...[
        TimeChart(
          show == 0
              ? [ChartLine('Highest cell', kLineB, m.line((r) => r.hi)), ChartLine('Lowest cell', kLineA, m.line((r) => r.lo))]
              : [ChartLine('Highest cell', kLineB, m.line((r) => r.irMax)), ChartLine('Average cell', kLineA, m.line((r) => r.irAvg))],
          unit: show == 0 ? 'V' : 'mΩ',
          decimals: show == 0 ? 3 : 2,
          minX: 0,
          maxX: 100,
          xText: (x) => '${f0(x)}%',
          onTime: (x) {
            if (x != null) setState(() => at = x.round());
          },
        ),
        const SizedBox(height: 12),
        Text('At ${row.soc}%', style: tTitle),
        Text(
            [
              if (row.at != null) dateTimeLabel(row.at!),
              if (row.amps != null) row.amps!.abs() < 1 ? 'at rest' : '${f0(row.amps!.abs())} A ${row.amps! > 0 ? 'charging' : 'driving'}',
              if (row.temp != null) '${f0(row.temp!)} °C',
              if (row.shown != null && row.shown != row.soc) 'the BMS showed ${row.shown}%',
              '${f0(((row.hi ?? 0) - (row.lo ?? 0)) * 1000)} mV apart',
            ].join(' · '),
            style: tSmall),
        const SizedBox(height: 8),
        _cells(row),
        TextButton(onPressed: () => setState(() => table = !table), child: Text(table ? 'Hide the table' : 'Show as a table')),
        if (table) _table(m),
      ],
      Text(m.note, style: tSmall),
    ]);
  }

  /// All cells at one percent. The lowest and the highest are marked.
  Widget _cells(SocRow r) {
    final v = show == 0 ? r.cells : r.ir;
    if (v == null) {
      return Hint(show == 0
          ? 'Only the lowest (${f3(r.lo ?? 0)} V) and highest (${f3(r.hi ?? 0)} V) cell were saved here. Newer readings keep every cell.'
          : 'No resistance was saved at this percent yet.');
    }
    final known = [for (final x in v) if (x != null) x];
    if (known.isEmpty) return const SizedBox();
    final lo = known.reduce((a, b) => a < b ? a : b), hi = known.reduce((a, b) => a > b ? a : b);
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      childAspectRatio: 1.75,
      children: [
        for (final (i, x) in v.indexed)
          Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: C.card2,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: lo == hi ? C.line : (x == hi ? kLineB : (x == lo ? kLineA : C.line)), width: x == hi || x == lo ? 1.5 : 1),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${i + 1}${lo != hi && x == hi ? ' high' : (lo != hi && x == lo ? ' low' : '')}', style: tSmall.copyWith(fontSize: 11)),
              Text(x == null ? '—' : (show == 0 ? f3(x) : f2(x)), style: numStyle(14)),
            ]),
          ),
      ],
    );
  }

  Widget _table(SocMap m) => MoreList(
        m.rows.reversed.toList(),
        (r) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 48, child: Text('${r.soc}%', style: numStyle(14))),
            Expanded(child: Text(r.lo == null ? '—' : '${f3(r.lo!)}–${f3(r.hi!)} V', style: tSmall.copyWith(color: C.text))),
            Text(r.irAvg == null ? '—' : '${f2(r.irAvg!)} mΩ', style: tSmall),
          ]),
        ),
        step: 10,
      );

  /// A weak cell is low when nearly empty; a cell that is high when nearly full ends the charge early.
  Widget _weak(SocMap m) {
    final l = [...m.cells]..sort((a, b) => b.worst.compareTo(a.worst));
    if (l.isEmpty) return const EmptyNote(Icons.grid_view_outlined, 'Needs readings of every cell. They start with this server version.');
    String mv(double? x) => x == null ? '—' : '${x > 0 ? '+' : ''}${f0(x)} mV';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Each cell against the middle cell, biggest difference first', style: tSmall),
      const SizedBox(height: 8),
      Row(children: [
        SizedBox(width: 64, child: Text('CELL', style: tLabel)),
        Expanded(child: Text('BELOW 20%', style: tLabel)),
        Expanded(child: Text('ABOVE 95%', style: tLabel)),
        Expanded(child: Text('RESISTANCE', style: tLabel)),
      ]),
      MoreList(
        l,
        (c) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            SizedBox(width: 64, child: Text('${c.cell}', style: numStyle(15))),
            Expanded(child: Text(mv(c.low), style: tBody.copyWith(color: (c.low ?? 0) < -30 ? C.danger : null))),
            Expanded(child: Text(mv(c.high), style: tBody.copyWith(color: (c.high ?? 0) > 30 ? C.danger : null))),
            Expanded(child: Text(c.ir == null ? '—' : '${f2(c.ir!)} mΩ', style: tBody)),
          ]),
        ),
        step: 8,
      ),
      const Hint('Low below 20%: this cell runs empty first. High above 95%: this cell stops the charge before the others are full.'),
    ]);
  }
}
