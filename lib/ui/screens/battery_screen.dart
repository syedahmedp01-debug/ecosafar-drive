import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../bms/bms_service.dart';
import '../../bms/jk_protocol.dart';
import '../../core/format.dart';
import '../../core/mathx.dart';
import '../../core/theme.dart';
import '../../logic/engine.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

/// Battery tab, laid out like the JK app: live cells, health, BMS settings.
class BatteryScreen extends StatelessWidget {
  const BatteryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(children: [Text('Battery', style: tHeader)]),
        ),
        const TabBar(
          indicatorColor: C.green,
          labelColor: C.text,
          unselectedLabelColor: C.muted,
          dividerColor: C.line,
          labelStyle: TextStyle(fontFamily: kFont, fontWeight: FontWeight.w700, fontSize: 14.5),
          tabs: [Tab(text: 'Live'), Tab(text: 'Health'), Tab(text: 'BMS settings')],
        ),
        const Expanded(child: TabBarView(children: [_Live(), _Health(), _Params()])),
      ]),
    );
  }
}

// ---------------------------------------------------------------- live

class _Live extends StatelessWidget {
  const _Live();

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: Listenable.merge([a.bms, a.cloud]),
      builder: (context, _) {
        // not connected to the car: the pack as the car's other phone last reported it
        final local = a.bms.last;
        final d = local ?? a.cloud.batteryData;
        if (d == null) {
          return ListView(padding: const EdgeInsets.all(16), children: [
            Box(child: EmptyNote(Icons.bluetooth_searching, a.bms.status)),
          ]);
        }
        final fromCloud = local == null;
        final info = a.bms.info;
        final ci = a.cloud.battery?['info'] is Map ? (a.cloud.battery!['info'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
        return ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 24), children: [
          if (fromCloud)
            Box(
              accent: C.blue,
              child: Hint(
                  'This phone is not connected to the car. Last reading from the cloud, ${ago(d.t)}'
                  '${a.cloud.fromOtherPhone ? ', reported by ${a.cloud.via}' : ''}.',
                  color: C.blue,
                  icon: Icons.cloud_outlined),
            ),
          Box(
            title: 'Pack',
            child: Column(children: [
              StatGrid([
                Stat('Voltage', f2(d.voltage), 'V'),
                Stat('Current', f1(d.current), 'A', color: d.current >= 0 ? C.green : C.blue),
                Stat('Power', f2(d.powerKw), 'kW'),
                Stat('SOC', '${d.soc}', '%', color: C.green),
                Stat('Remaining', f1(d.remainingAh), 'Ah'),
                Stat('Capacity', f0(d.nominalAh), 'Ah'),
                Stat('Cycles', '${d.cycles}', ''),
                Stat('Cycle capacity', thousands(d.cycleAh), 'Ah'),
                Stat('SOH (BMS)', '${d.soh}', '%'),
              ]),
              const SizedBox(height: 14),
              Wrap(spacing: 6, runSpacing: 6, children: [
                Pill(d.chargeOn ? 'Charge ON' : 'Charge OFF', color: d.chargeOn ? C.green : C.danger),
                Pill(d.dischargeOn ? 'Discharge ON' : 'Discharge OFF', color: d.dischargeOn ? C.green : C.danger),
                Pill(d.balancing != 0 ? 'Balancing ${f2(d.balanceCurrent.abs())} A' : 'Balancer idle',
                    color: d.balancing != 0 ? C.warn : C.muted),
                if (d.precharging) const Pill('Pre-charging', color: C.blue),
                if (d.heating) const Pill('Heating', color: C.warn),
              ]),
            ]),
          ),
          _Cells(d),
          Box(
            title: 'Temperatures',
            child: Column(children: [
              StatGrid([
                for (var i = 0; i < d.temps.length; i++)
                  Stat('Battery T${i + 1}', d.temps[i] == null ? 'N/A' : f1(d.temps[i]!), d.temps[i] == null ? '' : '°C',
                      color: d.temps[i] == null ? C.faint : null),
                Stat('BMS MOSFET', f1(d.mosTemp), '°C', color: d.mosTemp > 70 ? C.danger : null),
              ]),
              if (d.noTempSensor && !d.demo)
                const Hint('No battery sensor is reading (-40 °C / N/A). Check the NTC plug is in the T1/T2 port and '
                    'that "Disable battery temperature" is off.', color: C.warn, icon: Icons.warning_amber_rounded),
            ]),
          ),
          Box(
            title: 'Alarms',
            child: d.alarmNames.isEmpty
                ? const EmptyNote(Icons.verified_outlined, 'No alarms. All protections are normal.')
                : Column(children: [
                    for (final b in d.alarmBits)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          Icon(kInfoAlarmBits.contains(b) ? Icons.info_outline : Icons.error_outline,
                              color: kInfoAlarmBits.contains(b) ? C.blue : C.danger, size: 18),
                          const SizedBox(width: 8),
                          Expanded(child: Text(kJkAlarms[b], style: tBody)),
                        ]),
                      ),
                  ]),
          ),
          Box(
            title: 'Device',
            child: Column(children: [
              if (fromCloud) ...[
                KV('Model', '${ci['model'] ?? '—'}'),
                KV('Hardware / software', ci.isEmpty ? '—' : '${ci['hw'] ?? ''} / ${ci['sw'] ?? ''}'),
                if ('${ci['serial'] ?? ''}'.isNotEmpty) KV('Serial', '${ci['serial']}'),
              ] else ...[
                KV('Model', info?.model ?? '—'),
                KV('Hardware / software', info == null ? '—' : '${info.hardware} / ${info.software}'),
                KV('Bluetooth name', a.bms.deviceName),
                if ((info?.serial ?? '').isNotEmpty) KV('Serial', info!.serial),
                if (info != null) KV('Power-on count', '${info.powerOnCount}'),
              ],
              KV('BMS running time', d.runtimeS > 0 ? dur(Duration(seconds: d.runtimeS)) : '—'),
              if (!fromCloud)
                KV('Data layout', a.bms.layout == JkLayout.s32 ? 'JK02 32-cell' : (a.bms.layout == JkLayout.s24 ? 'JK02 24-cell' : 'detecting')),
            ]),
          ),
        ]);
      },
    );
  }
}

