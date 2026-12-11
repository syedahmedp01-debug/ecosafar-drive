import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../platform/native.dart';
import '../../platform/perms.dart';
import 'kit.dart';

/// "Autostart": brands like Infinix, Tecno, Xiaomi, Oppo and Vivo have their own switch.
/// Google Pixel (and stock Android) has none: there the app starts by itself after a
/// restart when Location is "all the time" and Battery is "Unrestricted".
class AutostartRow extends StatelessWidget {
  const AutostartRow({super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: Native.hasAutostartScreen(),
        builder: (context, snap) {
          if (!snap.hasData) return const SizedBox.shrink();
          if (!snap.data!) {
            return const Box(
              padding: EdgeInsets.all(14),
              child: Row(children: [
                Icon(Icons.check_circle, color: C.green),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                      'This phone has no "Autostart" setting (Google Pixel and similar), and none is needed. '
                      'EcoSafar starts by itself after the phone restarts, in the background with its notification, '
                      'when "Location: all the time" and "Battery: Unrestricted" are on.',
                      style: tSmall),
                ),
              ]),
            );
          }
          return Box(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              const Icon(Icons.phone_android, color: C.muted),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('This phone has an "Autostart" setting: turn it on for EcoSafar Drive, '
                    'so it starts by itself after a restart.', style: tSmall),
              ),
              TextButton(
                onPressed: () async {
                  if (!await Native.openAutostartSettings()) await Perms.appSettings();
                },
                child: const Text('Open'),
              ),
            ]),
          );
        },
      );
}
