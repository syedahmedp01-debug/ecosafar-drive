import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../logic/engine.dart';
import '../../bms/jk_protocol.dart';
import '../../core/format.dart';
import '../../core/mathx.dart';
import '../../logic/battery_book.dart';
import '../../logic/insights.dart' show isHighIr;
import '../drive/design.dart';
import '../drive/plots.dart';

class CellsPage extends StatelessWidget {
  const CellsPage({super.key});
  @override
  Widget build(BuildContext context) => const SubPage(title: 'Cells', children: [LiveCells(), CellsByPercent(), IrByPercent()]);
}

/// Colour of a cell that is [mv] above (+) or below (-) the middle of its pack. Grey in the middle.
Color cellTone(double mv, double full) {
  final k = clampD(mv / full, -1, 1);
  final mid = C.dark ? const Color(0xFF33485A) : const Color(0xFFD5DEE4);
  return Color.lerp(mid, k < 0 ? Hue.mBlue : Hue.mAmber, k.abs())!;
}

// ---------------------------------------------------------------- now

enum _Show { volt, diff, ir }

/// The 24 cells right now: voltage, distance from the middle, or resistance.
class LiveCells extends StatefulWidget {
  const LiveCells({super.key});
  @override
  State<LiveCells> createState() => _LiveCellsState();
}

class _LiveCellsState extends State<LiveCells> {
  _Show show = _Show.diff;
  int? sel;

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return LiveBuilder(
      also: Listenable.merge([a.bms, a.cloud]),
      builder: (context) {
        final e = a.engine, local = a.bms.last, d = local ?? a.cloud.batteryData;
        if (d == null) return const Panel(title: 'Cells now', child: Blank(Icons.battery_unknown, 'Shown as soon as the car is on and near this phone.'));
        final ir = e.cellIrMilli, n = d.cells.length;
        final mid = median(d.cells);
        final s = sel != null && sel! < n ? sel : null;
        final vals = switch (show) {
          _Show.volt => d.cells,
          _Show.diff => [for (final v in d.cells) (v - mid) * 1000],
          _Show.ir => ir.length == n ? ir : List.filled(n, 0.0),
        };
        final m = median(ir);
        final spread = d.deltaMv;
        return Panel(
          title: 'Cells now',
          sub: local == null
              ? 'Reported ${ago(d.t)}'
              : (spread < 10 ? 'Well balanced, ${f0(spread)} mV between the highest and the lowest' : '${f0(spread)} mV between the highest (${d.maxIdx + 1}) and the lowest (${d.minIdx + 1})'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Choice<_Show>(
                items: const {_Show.diff: 'Difference', _Show.volt: 'Voltage', _Show.ir: 'Resistance'}, value: show, onChanged: (v) => setState(() => show = v)),
            const SizedBox(height: 14),
            SizedBox(
              height: 22,
              child: Text(
                  s == null
                      ? switch (show) {
                          _Show.diff => 'mV above or below the middle cell',
                          _Show.volt => 'Volt, middle cell ${f3(mid)}',
                          _Show.ir => ir.isEmpty ? 'Measured while driving, at quick changes of the current' : 'Milliohm, middle cell ${f2(m)}',
                        }
                      : 'Cell ${s + 1}: ${f3(d.cells[s])} V, ${vals.isEmpty ? '' : '${d.cells[s] >= mid ? '+' : '−'}${f1((d.cells[s] - mid).abs() * 1000)} mV'}${ir.length == n ? ', ${f2(ir[s])} mΩ' : ''}',
                  style: s == null ? dSub : dBody.copyWith(fontWeight: FontWeight.w600)),
            ),
            LayoutBuilder(builder: (context, box) {
              void hit(Offset p) => setState(() => sel = (p.dx / box.maxWidth * n).floor().clamp(0, n - 1));
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (x) => hit(x.localPosition),
                onHorizontalDragUpdate: (x) => hit(x.localPosition),
                child: CustomPaint(
                  size: Size(box.maxWidth, 168),
                  painter: _CellsPainter(vals, show, d.minIdx, d.maxIdx, s, {if (show == _Show.ir) for (var i = 0; i < n; i++) if (ir.length == n && isHighIr(ir[i], m)) i}, C.dark, d.balancing != 0),
                ),
              );
            }),
            const SizedBox(height: 10),
            Wrap(spacing: 14, runSpacing: 6, children: [
              if (show != _Show.ir) ...[
                Row(mainAxisSize: MainAxisSize.min, children: [Dot(Hue.mAmber), const SizedBox(width: 6), Text('Highest', style: dTiny)]),
                Row(mainAxisSize: MainAxisSize.min, children: [Dot(Hue.mBlue), const SizedBox(width: 6), Text('Lowest', style: dTiny)]),
              ],
              if (d.balancing != 0)
                Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.balance, size: 15, color: Hue.mGreen), const SizedBox(width: 5), Text('Balancing with ${f2(d.balanceCurrent.abs())} A', style: dTiny)]),
            ]),
            if (e.weakestCell != null)
              Note('When the battery is nearly empty, cell ${e.weakestCell! + 1} is the lowest ${f0(e.weakestShare * 100)}% of the time.', icon: Icons.visibility_outlined, color: Hue.mAmber),
          ]),
        );
      },
    );
  }
}

