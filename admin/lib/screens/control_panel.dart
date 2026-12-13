import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';

Map<String, dynamic>? _map(Object? o) => o is Map ? o.cast<String, dynamic>() : null;

void _snack(BuildContext context, String m) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
}

Future<bool> confirmDialog(BuildContext context, String title, String body, String yes, {bool danger = false}) async {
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

const _needV6 = 'Update the EcoSafar server to version 6 (paste the new script and deploy a new version) for this.';

/// The car right now, while this page is open: speed, power and battery every 5 seconds from the
/// phone that is with the car (server v6). Asking keeps the car's live mode on.
class LiveCarBox extends StatefulWidget {
  final String vehicle;
  final int version;
  const LiveCarBox({super.key, required this.vehicle, required this.version});
  @override
  State<LiveCarBox> createState() => _LiveCarBoxState();
}

class _LiveCarBoxState extends State<LiveCarBox> with WidgetsBindingObserver {
  LivePos? p;
  DateTime? asked;
  String? err;
  Timer? _t;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.version >= 6) _start();
  }

  void _start() {
    _t?.cancel();
    _t = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
    _tick();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (widget.version < 6) return;
    if (s == AppLifecycleState.resumed) {
      _start();
    } else if (s == AppLifecycleState.paused) {
      _t?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _t?.cancel();
    super.dispose();
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final l = await Api.I.live(vehicle: widget.vehicle);
      final me = l.where((x) => normVid(x.vehicle) == normVid(widget.vehicle)).toList();
      if (!mounted) return;
      setState(() {
        p = me.isEmpty ? null : me.first;
        asked ??= DateTime.now();
        err = null;
      });
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.version < 6) return const SizedBox();
    final x = p != null && p!.fresh ? p : null;
    final waiting = asked != null && DateTime.now().difference(asked!).inSeconds < 70;
    final col = switch (x?.mode) {
      'Driving' => C.blue,
      'Charging' => C.green,
      null => C.muted,
      _ => C.teal,
    };
    return Box(
      title: 'Live now',
      trailing: Pill(x == null ? (waiting ? 'Asking the car…' : 'Not live') : 'LIVE · ${f0(x.age)} s',
          color: x == null ? C.muted : C.green, icon: x == null ? Icons.sensors_off : Icons.sensors),
      child: x == null
          ? Hint(
              err ??
                  (waiting
                      ? 'The car\'s phone answers within about a minute when it is with the car (EcoSafar Drive 2.8).'
                      : 'The car is off, or no phone with EcoSafar Drive 2.8 is with the car right now.'),
              icon: Icons.info_outline)
          : Column(children: [
              Row(children: [
                Pill(x.mode.isEmpty ? 'Car on' : x.mode, color: col, icon: Icons.electric_car),
                const Spacer(),
                Text(x.hasLocation ? '${x.lat!.toStringAsFixed(5)}, ${x.lon!.toStringAsFixed(5)}' : 'no GPS', style: tSmall),
              ]),
              const SizedBox(height: 12),
              StatGrid([
                Stat('Speed', f0(x.spd ?? 0), 'km/h', color: C.blue),
                Stat((x.kw ?? 0) > 0.2 ? 'Into battery' : 'Power', f1((x.kw ?? 0).abs()), 'kW',
                    color: (x.kw ?? 0) > 0.2 ? C.green : C.warn),
                Stat('Battery', x.soc == null ? '—' : f0(x.soc!), '%', color: C.green),
                Stat('Voltage', x.v == null ? '—' : f1(x.v!), 'V'),
                Stat('Current', x.i == null ? '—' : f1(x.i!), 'A'),
                Stat('Updated', '${f0(x.age)} s', 'ago'),
              ]),
            ]),
    );
  }
}

/// Switch the whole car off (no driving power) or allow it to drive again. The phone with the car
/// waits until the car has stood still for 20 seconds and tells the driver first.
class CarControlBox extends StatefulWidget {
  final String vehicle;
  final int version;
  final Map<String, dynamic>? battery;
  final List<Map<String, dynamic>> commands;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;
  const CarControlBox(
      {super.key, required this.vehicle, required this.version, required this.battery, required this.commands, required this.onChanged});
  @override
  State<CarControlBox> createState() => _CarControlBoxState();
}

