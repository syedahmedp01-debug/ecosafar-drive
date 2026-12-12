import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api.dart';
import '../bms/jk_protocol.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets/charts.dart';
import '../ui/widgets/kit.dart';

Map<String, dynamic>? _map(Object? o) => o is Map ? o.cast<String, dynamic>() : null;

/// The car's battery as its phone last reported it: pack, every cell, temperatures, switches,
/// alarms, the BMS itself and the health measured by EcoSafar Drive.
class BatteryPanel extends StatelessWidget {
  final Map<String, dynamic>? battery;
  const BatteryPanel(this.battery, {super.key});

  @override
  Widget build(BuildContext context) {
    final b = battery;
    final d = b == null ? null : BmsData.fromSnapshot(b);
    if (b == null || d == null) {
      return const Box(
        title: 'Battery & cells',
        child: EmptyNote(Icons.battery_unknown_outlined,
            'No cell details yet. They arrive from EcoSafar Drive 2.7 while its phone is connected to the BMS.'),
      );
    }
    final lo = d.minCell, hi = d.maxCell;
    final span = math.max(0.01, hi - lo);
    final deltaColor = d.deltaMv > 50 ? C.danger : (d.deltaMv > 20 ? C.warn : C.green);
    final info = _map(b['info']) ?? const {};
    final h = _map(b['health']) ?? const {};
    final cellIr = [for (final v in (h['cell_ir'] is List ? h['cell_ir'] as List : const [])) n(v) ?? 0.0];
    final med = cellIr.isEmpty ? 0.0 : (List.of(cellIr)..sort())[cellIr.length ~/ 2];
    final weak = <int>{for (var i = 0; i < cellIr.length; i++) if (med > 0 && cellIr[i] > med * 1.3) i};
    String hv(String k, String Function(num) f) => n(h[k]) == null ? '—' : f(n(h[k])!);
    return Column(children: [
      Box(
        title: 'Battery',
        trailing: Text('read ${ago(d.t)}', style: tSmall),
        child: Column(children: [
          StatGrid([
            Stat('SOC', '${d.soc}', '%', color: C.green),
            Stat('Voltage', f2(d.voltage), 'V'),
            Stat('Current', f1(d.current), 'A', color: d.current >= 0 ? C.green : C.blue),
            Stat('Remaining', f1(d.remainingAh), 'Ah'),
            Stat('Capacity (BMS)', f0(d.nominalAh), 'Ah'),
            Stat('SOH (BMS)', '${d.soh}', '%'),
            Stat('Cycles', '${d.cycles}', ''),
            Stat('Cycle capacity', thousands(d.cycleAh), 'Ah'),
            Stat('MOSFET', f1(d.mosTemp), '°C', color: d.mosTemp > 70 ? C.danger : null),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            Pill(d.chargeOn ? 'Charge ON' : 'Charge OFF', color: d.chargeOn ? C.green : C.danger),
            Pill(d.dischargeOn ? 'Discharge ON' : 'Discharge OFF', color: d.dischargeOn ? C.green : C.danger),
            Pill(d.balancing != 0 ? 'Balancing ${f2(d.balanceCurrent.abs())} A' : 'Balancer idle',
                color: d.balancing != 0 ? C.warn : C.muted),
            if (d.precharging) const Pill('Pre-charging', color: C.blue),
            if (d.heating) const Pill('Heating', color: C.warn),
          ]),
          const SizedBox(height: 12),
          StatGrid([
            for (var i = 0; i < d.temps.length; i++)
              Stat('Battery T${i + 1}', d.temps[i] == null ? 'N/A' : f1(d.temps[i]!), d.temps[i] == null ? '' : '°C',
                  color: d.temps[i] == null ? C.faint : (d.temps[i]! >= 45 ? C.danger : null)),
          ]),
          if (d.alarmBits.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final bit in d.alarmBits)
              Hint(kJkAlarms[bit],
                  color: kInfoAlarmBits.contains(bit) ? C.blue : C.danger,
                  icon: kInfoAlarmBits.contains(bit) ? Icons.info_outline : Icons.error_outline),
          ],
        ]),
      ),
      Box(
        title: '${d.cells.length} cells',
        trailing: Pill('Δ ${f0(d.deltaMv)} mV', color: deltaColor),
        child: Column(children: [
          StatGrid([
            Stat('Highest', f3(hi), 'V', size: 18, color: C.green),
            Stat('Lowest', f3(lo), 'V', size: 18, color: C.blue),
            Stat('Average', f3(d.avgCell), 'V', size: 18),
          ]),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.45,
            children: [
              for (var i = 0; i < d.cells.length; i++)
                _Cell(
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
          const Hint('Number at the top right = balance-wire resistance (Ω). Orange border = wire warning.'),
        ]),
      ),
      Box(
        title: 'Health (measured by EcoSafar Drive)',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          StatGrid([
            Stat('Health', hv('soh', f0), '%', color: C.green),
            Stat('Capacity', hv('capacity_ah', f0), 'Ah'),
            Stat('Rated', hv('rated_ah', f0), 'Ah'),
            Stat('Pack resistance', hv('ir_mohm', f1), 'mΩ'),
            Stat('Full cycles', hv('efc', f1), ''),
            Stat('Cycles left', hv('cycles_left', thousands), ''),
          ]),
          if (cellIr.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Cell resistance (mΩ)', style: tSmall),
            barChart(cellIr, [for (var i = 0; i < cellIr.length; i++) '${i + 1}'],
                color: C.blue, highlight: weak, left: (v) => v.toStringAsFixed(1)),
            if (weak.isNotEmpty)
              Hint('Cell ${weak.map((i) => i + 1).join(', ')} is more than 30% above the others. Check its busbar first.',
                  color: C.warn, icon: Icons.warning_amber_rounded),
          ],
          if (n(h['soh']) == null)
            const Hint('The capacity is measured after one deep cycle (full → about 10%, or about 10% → full).'),
        ]),
      ),
      Box(
        title: 'BMS',
        child: Column(children: [
          KV('Model', '${info['model'] ?? '—'}'),
          KV('Hardware / software', info.isEmpty ? '—' : '${info['hw'] ?? ''} / ${info['sw'] ?? ''}'),
          if ('${info['serial'] ?? ''}'.isNotEmpty) KV('Serial', '${info['serial']}'),
          if (n(info['power_on']) != null) KV('Power-on count', f0(n(info['power_on'])!)),
          KV('Running time', d.runtimeS > 0 ? dur(Duration(seconds: d.runtimeS)) : '—'),
          if (n(b['cells_set']) != null) KV('Cells configured', f0(n(b['cells_set'])!)),
        ]),
      ),
    ]);
  }
}

