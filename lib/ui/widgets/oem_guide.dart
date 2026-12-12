import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/theme.dart';
import '../../platform/native.dart';
import 'kit.dart';

/// The phone brand's own battery manager can close EcoSafar even when every Android setting is
/// right. These are the exact steps per brand, with buttons to the right screens. The customer (or
/// EcoSafar staff) ticks "Done"; the app reports it to EcoSafar with the phone's health.
class OemGuide extends StatefulWidget {
  final VoidCallback? onChanged;
  const OemGuide({super.key, this.onChanged});

  /// Brands with their own background killers (lower-case Build.MANUFACTURER).
  static String? family(String brand) {
    final b = brand.toLowerCase();
    if (['xiaomi', 'redmi', 'poco'].contains(b)) return 'xiaomi';
    if (['oppo', 'realme', 'oneplus'].contains(b)) return 'oppo';
    if (['vivo', 'iqoo'].contains(b)) return 'vivo';
    if (['infinix', 'tecno', 'itel'].contains(b)) return 'transsion';
    if (['huawei', 'honor'].contains(b)) return 'huawei';
    if (b == 'samsung') return 'samsung';
    return null;
  }

  @override
  State<OemGuide> createState() => _OemGuideState();
}

class _OemGuideState extends State<OemGuide> {
  String brand = '';

  @override
  void initState() {
    super.initState();
    Native.health().then((h) {
      if (mounted) setState(() => brand = '${h['brand'] ?? ''}');
    });
  }

  List<(String, String, Future<void> Function()?)> _steps(String fam) {
    Future<void> auto() async {
      if (!await Native.openAutostartSettings()) await Native.openAppInfo();
    }

    Future<void> info() => Native.openAppInfo();
    const lock = ('Lock EcoSafar in Recents',
        'Open the Recents screen (square button or swipe up and hold), long-press EcoSafar Drive, tap the lock.', null);
    return switch (fam) {
      'xiaomi' => [
          ('Autostart: ON', 'Turn on Autostart for EcoSafar Drive.', auto),
          ('Battery saver: No restrictions', 'App info › Battery saver › No restrictions.', info),
          lock,
        ],
      'oppo' => [
          ('Auto launch: ON', 'Allow Auto launch / Startup for EcoSafar Drive.', auto),
          ('Battery: Allow background activity', 'App info › Battery › Allow background activity (and turn off Optimise).',
              info),
          lock,
        ],
      'vivo' => [
          ('Background power: Allow', 'App info › Battery › High background power consumption: Allow.', info),
          ('Autostart: ON', 'Turn on Autostart for EcoSafar Drive.', auto),
          lock,
        ],
      'transsion' => [
          ('Auto-start: ON', 'Phone Master › App management › Auto-start: allow EcoSafar Drive.', auto),
          ('Battery: No restrictions', 'App info › Battery › Allow background activity / No restrictions.', info),
          lock,
        ],
      'huawei' => [
          ('App launch: Manage manually', 'App launch › EcoSafar Drive › Manage manually, all three switches ON.', auto),
          lock,
        ],
      'samsung' => [
          ('Battery: Unrestricted', 'App info › Battery › Unrestricted.', info),
          ('Never sleeping apps', 'Settings › Battery › Background usage limits › Never sleeping apps › add EcoSafar Drive.',
              null),
        ],
      _ => const [],
    };
  }

  @override
  Widget build(BuildContext context) {
    final cfg = AppState.I.cfg;
    final fam = OemGuide.family(brand);
    if (brand.isEmpty) return const SizedBox.shrink();
    if (fam == null) {
      return const Box(
        padding: EdgeInsets.all(14),
        child: Row(children: [
          Icon(Icons.check_circle, color: C.green),
          SizedBox(width: 12),
          Expanded(
            child: Text('This phone has no extra battery manager to set (Google Pixel and similar).', style: tSmall),
          ),
        ]),
      );
    }
    return Box(
      accent: cfg.oemDone ? C.green : C.warn,
      title: '$brand: 1 more step',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$brand phones close background apps to save battery. Set these once so EcoSafar keeps recording:',
            style: tSmall),
        const SizedBox(height: 8),
        for (final (t, sub, go) in _steps(fam))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              const Icon(Icons.arrow_right, color: C.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t, style: tBody.copyWith(fontWeight: FontWeight.w600)),
                  Text(sub, style: tSmall),
                ]),
              ),
              if (go != null) TextButton(onPressed: go, child: const Text('Open')),
            ]),
          ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: cfg.oemDone,
          onChanged: (v) async {
            cfg.oemDone = v ?? false;
            await cfg.save();
            setState(() {});
            widget.onChanged?.call();
          },
          title: const Text('Done: I have set these', style: tBody),
        ),
      ]),
    );
  }
}