class _CellsPainter extends CustomPainter {
  final List<double> v;
  final _Show show;
  final int lo, hi;
  final int? sel;
  final Set<int> bad;
  final bool dark, bal;
  _CellsPainter(this.v, this.show, this.lo, this.hi, this.sel, this.bad, this.dark, this.bal);

  @override
  void paint(Canvas canvas, Size size) {
    final n = v.length;
    if (n == 0) return;
    final w = size.width / n, h = size.height - 18;
    final back = Paint()..color = Hue.well;
    double a, b; // axis range
    if (show == _Show.diff) {
      final m = math.max(5.0, v.map((x) => x.abs()).reduce(math.max) * 1.12);
      a = -m;
      b = m;
    } else if (show == _Show.volt) {
      final x0 = v.reduce(math.min), x1 = v.reduce(math.max), pad = math.max(0.010, (x1 - x0) * 0.6);
      a = x0 - pad;
      b = x1 + pad * 0.3;
    } else {
      a = 0;
      b = math.max(0.5, v.reduce(math.max) * 1.12);
    }
    double y(double x) => h - (x - a) / (b - a) * h;
    final base = show == _Show.diff ? y(0) : h;
    for (var i = 0; i < n; i++) {
      final r = Rect.fromLTWH(i * w + 1.2, 0, w - 2.4, h);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)), back);
      final c = show == _Show.ir
          ? (bad.contains(i) ? Hue.mRed : Hue.mViolet)
          : (i == hi ? Hue.mAmber : (i == lo ? Hue.mBlue : (dark ? const Color(0xFF6B8494) : const Color(0xFF93A7B3))));
      final t = y(v[i]);
      var bar = Rect.fromLTRB(r.left, math.min(t, base), r.right, math.max(t, base));
      if (bar.height < 2) bar = Rect.fromLTWH(r.left, base - 1, r.width, 2);
      canvas.drawRRect(RRect.fromRectAndRadius(bar, const Radius.circular(2)), Paint()..color = sel == null || sel == i ? c : c.withValues(alpha: 0.55));
      if (sel == i) {
        canvas.drawRRect(RRect.fromRectAndRadius(r.inflate(0.6), const Radius.circular(3)), Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = C.text);
      }
      if ((i + 1) % 4 == 0 || i == 0 || i == sel) {
        final p = TextPainter(text: TextSpan(text: '${i + 1}', style: dTiny.copyWith(fontSize: 10.5, color: i == sel ? C.text : C.muted)), textDirection: TextDirection.ltr)..layout();
        p.paint(canvas, Offset(r.center.dx - p.width / 2, h + 4));
        p.dispose();
      }
    }
    if (show == _Show.diff) canvas.drawRect(Rect.fromLTWH(0, base - 0.5, size.width, 1), Paint()..color = C.muted);
  }

  @override
  bool shouldRepaint(_CellsPainter o) => true;
}

// ---------------------------------------------------------------- at every percent

/// All cells at every percent of charge that was seen so far.
class CellsByPercent extends StatefulWidget {
  const CellsByPercent({super.key});
  @override
  State<CellsByPercent> createState() => _CellsByPercentState();
}