class _Cell extends StatelessWidget {
  final int n;
  final double v, frac;
  final bool isMax, isMin, warn;
  final double? res;
  const _Cell({required this.n, required this.v, required this.frac, required this.isMax, required this.isMin, required this.warn, this.res});

  @override
  Widget build(BuildContext context) {
    final c = isMax ? C.green : (isMin ? C.blue : C.muted);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: BoxDecoration(
        color: C.bg2,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: warn ? C.warn : (isMax || isMin ? c.withValues(alpha: 0.7) : C.line),
            width: isMax || isMin || warn ? 1.4 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Row(children: [
          Text('$n', style: const TextStyle(fontFamily: kFont, color: C.faint, fontSize: 11)),
          const Spacer(),
          if (res != null) Text(res!.toStringAsFixed(3), style: const TextStyle(fontFamily: kFont, color: C.faint, fontSize: 9.5)),
        ]),
        Text(v.toStringAsFixed(3), style: numStyle(15, color: isMax || isMin ? c : C.text)),
        Meter(frac.isFinite ? frac.clamp(0.05, 1.0).toDouble() : 0.5, color: c, height: 4),
      ]),
    );
  }
}

/// Switches and protection settings of the car's BMS, changed from here. The phone that is with
/// the car carries the change out and reports back; driving power waits until the car stands still.
class RemotePanel extends StatefulWidget {
  final String vehicle;
  final Map<String, dynamic>? battery;
  final List<Map<String, dynamic>> commands;
  final int version;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;
  const RemotePanel(
      {super.key, required this.vehicle, required this.battery, required this.commands, required this.version, required this.onChanged});

  @override
  State<RemotePanel> createState() => _RemotePanelState();
}

class _RemotePanelState extends State<RemotePanel> {
  bool busy = false;