class _CarControlBoxState extends State<CarControlBox> {
  bool busy = false;

  Future<void> _go(bool shutdown) async {
    final ok = await confirmDialog(
      context,
      shutdown ? 'Shut down ${widget.vehicle}?' : 'Allow ${widget.vehicle} to drive?',
      shutdown
          ? 'The battery stops giving power to the car (discharge MOSFET OFF), so it cannot be driven. If the car is '
              'moving, the phone waits until it has stood still for 20 seconds and tells the driver to park safely. '
              'If the car is off now, it happens the next time the car is switched on.'
          : 'Driving power (discharge MOSFET) is switched ON again.',
      shutdown ? 'Shut down car' : 'Allow driving',
      danger: shutdown,
    );
    if (!ok || !mounted) return;
    setState(() => busy = true);
    try {
      final l = await Api.I.command(widget.vehicle, 'shutdown', value: shutdown);
      widget.onChanged(l);
      if (mounted) _snack(context, shutdown ? 'Shutdown sent to the car.' : 'Driving allowed. Sent to the car.');
    } catch (e) {
      if (mounted) _snack(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sw = _map(widget.battery?['switches']) ?? const {};
    final dsg = sw['discharge'] is bool ? sw['discharge'] as bool : null;
    final open = widget.commands.where((c) =>
        (c['type'] == 'shutdown' || c['type'] == 'discharge') && (c['status'] == 'pending' || c['status'] == 'waiting'));
    final waiting = open.isEmpty ? null : open.first;
    return Box(
      title: 'Car control',
      trailing: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(dsg == false ? Icons.block : Icons.electric_car, color: dsg == false ? C.danger : C.green),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              dsg == null
                  ? 'Driving power: not reported yet'
                  : (dsg ? 'Driving power is ON (car can drive)' : 'Driving power is OFF (car is shut down)'),
              style: tBody.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ]),
        if (waiting != null) ...[
          const SizedBox(height: 8),
          Hint('Waiting: ${waiting['label'] ?? waiting['type']}${'${waiting['result'] ?? ''}'.isEmpty ? '' : ' · ${waiting['result']}'}',
              color: C.warn, icon: Icons.hourglass_top),
        ],
        const SizedBox(height: 12),
        if (widget.version < 6)
          const Hint(_needV6, color: C.warn, icon: Icons.system_update_alt)
        else
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: C.danger),
                onPressed: busy ? null : () => _go(true),
                icon: const Icon(Icons.power_settings_new, size: 18),
                label: const Text('Shut down car'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy ? null : () => _go(false),
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('Allow driving'),
              ),
            ),
          ]),
      ]),
    );
  }
}

/// Messages to this customer's app (shown on the app's Home and as a notification).
class MessagesBox extends StatefulWidget {
  final String vehicle;
  final int version;
  final List<Map<String, dynamic>> messages;
  const MessagesBox({super.key, required this.vehicle, required this.version, required this.messages});
  @override
  State<MessagesBox> createState() => _MessagesBoxState();
}

class _MessagesBoxState extends State<MessagesBox> {
  final ctrl = TextEditingController();
  String level = 'info';
  bool busy = false;
  List<Map<String, dynamic>>? list;