class _Cells extends StatelessWidget {
  final BmsData d;
  const _Cells(this.d);

  @override
  Widget build(BuildContext context) {
    final lo = d.minCell, hi = d.maxCell;
    final span = math.max(0.01, hi - lo);
    final deltaColor = d.deltaMv > 50 ? C.danger : (d.deltaMv > 20 ? C.warn : C.green);
    return Box(
      title: '${d.cells.length} cells',
      trailing: Pill('Δ ${f0(d.deltaMv)} mV', color: deltaColor),
      child: Column(children: [
        StatGrid([
          Stat('Highest', f3(hi), 'V', size: 18, color: C.green),
          Stat('Lowest', f3(lo), 'V', size: 18, color: C.blue),
          Stat('Average', f3(d.avgCell), 'V', size: 18),
        ]),
        const SizedBox(height: 14),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.45,
          children: [
            for (var i = 0; i < d.cells.length; i++)
              _CellTile(
                n: i + 1,
                v: d.cells[i],
                frac: (d.cells[i] - lo) / span,
                isMax: i == d.maxIdx,
                isMin: i == d.minIdx,
                warn: (d.wireWarnings >> i) & 1 == 1,
                res: i < d.wireRes.length ? d.wireRes[i] : null,
              ),
          ],
        ),
        const Hint('Bar = position between the lowest and highest cell. Number under it = balance-wire resistance (Ω).'),
      ]),
    );
  }
}

class _CellTile extends StatelessWidget {
  final int n;
  final double v, frac;
  final bool isMax, isMin, warn;
  final double? res;
  const _CellTile({required this.n, required this.v, required this.frac, required this.isMax, required this.isMin, required this.warn, this.res});