  Future<void> _send(String type, Object value, {String? key, String? label}) async {
    setState(() => busy = true);
    try {
      final list = await Api.I.command(widget.vehicle, type, value: value, key: key, label: label);
      debugPrint('ADMIN: command $type ${key ?? ''} = $value sent');
      widget.onChanged(list);
      _snack('Sent. The car\'s phone carries it out within about a minute when it is connected to the BMS.');
    } catch (e) {
      _snack('$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _cancel(String id) async {
    setState(() => busy = true);
    try {
      widget.onChanged(await Api.I.cancelCommand(widget.vehicle, id));
    } catch (e) {
      _snack('$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<bool> _confirm(String title, String body, String yes, {bool danger = false}) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: C.card,
        title: Text(title, style: tTitle),
        content: Text(body, style: tBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: C.danger) : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(yes),
          ),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _switch(String type, String label, bool on) async {
    final off = !on;
    final body = switch (type) {
      'discharge' when off =>
        'The car will get no power from the battery and cannot be driven. If the car is moving, the phone waits '
            'until it has stood still for 20 seconds, and tells the driver to park safely first.',
      'charge' when off => 'The battery will not accept charging until you switch it on again.',
      _ => '$label will be switched ${on ? 'ON' : 'OFF'}.',
    };
    if (!await _confirm('$label ${on ? 'ON' : 'OFF'}?', body, on ? 'Switch on' : 'Switch off', danger: off)) return;
    await _send(type, on, label: label);
  }

  Future<void> _edit(JkParam p, double cur, Map<String, double> all) async {
    final ctrl = TextEditingController(text: cur.toStringAsFixed(p.decimals));
    String? err;
    final val = await showDialog<double>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setS) {
        void go() {
          final x = double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
          final e = validateParam(p, x ?? double.nan, all);
          if (e != null) {
            setS(() => err = e);
          } else {
            Navigator.pop(c, x);
          }
        }

        return AlertDialog(
          backgroundColor: C.card,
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
            FilledButton(onPressed: go, child: const Text('Send to the car')),
          ],
        );
      }),
    );
    if (val == null || !mounted) return;
    await _send('setting', val, key: p.key, label: p.label);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.version < 5) {
      return const Box(
        title: 'Remote control',
        child: Hint('Update the EcoSafar server to version 5 (paste the new script and deploy) to switch charging '
            'and driving power and change BMS settings from here.', color: C.warn, icon: Icons.system_update_alt),
      );
    }
    final b = widget.battery;
    final sw = <String, bool>{
      for (final e in (_map(b?['switches']) ?? const {}).entries)
        if (e.value is bool) e.key: e.value as bool
    };
    final values = <String, double>{
      for (final e in (_map(b?['settings']) ?? const {}).entries)
        if (n(e.value) != null) e.key: n(e.value)!
    };
    final chg = sw['charge'] ?? (b?['chg'] != false), dsg = sw['discharge'] ?? (b?['dsg'] != false);
    final bal = sw['balancer'];
    final groups = <String, List<JkParam>>{};
    for (final p in kJkParams) {
      if (values.containsKey(p.key) && !p.readOnly) (groups[p.group] ??= []).add(p);
    }
    Widget switchRow(String type, String label, bool? isOn, String help) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: tBody.copyWith(fontWeight: FontWeight.w600)),
                Text(isOn == null ? help : 'Now ${isOn ? 'ON' : 'OFF'} · $help', style: tSmall),
              ]),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: busy ? null : () => _switch(type, label, isOn == false),
              child: Text(isOn == false ? 'Switch ON' : 'Switch OFF'),
            ),
          ]),
        );
    return Column(children: [
      Box(
        title: 'Remote control',
        trailing: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          switchRow('charge', 'Charging', b == null ? null : chg, 'charge MOSFET'),
          switchRow('discharge', 'Driving power', b == null ? null : dsg, 'discharge MOSFET; waits until the car stands still'),
          switchRow('balancer', 'Balancer', bal, 'cell balancing'),
          const Hint('The phone that is connected to the car does it within about a minute, reads it back from the '
              'BMS and reports here. The driver is told.'),
        ]),
      ),
      if (groups.isNotEmpty)
        Box(
          title: 'BMS settings',
          trailing: n(b?['set_t']) == null
              ? null
              : Text('read ${ago(DateTime.fromMillisecondsSinceEpoch(n(b!['set_t'])!.toInt()))}', style: tSmall),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final g in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Text(g.key.toUpperCase(), style: tLabel),
              ),
              for (final p in g.value)
                InkWell(
                  onTap: busy ? null : () => _edit(p, values[p.key]!, values),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(children: [
                      Expanded(child: Text(p.label, style: tBody)),
                      Text('${values[p.key]!.toStringAsFixed(p.decimals)} ${p.unit}', style: numStyle(16)),
                      const SizedBox(width: 6),
                      const Icon(Icons.edit_outlined, size: 16, color: C.faint),
                    ]),
                  ),
                ),
            ],
            const Hint('Each value is checked against the related limits here and again on the phone before it is '
                'written, then read back from the BMS.'),
          ]),
        )
      else
        const Box(
          title: 'BMS settings',
          child: EmptyNote(Icons.tune, 'The settings appear once the car\'s phone has read them from the BMS (EcoSafar Drive 2.7).'),
        ),
      Box(
        title: 'Commands',
        child: widget.commands.isEmpty
            ? const EmptyNote(Icons.history, 'No commands sent yet.')
            : Column(children: [for (final c in widget.commands.take(25)) _cmdRow(c)]),
      ),
    ]);
  }

  Widget _cmdRow(Map<String, dynamic> c) {
    final st = '${c['status'] ?? ''}';
    final (col, txt) = switch (st) {
      'done' => (C.green, 'Done'),
      'failed' => (C.danger, 'Failed'),
      'waiting' => (C.warn, 'Waiting'),
      'pending' => (C.blue, 'Sent'),
      'cancelled' => (C.muted, 'Cancelled'),
      'expired' => (C.muted, 'Expired'),
      _ => (C.muted, st),
    };
    final t = n(c['created']);
    final open = st == 'pending' || st == 'waiting';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${c['label'] ?? c['type']}', style: tBody),
            Text(
                [
                  if (t != null) dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(t.toInt())),
                  if ('${c['phone'] ?? ''}'.isNotEmpty) 'by ${c['phone']}',
                ].join(' · '),
                style: tSmall),
            if ('${c['result'] ?? ''}'.isNotEmpty) Text('${c['result']}', style: tSmall.copyWith(color: col)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Pill(txt, color: col),
          if (open)
            TextButton(onPressed: busy ? null : () => _cancel('${c['id']}'), child: const Text('Cancel')),
        ]),
      ]),
    );
  }
}

