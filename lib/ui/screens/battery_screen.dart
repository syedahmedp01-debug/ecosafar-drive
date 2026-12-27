import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../bms/bms_service.dart';
import '../../bms/jk_protocol.dart';
import '../../core/format.dart';
import '../../logic/engine.dart';
import '../drive/design.dart';
import '../drive/plots.dart';
import '../pages/cells_page.dart';
import '../pages/health_page.dart';
import '../widgets/common.dart' show Box, EmptyNote, Hint, confirm, parseNum, requireAdmin, toast;

/// Battery tab: live pack, every cell at every percent, health, and the BMS's own settings.
class BatteryScreen extends StatelessWidget {
  const BatteryScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Column(children: [
          const Padding(padding: EdgeInsets.symmetric(horizontal: 14), child: TabHead('Battery')),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            labelPadding: const EdgeInsets.symmetric(horizontal: 12),
            indicatorColor: C.green,
            indicatorSize: TabBarIndicatorSize.label,
            labelColor: C.text,
            unselectedLabelColor: C.muted,
            dividerColor: Hue.rim,
            labelStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w600, fontSize: 14.5),
            tabs: const [Tab(text: 'Live'), Tab(text: 'Every percent'), Tab(text: 'Health'), Tab(text: 'BMS settings')],
          ),
          const Expanded(
            child: TabBarView(children: [
              _Page([LivePack(), LiveCells(), _Temps(), _Alarms(), _Device()]),
              _Page([CellsByPercent(), IrByPercent()]),
              _Page([HealthSheet()]),
              _Params(),
            ]),
          ),
        ]),
      );
}

class _Page extends StatelessWidget {
  final List<Widget> children;
  const _Page(this.children);
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 24), children: children);
}

/// Pack figures now: own Bluetooth, or what the car's other phone last reported.
class LivePack extends StatelessWidget {
  const LivePack({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return LiveBuilder(
      also: Listenable.merge([a.bms, a.cloud]),
      builder: (context) {
        final local = a.bms.last, d = local ?? a.cloud.batteryData, e = a.engine;
        if (d == null) return Panel(child: Blank(Icons.bluetooth_searching, a.bms.status));
        final real = e.book.real(d.soc), wrong = local != null && d.soc - real >= 2;
        final cap = e.effCapacity;
        final kw = -d.powerKw;
        return Panel(
          title: 'Pack',
          sub: local == null
              ? 'This phone is not in the car. Reported ${ago(d.t)}${a.cloud.fromOtherPhone ? ' by ${a.cloud.via}' : ''}'
              : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(f0(local == null ? d.soc : real), style: dNum(46)),
              Padding(padding: const EdgeInsets.only(left: 3, bottom: 4), child: Text('%', style: dNum(20, color: C.muted))),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                      wrong ? 'Counted. The BMS shows ${d.soc}%' : '${f0((local == null ? d.soc : real) / 100 * cap)} of ${f0(cap)} Ah left',
                      style: dSub),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            Bar((local == null ? d.soc : real) / 100, color: socColor(real), height: 9),
            const SizedBox(height: 18),
            Figs([
              Fig('Voltage', f2(d.voltage), unit: 'V'),
              Fig(d.current > 0.5 ? 'Current, charging' : 'Current', f1(d.current.abs()), unit: 'A'),
              Fig(kw < -0.05 ? 'Power into it' : 'Power', f2(kw.abs()), unit: 'kW'),
              Fig('Cycles', '${d.cycles}', size: 18),
              Fig('BMS capacity', f0(d.nominalAh), unit: 'Ah', size: 18),
              Fig('Moved in total', thousands(d.cycleAh), unit: 'Ah', size: 18),
            ]),
            if (local != null) const _Trace(),
            const SizedBox(height: 14),
            Wrap(spacing: 7, runSpacing: 7, children: [
              Tag(d.chargeOn ? 'Charging allowed' : 'Charging blocked', color: d.chargeOn ? Hue.mGreen : Hue.mRed),
              Tag(d.dischargeOn ? 'Driving allowed' : 'Driving blocked', color: d.dischargeOn ? Hue.mGreen : Hue.mRed),
              Tag(d.balancing != 0 ? 'Balancing ${f2(d.balanceCurrent.abs())} A' : 'Balancer resting', color: d.balancing != 0 ? Hue.mBlue : null),
              if (d.precharging) Tag('Pre-charging', color: Hue.mBlue),
              if (d.heating) Tag('Heating', color: Hue.mAmber),
            ]),
          ]),
        );
      },
    );
  }
}

/// Power of the last minutes while this page is open.
class _Trace extends StatefulWidget {
  const _Trace();
  @override
  State<_Trace> createState() => _TraceState();
}