  @override
  Widget build(BuildContext context) {
    final c = isMax ? C.green : (isMin ? C.blue : C.muted);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: BoxDecoration(
        color: C.bg2,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: warn ? C.warn : (isMax || isMin ? c.withValues(alpha: 0.7) : C.line), width: isMax || isMin || warn ? 1.4 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Row(children: [
          Text('$n', style: const TextStyle(fontFamily: kFont, color: C.faint, fontSize: 11)),
          const Spacer(),
          if (res != null) Text(res!.toStringAsFixed(3), style: const TextStyle(fontFamily: kFont, color: C.faint, fontSize: 9.5)),
        ]),
        Text(v.toStringAsFixed(3), style: numStyle(15.5, color: isMax || isMin ? c : C.text)),
        Meter(frac.isFinite ? frac.clamp(0.05, 1.0).toDouble() : 0.5, color: c, height: 4),
      ]),
    );
  }
}

// ---------------------------------------------------------------- health

class _Health extends StatelessWidget {
  const _Health();

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: Listenable.merge([a.engine, a.cloud]),
      builder: (context, _) {
        final e = a.engine, cfg = a.cfg;
        final soh = e.sohPct;
        final sohColor = soh == null ? C.muted : (soh >= 90 ? C.green : (soh >= 80 ? C.warn : C.danger));
        final cap = e.validCapPts;
        final t0 = cap.isEmpty ? 0 : cap.first['t'] as int;
        final capSpots = [for (final r in cap) FlSpot(((r['t'] as int) - t0) / 86400000.0, (r['ah'] as num).toDouble())];
        final irD = e.irDaily;
        final ir0 = irD.isEmpty ? DateTime.now() : irD.first.key;
        final irSpots = [for (final p in irD) FlSpot(p.key.difference(ir0).inDays.toDouble(), p.value)];
        final cellIr = e.cellIrMilli;
        final m = median(cellIr);
        final weak = <int>{for (var i = 0; i < cellIr.length; i++) if (Engine.isWeakCellIr(cellIr[i], m)) i};
        final days = e.daily.take(30).toList().reversed.toList();
        final deltas = [for (final r in days) ((r['max_delta'] as num?) ?? 0).toDouble()];
        final life = e.cyclesLeft;
        final perDay = e.cyclesPerDay;
        final ch = a.cloud.battery?['health'];
        final cloudHealth = e.d == null && ch is Map ? ch.cast<String, dynamic>() : null;
        String hv(String k, String Function(num) f) => cloudHealth?[k] is num ? f(cloudHealth![k] as num) : '—';
        return ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 24), children: [
          if (cloudHealth != null)
            Box(
              title: 'Measured by the car\'s other phone',
              accent: C.blue,
              child: StatGrid([
                Stat('Health', hv('soh', f0), '%', color: C.green),
                Stat('Capacity', hv('capacity_ah', f0), 'Ah'),
                Stat('Pack resistance', hv('ir_mohm', f1), 'mΩ'),
                Stat('Full cycles', hv('efc', f1), ''),
                Stat('Cycles left', hv('cycles_left', thousands), ''),
                Stat('Energy used', hv('out_kwh', f0), 'kWh'),
              ]),
            ),
          Box(
            title: 'State of health',
            child: Row(children: [
              GaugeRing(
                value: (soh ?? 0) / 100,
                size: 118,
                color: soh == null ? C.muted : sohColor,
                child: Text(soh == null ? '—' : '${f0(soh)}%', style: numStyle(28, color: sohColor, weight: FontWeight.w700)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.capacityAh == null ? 'Not measured yet' : '${f0(e.capacityAh!)} Ah of ${f0(cfg.ratedAh)} Ah',
                      style: tTitle),
                  const SizedBox(height: 4),
                  Text(
                      cap.isEmpty
                          ? 'Measured automatically after one deep cycle (full → about 10%, or about 10% → full).'
                          : 'Last: ${cap.last['method']}, ${dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(cap.last['t'] as int))}',
                      style: tSmall),
                  const SizedBox(height: 4),
                  Text('Accuracy about ±5%. Uses coulomb counting between voltage anchors.', style: tSmall),
                ]),
              ),
            ]),
          ),
          if (capSpots.length >= 2)
            Box(title: 'Measured capacity (Ah)', child: lineChart([capSpots], dots: true, bottom: (v) => 'd${v.round()}')),
          Box(
            title: 'Pack resistance (at 25 °C)',
            trailing: e.packIrMilli == null ? null : Pill('${f1(e.packIrMilli!)} mΩ', color: C.blue),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              irSpots.length >= 2
                  ? lineChart([irSpots], colors: const [C.blue], dots: true, bottom: (v) => 'd${v.round()}', left: (v) => f0(v))
                  : EmptyNote(Icons.show_chart,
                      e.ir.isEmpty ? 'Measured from quick load changes while driving.' : '${e.ir.length} measurements so far. The trend appears after 2 days.'),
              const Hint('Includes cells, busbars, BMS and cables, corrected to 25 °C. A slow rise over months is ageing. '
                  'A sudden jump usually means a loose bolt.'),
            ]),
          ),
          Box(
            title: 'Cell resistance (mΩ)',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              barChart(cellIr, [for (var i = 0; i < cellIr.length; i++) '${i + 1}'],
                  color: C.blue, highlight: weak, left: (v) => v.toStringAsFixed(1)),
              if (weak.isNotEmpty)
                Hint('Cell ${weak.map((i) => i + 1).join(', ')} is above 3 mΩ and more than 30% above the others. Check its busbar first.',
                    color: C.warn, icon: Icons.warning_amber_rounded)
              else if (cellIr.isNotEmpty)
                const Hint('All cells are fine. Small differences below 3 mΩ are normal (the reading includes busbars and balance wires).', color: C.green, icon: Icons.check_circle_outline),
            ]),
          ),
          Box(
            title: 'Cell balance · daily max spread at rest (mV)',
            child: barChart(deltas, [for (final r in days) dayLabel(dayFromKey(r['day'] as String))],
                color: C.teal, highlight: {for (var i = 0; i < deltas.length; i++) if (deltas[i] > cfg.deltaAlertMv) i}),
          ),
          Box(
            title: 'Cycle life',
            child: Column(children: [
              KV('BMS cycle count', e.d == null ? '—' : '${e.d!.cycles}'),
              KV('Full cycles measured by app', f1(e.efc)),
              KV('Energy delivered', '${thousands(e.totalOutWh / 1000, decimals: 1)} kWh'),
              KV('Regenerated', '${f1(e.totalRegenWh / 1000)} kWh', color: C.green),
              KV('Expected cycles left (to 80%)', thousands(life.cycles), color: C.green),
              KV('Your use', perDay > 0 ? '${f2(perDay)} cycles per day' : 'learning…'),
              if (perDay > 0)
                KV(
                    'Expected life left',
                    life.cycles / perDay / 365 > 15
                        ? '15+ years (calendar ageing limits it, not your use)'
                        : '≈ ${f1(life.cycles / perDay / 365)} years',
                    color: C.green),
              Hint(life.basis),
            ]),
          ),
          Box(
            title: 'Advice',
            child: Column(children: [
              for (final t in e.tips)
                Hint(t.text,
                    color: t.level >= 2 ? C.danger : (t.level == 1 ? C.warn : C.muted),
                    icon: t.level >= 1 ? Icons.warning_amber_rounded : Icons.lightbulb_outline),
            ]),
          ),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- BMS settings