class _CellsByPercentState extends State<CellsByPercent> {
  List<CellRow>? rows;
  int? pct;
  int cell = -1;
  bool ir = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await AppState.I.engine.book.cellsByPercent();
    if (mounted) {
      setState(() {
        rows = r;
        if (r.isNotEmpty) pct ??= r.map((x) => x.soc).reduce((a, b) => ((a - 50).abs() < (b - 50).abs()) ? a : b);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = rows;
    const title = 'Every cell at every percent';
    if (all == null) return const Panel(title: title, child: SizedBox(height: 80, child: Center(child: CircularProgressIndicator())));
    if (all.isEmpty) {
      return const Panel(title: title, child: Blank(Icons.grid_on, 'All 24 cells are stored once at each percent, with their resistance. The table fills by itself while you drive and charge.'));
    }
    final by = {for (final r in all) r.soc: r};
    final n = all.map((r) => r.v.length).reduce(math.max);
    final mids = {for (final r in all) r.soc: median(ir ? r.ir : r.v)};
    // colours cover what most cells do; the few beyond that are simply at the end of the scale
    final dev = <double>[
      for (final r in all)
        for (final v in ir ? r.ir : r.v) ((v - mids[r.soc]!) * (ir ? 1 : 1000)).abs()
    ];
    final full = math.max(ir ? 0.05 : 3.0, dev.isEmpty ? 1.0 : percentile(dev, 96));
    final near = by[pct];
    final sorted = near == null ? const <int>[] : (List.generate((ir ? near.ir : near.v).length, (i) => i)..sort((x, y) => (ir ? near.ir : near.v)[x].compareTo((ir ? near.ir : near.v)[y])));
    return Panel(
      title: title,
      sub: '${all.length} of 101 percent steps stored so far',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Choice<bool>(items: const {false: 'Voltage', true: 'Resistance'}, value: ir, onChanged: (v) => setState(() => ir = v)),
        const SizedBox(height: 14),
        HeatGrid(
          rows: n,
          cols: 101,
          rowHeight: 9.5,
          left: 24,
          rowName: (r) => (r + 1) % 4 == 0 || r == 0 ? '${r + 1}' : '',
          colName: (c) => c % 20 == 0 ? '$c%' : null,
          color: (r, c) {
            final row = by[c];
            final list = row == null ? null : (ir ? row.ir : row.v);
            if (list == null || r >= list.length) return null;
            return cellTone((list[r] - mids[c]!) * (ir ? 1 : 1000), full);
          },
          selected: pct == null ? null : (cell, pct!),
          onTap: (r, c) => setState(() {
            cell = r;
            pct = by.containsKey(c) ? c : (by.keys.toList()..sort((x, y) => (x - c).abs().compareTo((y - c).abs()))).first;
          }),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Text(ir ? '−${f2(full)} mΩ' : '−${f0(full)} mV', style: dTiny),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 7,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: LinearGradient(colors: [cellTone(-full, full), cellTone(0, full), cellTone(full, full)])),
            ),
          ),
          const SizedBox(width: 8),
          Text(ir ? '+${f2(full)} mΩ' : '+${f0(full)} mV', style: dTiny),
        ]),
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('Colour: distance from the middle cell at that percent. Tap a column.', style: dTiny)),
        if (near != null && sorted.isNotEmpty) ...[
          Divider(height: 26, color: Hue.rim),
          Text('At ${near.soc}%${cell >= 0 && cell < near.v.length ? ', cell ${cell + 1}: ${ir && cell < near.ir.length ? '${f2(near.ir[cell])} mΩ' : '${f3(near.v[cell])} V'}' : ''}', style: dTitle),
          const SizedBox(height: 3),
          Text('${dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(near.t))}, ${f0(near.i.abs())} A ${near.i > 0.5 ? 'going in' : 'going out'}${near.temp == null ? '' : ', ${f0(near.temp!)} °C'}', style: dSub),
          const SizedBox(height: 12),
          Figs(ir
              ? [
                  Fig('Highest, cell ${sorted.last + 1}', f2(near.ir[sorted.last]), unit: 'mΩ', size: 18),
                  Fig('Middle', f2(mids[near.soc]!), unit: 'mΩ', size: 18),
                  Fig('Lowest, cell ${sorted.first + 1}', f2(near.ir[sorted.first]), unit: 'mΩ', size: 18),
                ]
              : [
                  Fig('Highest, cell ${sorted.last + 1}', f3(near.hi), unit: 'V', size: 18),
                  Fig('Lowest, cell ${sorted.first + 1}', f3(near.lo), unit: 'V', size: 18),
                  Fig('Between them', f0((near.hi - near.lo) * 1000), unit: 'mV', size: 18),
                ]),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => go(context, PercentHistoryPage(near.soc)),
                child: Text('How the cells changed at ${near.soc}%')),
          ),
        ],
      ]),
    );
  }
}

