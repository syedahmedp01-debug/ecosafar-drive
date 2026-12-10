import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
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
      const Hint('EcoSafar Admin 1.0 · only for the company owner. Keep this phone locked.'),
    ]);
  }
}