class _TraceState extends State<_Trace> {
  static final List<double> _t = [], _kw = [];
  @override
  Widget build(BuildContext context) {
    final d = AppState.I.bms.last;
    if (d != null) {
      final t = d.t.millisecondsSinceEpoch.toDouble();
      if (_t.isNotEmpty && (t < _t.last || t - _t.last > 60000)) {
        _t.clear();
        _kw.clear();
      }
      if (_t.isEmpty || t - _t.last >= 900) {
        _t.add(t);
        _kw.add(-d.powerKw);
        while (_t.length > 2 && t - _t.first > 180000) {
          _t.removeAt(0);
          _kw.removeAt(0);
        }
      }
    }
    if (_t.length < 5) return const SizedBox();
    final end = _t.last;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Plot(
        series: [Serie('kW', Hue.mBlue, [for (final x in _t) (x - end) / 1000], List.of(_kw), fill: true)],
        minX: -180,
        maxX: 0,
        fx: (v) => v == 0 ? 'now' : '${f0(-v / 60)} min',
        readX: (v) => v > -1 ? 'now' : '${f0(-v)} s ago',
        zero: true,
        height: 110,
        idle: 'Power, last 3 minutes, kW',
      ),
    );
  }
}

class _Temps extends StatelessWidget {
  const _Temps();
  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return LiveBuilder(
      also: Listenable.merge([a.bms, a.cloud]),
      builder: (context) {
        final d = a.bms.last ?? a.cloud.batteryData;
        if (d == null) return const SizedBox();
        return Panel(
          title: 'Temperatures',
          child: Column(children: [
            Figs([
              for (var i = 0; i < d.temps.length; i++)
                Fig('Battery ${i + 1}', d.temps[i] == null ? '—' : f1(d.temps[i]!), unit: d.temps[i] == null ? '' : '°C', size: 19),
              Fig('BMS transistors', f1(d.mosTemp), unit: '°C', size: 19, mark: d.mosTemp > 70 ? Hue.mRed : null),
            ]),
            if (d.noTempSensor && !d.demo)
              Note('No battery sensor is reading. Check that the sensor plug is in the T1 or T2 port and that '
                  '"Disable battery temperature" is off.', icon: Icons.warning_amber_rounded, color: Hue.mAmber),
          ]),
        );
      },
    );
  }
}

class _Alarms extends StatelessWidget {
  const _Alarms();
  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return LiveBuilder(
      also: Listenable.merge([a.bms, a.cloud]),
      builder: (context) {
        final d = a.bms.last ?? a.cloud.batteryData;
        if (d == null) return const SizedBox();
        return Panel(
          title: 'Protections',
          child: d.alarmBits.isEmpty
              ? const Blank(Icons.verified_outlined, 'All normal, the BMS reports no alarm.')
              : Column(children: [
                  for (final b in d.alarmBits)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        Icon(kInfoAlarmBits.contains(b) ? Icons.info_outline : Icons.error_outline,
                            color: kInfoAlarmBits.contains(b) ? Hue.mBlue : Hue.mRed, size: 19),
                        const SizedBox(width: 9),
                        Expanded(child: Text(kJkAlarms[b], style: dBody)),
                      ]),
                    ),
                ]),
        );
      },
    );
  }
}

class _Device extends StatelessWidget {
  const _Device();
  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return LiveBuilder(
      also: Listenable.merge([a.bms, a.cloud]),
      builder: (context) {
        final own = a.bms.last != null, d = a.bms.last ?? a.cloud.batteryData;
        if (d == null) return const SizedBox();
        final info = a.bms.info;
        final ci = a.cloud.battery?['info'] is Map ? (a.cloud.battery!['info'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
        final serial = own ? info?.serial ?? '' : '${ci['serial'] ?? ''}';
        return Panel(
          title: 'BMS device',
          fold: 'bms_device',
          open: false,
          child: Column(children: [
            Line('Model', own ? info?.model ?? '—' : '${ci['model'] ?? '—'}'),
            Line('Hardware, software', own ? (info == null ? '—' : '${info.hardware}, ${info.software}') : (ci.isEmpty ? '—' : '${ci['hw'] ?? ''}, ${ci['sw'] ?? ''}')),
            if (own) Line('Bluetooth name', a.bms.deviceName),
            if (serial.isNotEmpty) Line('Serial', serial),
            if (own && info != null) Line('Switched on', '${info.powerOnCount} times'),
            Line('Running time', d.runtimeS > 0 ? dur(Duration(seconds: d.runtimeS)) : '—'),
            if (own) Line('Data layout', a.bms.layout == JkLayout.s32 ? 'JK02 32-cell' : (a.bms.layout == JkLayout.s24 ? 'JK02 24-cell' : 'detecting')),
          ]),
        );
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
                helperText: 'Now ${cur.toStringAsFixed(p.decimals)}, allowed ${p.min.toStringAsFixed(p.decimals)}–${p.max.toStringAsFixed(p.decimals)}',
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
        return ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 24), children: [
          Row(children: [
            Icon(a.admin.unlocked ? Icons.lock_open : Icons.lock_outline, size: 16, color: a.admin.unlocked ? C.green : C.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(a.admin.unlocked ? 'Admin unlocked. Changes go straight to the BMS.' : 'Read-only. Changes need the admin password.',
                  style: tSmall),
            ),
            if (busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            IconButton(onPressed: b.refreshSettings, icon: Icon(Icons.refresh, color: C.muted), tooltip: 'Read again'),
          ]),
          Text('Read ${ago(st.t)}, ${st.cellCount} cells configured', style: tSmall),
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