  @override
  void didUpdateWidget(MessagesBox old) {
    super.didUpdateWidget(old);
    String ids(List<Map<String, dynamic>> l) => l.map((m) => '${m['id']}:${m['read']}').join(',');
    if (ids(old.messages) != ids(widget.messages)) list = null; // the page was reloaded with news
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = ctrl.text.trim();
    if (t.isEmpty) return;
    setState(() => busy = true);
    try {
      final l = await Api.I.message(t, vehicle: widget.vehicle, level: level);
      ctrl.clear();
      if (mounted) {
        setState(() => list = l);
        _snack(context, 'Sent. The customer sees it within a few minutes, on Home and as a notification.');
      }
    } catch (e) {
      if (mounted) _snack(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.version < 6) {
      return const Box(title: 'Messages to the customer', child: Hint(_needV6, color: C.warn, icon: Icons.system_update_alt));
    }
    final msgs = (list ?? widget.messages).reversed.toList();
    return Box(
      title: 'Messages to the customer',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: ctrl,
          minLines: 2,
          maxLines: 5,
          maxLength: 400,
          decoration: const InputDecoration(hintText: 'Message for the customer\'s app'),
        ),
        Row(children: [
          for (final (k, label, col) in [('info', 'Info', C.blue), ('warn', 'Important', C.warn), ('alarm', 'Urgent', C.danger)])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(label),
                selected: level == k,
                selectedColor: col.withValues(alpha: 0.25),
                onSelected: (_) => setState(() => level = k),
              ),
            ),
          const Spacer(),
          FilledButton.icon(
            onPressed: busy ? null : _send,
            icon: busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send, size: 16),
            label: const Text('Send'),
          ),
        ]),
        const SizedBox(height: 8),
        if (msgs.isEmpty)
          const Text('No messages sent to this car yet.', style: tSmall)
        else
          for (final m in msgs.take(12)) _msgRow(m),
      ]),
    );
  }

  Widget _msgRow(Map<String, dynamic> m) {
    final t = n(m['t']), read = n(m['read']) ?? 0;
    final col = switch ('${m['level']}') { 'alarm' => C.danger, 'warn' => C.warn, _ => C.blue };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.mark_email_read_outlined, size: 18, color: read > 0 ? C.green : col),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${m['text'] ?? ''}', style: tBody),
            Text(
              [
                if (t != null) dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(t.toInt())),
                read > 0 ? 'read ${ago(DateTime.fromMillisecondsSinceEpoch(read.toInt()))}' : 'not read yet',
              ].join(' · '),
              style: tSmall.copyWith(color: read > 0 ? C.green : C.muted),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// "Message all customers" (from the Fleet tab).
Future<void> messageAll(BuildContext context) async {
  final ctrl = TextEditingController();
  var level = 'info';
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        backgroundColor: C.card,
        title: const Text('Message all customers', style: tTitle),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: ctrl,
            autofocus: true,
            minLines: 3,
            maxLines: 6,
            maxLength: 400,
            decoration: const InputDecoration(hintText: 'Shown in every customer\'s EcoSafar Drive'),
          ),
          Wrap(spacing: 6, children: [
            for (final (k, label) in [('info', 'Info'), ('warn', 'Important'), ('alarm', 'Urgent')])
              ChoiceChip(label: Text(label), selected: level == k, onSelected: (_) => setS(() => level = k)),
          ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Send to all')),
        ],
      ),
    ),
  );
  final text = ctrl.text.trim();
  if (go != true || text.isEmpty || !context.mounted) return;
  try {
    await Api.I.message(text, all: true, level: level);
    if (context.mounted) _snack(context, 'Sent to every customer.');
  } on ApiError catch (e) {
    if (context.mounted) _snack(context, e.message == 'unknown action' ? _needV6 : e.message);
  } catch (e) {
    if (context.mounted) _snack(context, '$e');
  }
}

/// The phones logged in to this car: what each needs fixed, and remote help for each phone:
/// send all data now, send its app log, block or allow it.
class PhonesControl extends StatefulWidget {
  final String vehicle;
  final int version;
  final List<Map<String, dynamic>> phones, logs;
  final ValueChanged<List<Map<String, dynamic>>> onCommands;
  final VoidCallback onReload;
  const PhonesControl(
      {super.key,
      required this.vehicle,
      required this.version,
      required this.phones,
      required this.logs,
      required this.onCommands,
      required this.onReload});
  @override
  State<PhonesControl> createState() => _PhonesControlState();
}

class _PhonesControlState extends State<PhonesControl> {
  String? busy;