/// The phones logged in to this car, and what on each needs fixing.
class PhonesPanel extends StatelessWidget {
  final List<Map<String, dynamic>> phones;
  const PhonesPanel(this.phones, {super.key});

  @override
  Widget build(BuildContext context) {
    return Box(
      title: 'Phones on this car',
      child: phones.isEmpty
          ? const EmptyNote(Icons.phone_android_outlined, 'No phone details yet (server version 5 needed).')
          : Column(children: [
              for (final p in phones)
                Builder(builder: (context) {
                  final st = _map(p['st']) ?? const {};
                  final seen = n(p['seen']);
                  final withCar = st['car'] == 1;
                  final issues = '${st['phone'] ?? ''}';
                  final gps = '${st['gps'] ?? ''}';
                  final active = p['status'] == 'active';
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Icons.phone_android, color: !active ? C.faint : (withCar ? C.green : C.muted), size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                              [
                                '${p['model'] ?? ''}'.isEmpty ? 'Phone' : '${p['model']}',
                                if ('${p['name'] ?? ''}'.isNotEmpty) '${p['name']}',
                              ].join(' · '),
                              style: tBody),
                          Text(
                              [
                                if (!active) '${p['status']}',
                                if (withCar) 'with the car',
                                if (seen != null && seen > 0) 'seen ${ago(DateTime.fromMillisecondsSinceEpoch(seen.toInt()))}',
                                if ('${p['app'] ?? ''}'.isNotEmpty) 'app ${p['app']}',
                              ].join(' · '),
                              style: tSmall),
                          if (issues.isNotEmpty && issues != 'All phone settings OK')
                            Text('Fix on this phone: $issues', style: tSmall.copyWith(color: C.warn)),
                          if (gps.isNotEmpty) Text('Location: $gps', style: tSmall.copyWith(color: C.warn)),
                        ]),
                      ),
                    ]),
                  );
                }),
            ]),
    );
  }
}
