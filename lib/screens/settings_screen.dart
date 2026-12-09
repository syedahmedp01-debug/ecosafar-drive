import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../app_state.dart';
import '../bms_service.dart';
import '../jk_protocol.dart';
import '../main.dart' show TopBar;
import '../theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final a = AppState.I;
  late final Map<String, TextEditingController> c;

  @override
  void initState() {
    super.initState();
    final s = a.settings;
    c = {
      'ratedAh': TextEditingController(text: f0(s.ratedAh)),
      'reservePct': TextEditingController(text: f0(s.reservePct)),
      'defaultKmPerAh': TextEditingController(text: f2(s.defaultKmPerAh)),
      'ratedCycles': TextEditingController(text: f0(s.ratedCycles)),
      'kwhPrice': TextEditingController(text: f0(s.kwhPrice)),
      'petrolPrice': TextEditingController(text: f0(s.petrolPrice)),
      'petrolKmL': TextEditingController(text: f1(s.petrolKmL)),
    };
  }

  double _v(String k, double old) => double.tryParse(c[k]!.text.trim()) ?? old;

  Future<void> _save() async {
    final s = a.settings;
    s.ratedAh = _v('ratedAh', s.ratedAh);
    s.reservePct = _v('reservePct', s.reservePct).clamp(0, 30).toDouble();
    s.defaultKmPerAh = _v('defaultKmPerAh', s.defaultKmPerAh);
    s.ratedCycles = _v('ratedCycles', s.ratedCycles);
    s.kwhPrice = _v('kwhPrice', s.kwhPrice);
    s.petrolPrice = _v('petrolPrice', s.petrolPrice);
    s.petrolKmL = _v('petrolKmL', s.petrolKmL);
    await s.save();
    a.bms.demoRatedAh = s.ratedAh;
    await a.engine.refresh();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved')));
  }

  Widget _field(String k, String label, String hint) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: TextField(
          controller: c[k],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, helperText: hint, isDense: true, border: const OutlineInputBorder()),
        ),
      );

  Future<void> _export() async {
    final dir = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
    final db = a.db.db;
    final out = <String>[];
    for (final t in ['trips', 'charges', 'daily', 'capacity']) {
      final rows = await db.query(t);
      final f = File(p.join(dir.path, 'ecosafar_$t.csv'));
      final head = rows.isEmpty ? '' : rows.first.keys.join(',');
      await f.writeAsString([head, ...rows.map((r) => r.values.join(','))].join('\n'));
      out.add(f.path);
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Saved 4 CSV files to ${dir.path}'), duration: const Duration(seconds: 6)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: a.bms,
      builder: (context, _) {
        final bms = a.bms;
        return ListView(padding: const EdgeInsets.only(bottom: 30), children: [
          const TopBar('Settings'),
          Panel(
            title: 'BMS connection',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(bms.status),
              if (bms.parser.model.isNotEmpty)
                Note('${bms.parser.model} · HW ${bms.parser.hwVersion} · SW ${bms.parser.swVersion}'),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (bms.state == LinkState.connected)
                  OutlinedButton(onPressed: bms.disconnect, child: const Text('Disconnect')),
                if (bms.state == LinkState.disconnected)
                  FilledButton(onPressed: bms.scan, child: const Text('Scan')),
                if (bms.state == LinkState.demo)
                  OutlinedButton(onPressed: bms.stopDemo, child: const Text('Stop demo')),
                if (bms.state == LinkState.disconnected)
                  OutlinedButton(onPressed: bms.startDemo, child: const Text('Demo mode')),
                if (bms.savedId != null)
                  TextButton(onPressed: bms.forget, child: const Text('Forget saved BMS')),
              ]),
              const SizedBox(height: 10),
              DropdownButtonFormField<JkLayout>(
                value: a.settings.layout,
                decoration: const InputDecoration(
                    labelText: 'Data layout', border: OutlineInputBorder(), isDense: true),
                items: const [
                  DropdownMenuItem(value: JkLayout.auto, child: Text('Auto-detect (recommended)')),
                  DropdownMenuItem(value: JkLayout.s32, child: Text('New firmware (32S frame)')),
                  DropdownMenuItem(value: JkLayout.s24, child: Text('Old firmware (24S frame)')),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  a.settings.layout = v;
                  a.settings.save();
                  bms.parser.layout = v;
                  bms.parser.detected = null;
                  setState(() {});
                },
              ),
              Note('Detected: ${bms.parser.detected?.name ?? '—'}'),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RawFramePage())),
                icon: const Icon(Icons.memory),
                label: const Text('Raw data viewer (for checking)'),
              ),
            ]),
          ),
          Panel(
            title: 'Battery',
            child: Column(children: [
              _field('ratedAh', 'Rated capacity (Ah)', 'Cell rating, e.g. 305'),
              _field('reservePct', 'Reserve kept out of range (%)', 'Range shows 0 km with this much left'),
              _field('defaultKmPerAh', 'Starting km per Ah', 'Used until 10 km of trips are logged'),
              _field('ratedCycles', 'Rated cycles at your depth of discharge', 'Used until fade is measured'),
            ]),
          ),
          Panel(
            title: 'Costs (for savings)',
            child: Column(children: [
              _field('kwhPrice', 'Electricity price (Rs per kWh)', 'Check your bill'),
              _field('petrolPrice', 'Petrol price (Rs per litre)', 'Update when prices change'),
              _field('petrolKmL', 'Petrol Mehran mileage (km per litre)', 'For the savings comparison'),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: FilledButton(onPressed: _save, child: const Text('Save settings')),
          ),
          Panel(
            title: 'Data',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              OutlinedButton.icon(onPressed: _export, icon: const Icon(Icons.download), label: const Text('Export CSV')),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Delete all logged data?'),
                      content: const Text('Trips, charging sessions, health history and usage will be erased.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
                      ],
                    ),
                  );
                  if (ok == true) await a.engine.wipe();
                },
                child: const Text('Delete all data', style: TextStyle(color: Brand.danger)),
              ),
            ]),
          ),
          const Center(child: Logo(size: 18)),
          const Center(
              child: Text('Drive Electric. Drive Clean.', style: TextStyle(color: Brand.muted, fontSize: 11))),
        ]);
      },
    );
  }
}