  Future<void> _run(String id, Future<void> Function() f) async {
    setState(() => busy = id);
    try {
      await f();
    } on ApiError catch (e) {
      if (mounted) _snack(context, e.message == 'Unknown command' ? _needV6 : e.message);
    } catch (e) {
      if (mounted) _snack(context, '$e');
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  Future<void> _cmd(Map<String, dynamic> p, String type) => _run('${p['id']}', () async {
        final l = await Api.I.command(widget.vehicle, type, value: true, target: '${p['id']}');
        widget.onCommands(l);
        if (mounted) {
          _snack(
              context,
              type == 'log'
                  ? 'Asked. The log arrives within a few minutes (below, under App logs). Pull down to refresh.'
                  : 'Asked. The phone sends everything within a few minutes.');
        }
      });

  Future<void> _block(Map<String, dynamic> p, bool block) async {
    final name = '${p['model'] ?? ''}'.isEmpty ? 'this phone' : '${p['model']}';
    final ok = await confirmDialog(
      context,
      block ? 'Block $name?' : 'Allow $name again?',
      block
          ? 'The phone stops sending and cannot see this car\'s data any more. You can allow it again later.'
          : 'The phone can send and see this car\'s data again.',
      block ? 'Block' : 'Allow',
      danger: block,
    );
    if (!ok) return;
    await _run('${p['id']}', () async {
      if (block) {
        await Api.I.block('${p['id']}');
      } else {
        await Api.I.activate('${p['id']}', widget.vehicle);
      }
      widget.onReload();
    });
  }

  Future<void> _view(Map<String, dynamic> meta) async {
    try {
      final all = await Api.I.logs(widget.vehicle);
      final l = all.where((x) => n(x['t']) == n(meta['t']) && '${x['phone']}' == '${meta['phone']}').toList();
      final pick = l.isNotEmpty ? l.first : (all.isNotEmpty ? all.first : null);
      if (pick == null || !mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => LogPage(widget.vehicle, pick)));
    } catch (e) {
      if (mounted) _snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final v6 = widget.version >= 6;
    return Column(children: [
      Box(
        title: 'Phones on this car',
        child: widget.phones.isEmpty
            ? const EmptyNote(Icons.phone_android_outlined, 'No phone details yet (server version 5 needed).')
            : Column(children: [
                for (final p in widget.phones) _phone(p, v6),
                if (!v6) const Hint(_needV6, color: C.warn, icon: Icons.system_update_alt),
              ]),
      ),
      if (v6 && widget.logs.isNotEmpty)
        Box(
          title: 'App logs',
          child: Column(children: [
            for (final l in widget.logs)
              InkWell(
                onTap: () => _view(l),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(children: [
                    const Icon(Icons.description_outlined, color: C.blue, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${l['model'] ?? 'Phone'}', style: tBody),
                        Text(
                            [
                              if (n(l['t']) != null) dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(n(l['t'])!.toInt())),
                              '${f0(n(l['size']) ?? 0)} characters',
                            ].join(' · '),
                            style: tSmall),
                      ]),
                    ),
                    const Text('View', style: TextStyle(fontFamily: kFont, color: C.blue, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
          ]),
        ),
    ]);
  }

  Widget _phone(Map<String, dynamic> p, bool v6) {
    final st = _map(p['st']) ?? const {};
    final seen = n(p['seen']);
    final withCar = st['car'] == 1;
    final issues = '${st['phone'] ?? ''}';
    final gps = '${st['gps'] ?? ''}';
    final active = p['status'] == 'active';
    final blocked = p['status'] == 'blocked';
    final me = busy == '${p['id']}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
          if (me) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        if (active || blocked)
          Padding(
            padding: const EdgeInsets.only(left: 30, top: 4),
            child: Wrap(spacing: 6, runSpacing: 2, children: [
              if (active && v6)
                TextButton.icon(
                  onPressed: busy != null ? null : () => _cmd(p, 'refresh'),
                  icon: const Icon(Icons.sync, size: 16),
                  label: const Text('Refresh data'),
                ),
              if (active && v6)
                TextButton.icon(
                  onPressed: busy != null ? null : () => _cmd(p, 'log'),
                  icon: const Icon(Icons.bug_report_outlined, size: 16),
                  label: const Text('Get log'),
                ),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: blocked ? C.green : C.danger),
                onPressed: busy != null ? null : () => _block(p, !blocked),
                icon: Icon(blocked ? Icons.check_circle_outline : Icons.block, size: 16),
                label: Text(blocked ? 'Allow' : 'Block'),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// One app log a phone sent (to find out why something does not work on that phone).
class LogPage extends StatelessWidget {
  final String vehicle;
  final Map<String, dynamic> log;
  const LogPage(this.vehicle, this.log, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = n(log['t']);
    return Scaffold(
      appBar: AppBar(title: Text('Log · ${log['model'] ?? vehicle}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        if (t != null) Text(dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(t.toInt())), style: tSmall),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: C.bg2, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.line)),
          child: SelectableText('${log['text'] ?? ''}',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: C.text, height: 1.35)),
        ),
      ]),
    );
  }
}
