import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../book.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';

class SettingsScreen extends StatelessWidget {
  final VoidCallback onSignOut;
  const SettingsScreen({super.key, required this.onSignOut});

  @override
  Widget build(BuildContext context) {
    final a = Api.I;
    Widget link(IconData i, String title, String sub, String url) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(i, color: C.green),
          title: Text(title, style: tBody),
          subtitle: Text(sub, style: tSmall),
          trailing: const Icon(Icons.open_in_new, color: C.faint, size: 18),
          onTap: url.isEmpty ? null : () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
      const Text('Settings', style: tHeader),
      const SizedBox(height: 12),
      const FleetSettingsBox(),
      Box(
        title: 'Your data in Google Drive',
        child: Column(children: [
          link(Icons.table_chart_outlined, 'EcoSafar Fleet Data (Google Sheet)', 'Every car, trip, charge, day and event',
              a.sheetUrl),
          link(Icons.folder_outlined, 'EcoSafar Fleet folder', 'Daily GPS and battery files per car', a.folderUrl),
        ]),
      ),
      const Box(
        title: 'How the data arrives',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              'Each customer\'s EcoSafar Drive app records the battery (from the BMS) and the phone\'s GPS all the time, '
              'even without internet. When the phone has mobile data or Wi-Fi it sends everything here: every 3 minutes '
              'while the car is used, every 15 minutes when it is parked. Nothing is lost while offline: it is sent later.',
              style: tSmall),
          SizedBox(height: 8),
          Text('A car shows "Offline" when its phone has sent nothing for 20 minutes: no internet, phone off, '
              'or the phone is not in the car.', style: tSmall),
        ]),
      ),
      Box(
        title: 'Server',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          KV('Link', a.server.length > 46 ? '${a.server.substring(0, 46)}…' : a.server),
          KV('Built into the app', kBuiltInServer.isNotEmpty ? 'yes' : 'no'),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout, size: 18),
            label: const Text('Sign out of this phone'),
          ),
        ]),
      ),
      const Hint('EcoSafar Admin 1.1 · only for the company owner. Keep this phone locked.'),
    ]);
  }
}

/// Settings every customer app follows: the EcoSafar box (later) and prices.
class FleetSettingsBox extends StatefulWidget {
  const FleetSettingsBox({super.key});
  @override
  State<FleetSettingsBox> createState() => _FleetSettingsBoxState();
}

class _FleetSettingsBoxState extends State<FleetSettingsBox> {
  final petrol = TextEditingController();
  final kwh = TextEditingController();
  String esp = 'off';
  bool filled = false, busy = false;

  void _fill() {
    final s = Customers.I.settings;
    esp = s.esp;
    petrol.text = s.petrol == null ? '' : s.petrol!.toStringAsFixed(0);
    kwh.text = s.kwh == null ? '' : s.kwh!.toStringAsFixed(0);
    filled = true;
  }

  Future<void> _save(Map<String, Object?> s, String done) async {
    setState(() => busy = true);
    final e = await Customers.I.change(() => Api.I.saveSettings(s));
    debugPrint('ADMIN: settings $s: ${e ?? 'ok'}');
    if (!mounted) return;
    setState(() => busy = false);
    toast(context, e ?? done);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Customers.I,
        builder: (context, _) {
          if (!filled && Customers.I.loaded) _fill();
          return Box(
            title: 'For all cars',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('EcoSafar box in the car', style: tTitle),
              const SizedBox(height: 4),
              const Text('For later, when the EcoSafar box (ESP32) is fitted. Off: the app sends data straight to '
                  'your server, as now. Optional: the app uses the box when the car has one. Required: every car '
                  'must have the box.', style: tSmall),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'off', label: Text('Off')),
                  ButtonSegment(value: 'optional', label: Text('Optional')),
                  ButtonSegment(value: 'required', label: Text('Required')),
                ],
                selected: {esp},
                onSelectionChanged: !Customers.I.loaded || busy
                    ? null
                    : (v) async {
                        final next = v.first;
                        debugPrint('ADMIN: box setting tapped $next');
                        if (next != 'off' &&
                            !await confirm(context, 'EcoSafar box: ${next == 'required' ? 'Required' : 'Optional'}?',
                                'The box is not built yet, so this changes nothing in the apps today. '
                                'Every car will follow this setting once the box arrives.',
                                yes: 'Save')) {
                          return;
                        }
                        setState(() => esp = next);
                        await _save({'esp': next}, 'Saved. All cars follow it at their next upload.');
                      },
              ),
              const SizedBox(height: 18),
              const Text('Prices (for the customers\' savings)', style: tTitle),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: NumField(petrol, 'Petrol Rs/litre')),
                const SizedBox(width: 12),
                Expanded(child: NumField(kwh, 'Electricity Rs/kWh')),
              ]),
              FilledButton(
                onPressed: !Customers.I.loaded || busy
                    ? null
                    : () => _save({'petrol': petrol.text.trim(), 'kwh': kwh.text.trim()},
                        'Prices saved. All cars update at their next upload.'),
                child: const Text('Save prices'),
              ),
              const Hint('Leave a price empty to let each car keep its own.'),
            ]),
          );
        },
      );
}