/// Shows the last raw frame with byte offsets so the decoding can be checked
/// against the JK app.
class RawFramePage extends StatelessWidget {
  const RawFramePage({super.key});
  @override
  Widget build(BuildContext context) {
    final bms = AppState.I.bms;
    return Scaffold(
      appBar: AppBar(title: const Text('Raw BMS frame')),
      body: ListenableBuilder(
        listenable: bms,
        builder: (context, _) {
          final f = bms.parser.lastFrame;
          final d = bms.last;
          if (f == null) return const Center(child: Text('No frame received yet'));
          final hex = StringBuffer();
          for (var i = 0; i < f.length; i += 16) {
            hex.write('${i.toString().padLeft(3)}: ');
            for (var j = i; j < i + 16 && j < f.length; j++) {
              hex.write('${f[j].toRadixString(16).padLeft(2, '0')} ');
            }
            hex.write('\n');
          }
          return ListView(padding: const EdgeInsets.all(12), children: [
            if (d != null)
              Panel(
                title: 'Decoded',
                child: Column(children: [
                  InfoLine('Frame type', '0x${f[4].toRadixString(16)}'),
                  InfoLine('Layout', bms.parser.detected?.name ?? bms.parser.layout.name),
                  InfoLine('Pack voltage', '${f2(d.voltage)} V (cells sum ${f2(d.cells.fold<double>(0, (x, y) => x + y))})'),
                  InfoLine('Current', '${f2(d.current)} A'),
                  InfoLine('SOC / remaining', '${d.soc}% / ${f1(d.remainingAh)} Ah'),
                  InfoLine('Nominal capacity', '${f1(d.nominalAh)} Ah'),
                  InfoLine('T1 / T2 / MOS', '${d.t1 ?? 'N/A'} / ${d.t2 ?? 'N/A'} / ${f1(d.mosTemp)} °C'),
                  InfoLine('Cycles', '${d.cycles}'),
                ]),
              ),
            const Note('If current or SOC here does not match the JK app, change Data layout in Settings, '
                'or send this frame to the developer.'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Clipboard.setData(ClipboardData(text: hex.toString())),
              icon: const Icon(Icons.copy),
              label: const Text('Copy frame'),
            ),
            const SizedBox(height: 8),
            SelectableText(hex.toString(), style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
          ]);
        },
      ),
    );
  }
}