class _Params extends StatefulWidget {
  const _Params();
  @override
  State<_Params> createState() => _ParamsState();
}

class _ParamsState extends State<_Params> {
  bool busy = false;

  Future<void> _edit(JkParam p, double cur) async {
    if (!await requireAdmin(context)) return;
    if (!mounted) return;
    final ctrl = TextEditingController(text: cur.toStringAsFixed(p.decimals));
    String? err;
    final val = await showDialog<double>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setS) {
        void go() {
          final x = parseNum(ctrl.text);
          final e = validateParam(p, x ?? double.nan, AppState.I.bms.settings?.values ?? {});
          if (e != null) {
            setS(() => err = e);
          } else {
            Navigator.pop(c, x);
          }
        }

        return AlertDialog(
          backgroundColor: C.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(p.label, style: tTitle),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (p.help.isNotEmpty) Text(p.help, style: tSmall),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: InputDecoration(
                labelText: 'New value (${p.unit})',
                helperText: 'Now ${cur.toStringAsFixed(p.decimals)} · allowed ${p.min.toStringAsFixed(p.decimals)}–${p.max.toStringAsFixed(p.decimals)}',
                errorText: err,
              ),
              onSubmitted: (_) => go(),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(onPressed: go, child: const Text('Write to BMS')),
          ],
        );
      }),
    );
    if (val == null || !mounted) return;
    setState(() => busy = true);
    final e = await AppState.I.bms.writeParam(p, val);
    if (!mounted) return;
    setState(() => busy = false);
    toast(context, e ?? '${p.label} set to ${val.toStringAsFixed(p.decimals)} ${p.unit}');
  }

  Future<void> _toggle(JkSwitch s, bool on) async {
    if (!await requireAdmin(context)) return;
    if (!mounted) return;
    if ((s.key == 'discharge' && !on) || (s.key == 'charge' && !on) || s.key == 'notemp') {
      final ok = await confirm(context, s.label, '${s.help}\n\nAre you sure?', yes: on ? 'Turn on' : 'Turn off', danger: true);
      if (!ok || !mounted) return;
    }
    setState(() => busy = true);
    final e = await AppState.I.bms.writeSwitch(s, on);
    if (!mounted) return;
    setState(() => busy = false);
    toast(context, e ?? '${s.label} ${on ? 'on' : 'off'}');
  }

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: Listenable.merge([a.bms, a.admin]),
      builder: (context, _) {
        final b = a.bms;
        final st = b.settings;
        if (b.state == LinkState.demo) {
          return ListView(padding: const EdgeInsets.all(16), children: const [
            Box(child: EmptyNote(Icons.play_circle_outline, 'BMS settings are not available in demo mode.')),
          ]);
        }
        if (st == null) {
          return ListView(padding: const EdgeInsets.all(16), children: [
            Box(
              child: EmptyNote(Icons.tune,
                  b.state == LinkState.connected ? 'Reading settings from the BMS…' : 'Connect to the BMS to see its settings.'),
            ),
          ]);
        }
        final groups = <String, List<JkParam>>{};
        for (final p in kJkParams) {
          if (st.values.containsKey(p.key)) (groups[p.group] ??= []).add(p);
        }
        return ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 24), children: [
          Row(children: [
            Icon(a.admin.unlocked ? Icons.lock_open : Icons.lock_outline, size: 16, color: a.admin.unlocked ? C.green : C.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(a.admin.unlocked ? 'Admin unlocked. Changes go straight to the BMS.' : 'Read-only. Changes need the admin password.',
                  style: tSmall),
            ),
            if (busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            IconButton(onPressed: b.refreshSettings, icon: const Icon(Icons.refresh, color: C.muted), tooltip: 'Read again'),
          ]),
          Text('Read ${ago(st.t)} · ${st.cellCount} cells configured', style: tSmall),
          const SizedBox(height: 10),
          Box(
            title: 'Switches',
            child: Column(children: [
              for (final s in kJkSwitches)
                if (st.switches.containsKey(s.key))
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(s.label, style: tBody),
                    subtitle: s.help.isEmpty ? null : Text(s.help, style: tSmall),
                    value: st.switches[s.key]!,
                    onChanged: busy ? null : (v) => _toggle(s, v),
                  ),
            ]),
          ),
          for (final g in groups.entries)
            Box(
              title: g.key,
              child: Column(children: [
                for (final p in g.value)
                  MergeSemantics(
                    child: Semantics(
                      button: !p.readOnly,
                      child: InkWell(
                        onTap: busy || p.readOnly ? null : () => _edit(p, st.values[p.key]!),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(children: [
                            Expanded(child: Text(p.label, style: tBody)),
                            Text('${st.values[p.key]!.toStringAsFixed(p.decimals)} ${p.unit}', style: numStyle(16)),
                            const SizedBox(width: 6),
                            Icon(p.readOnly ? Icons.lock_outline : Icons.edit_outlined, size: 16, color: C.faint),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          const Hint('Every change is checked against the related limits, sent to the BMS, then read back to confirm.'),
        ]);
      },
    );
  }
}