/// The same percent over time: does a cell drift away from the others?
class PercentHistoryPage extends StatelessWidget {
  final int soc;
  const PercentHistoryPage(this.soc, {super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder<List<CellRow>>(
        future: AppState.I.engine.book.historyAt(soc),
        builder: (context, snap) {
          final all = (snap.data ?? const <CellRow>[]).where((r) => r.v.length > 1 && r.i.abs() < 60).toList().reversed.toList();
          return SubPage(title: 'Cells at $soc%', children: [
            Panel(
              title: 'Difference between the cells',
              child: all.length < 2
                  ? const Blank(Icons.show_chart, 'The curve needs this percent on at least two occasions.')
                  : Plot(clock: true, fy: f0, zero: true, idle: 'mV between highest and lowest', series: [
                      Serie('Spread', Hue.mBlue, [for (final r in all) r.t.toDouble()], [for (final r in all) (r.hi - r.lo) * 1000], fill: true)
                    ]),
            ),
            Panel(
              title: 'Each time',
              child: Column(children: [
                for (final r in all.reversed.take(40))
                  Line(dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(r.t)), '${f0((r.hi - r.lo) * 1000)} mV',
                      sub: 'Lowest cell ${r.v.indexOf(r.lo) + 1}: ${f3(r.lo)} V, highest ${r.v.indexOf(r.hi) + 1}: ${f3(r.hi)} V, ${f0(r.i)} A'),
              ]),
            ),
          ]);
        },
      );
}

// ---------------------------------------------------------------- resistance

/// Pack resistance over the charge, from load steps while driving.
class IrByPercent extends StatefulWidget {
  const IrByPercent({super.key});
  @override
  State<IrByPercent> createState() => _IrByPercentState();
}

class _IrByPercentState extends State<IrByPercent> {
  late final Future<List<IrAtSoc>> _f = AppState.I.engine.irByPercent();
  @override
  Widget build(BuildContext context) => FutureBuilder<List<IrAtSoc>>(
        future: _f,
        builder: (context, snap) {
          final e = AppState.I.engine, r = snap.data ?? const <IrAtSoc>[];
          return Panel(
            title: 'Resistance at every percent',
            sub: e.packIrMilli == null ? null : 'Whole pack now ${f1(e.packIrMilli!)} mΩ at 25 °C, with bars, BMS and cables',
            child: r.length < 4
                ? Blank(Icons.show_chart, e.ir.isEmpty ? 'Measured from quick changes of the current while driving.' : '${e.ir.length} measurements so far, more percent steps are needed for the curve.')
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Plot(
                      series: [Serie('Pack', Hue.mViolet, [for (final x in r) x.soc.toDouble()], [for (final x in r) x.pack])],
                      fx: (v) => '${f0(v)}%',
                      fy: f1,
                      idle: 'Milliohm at 25 °C',
                    ),
                    const Note('Lithium iron phosphate has more resistance near empty: that is why the car feels weaker there. '
                        'A slow rise over months is ageing, a sudden one is usually a loose bolt.'),
                  ]),
          );
        },
      );
}

/// Small helper for other pages: the pack as 24 coloured bars.
class CellStrip extends StatelessWidget {
  final BmsData d;
  final double height;
  const CellStrip(this.d, {super.key, this.height = 30});
  @override
  Widget build(BuildContext context) {
    final mid = median(d.cells), full = math.max(4.0, d.deltaMv * 0.6);
    return SizedBox(
      height: height,
      child: Row(children: [
        for (final v in d.cells)
          Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 1), decoration: BoxDecoration(color: cellTone((v - mid) * 1000, full), borderRadius: BorderRadius.circular(2.5)))),
      ]),
    );
  }
}

