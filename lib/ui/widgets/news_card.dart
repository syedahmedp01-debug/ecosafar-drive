import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../cloud/uploader.dart' show kAppVersion;
import '../../main.dart' show HomeShell;
import '../drive/design.dart';
import '../pages/energy_page.dart';
import '../pages/insights_page.dart';
import '../pages/share_page.dart';

/// Shown once after an update: what is new, with a tap to see it. A phone that was set up with this
/// version never sees it.
class NewsCard extends StatelessWidget {
  const NewsCard({super.key});

  static void done() {
    final cfg = AppState.I.cfg..seenVersion = kAppVersion;
    unawaited(cfg.save());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppState.I.cfg,
        builder: (context, _) {
          if (AppState.I.cfg.seenVersion == kAppVersion) return const SizedBox();
          Widget line(IconData icon, String title, String text, VoidCallback onTap) => InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(children: [
                    Icon(icon, size: 22, color: Hue.blue),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: dBody.copyWith(fontWeight: FontWeight.w600)),
                        Text(text, style: dSub),
                      ]),
                    ),
                    Icon(Icons.chevron_right, size: 18, color: C.faint),
                  ]),
                ),
              );
          return Panel(
            title: 'New in this version',
            edge: Hue.mGreen.withValues(alpha: 0.6),
            trailing: TextButton(onPressed: done, child: const Text('Got it')),
            child: Column(children: [
              line(Icons.verified_outlined, 'An honest percentage', 'Counted from what really went in and out, cell by cell', () => HomeShell.tab.value = 1),
              line(Icons.bolt_outlined, 'Where every unit goes', 'Driving, braking, speed and what you save', () => go(context, const EnergyPage())),
              line(Icons.auto_awesome_outlined, 'Insights', 'What the app found out about your car, with the proof', () => go(context, const InsightsPage())),
              line(Icons.share_location, 'Share', 'Your trip live for the family, and a battery passport', () => go(context, const SharePage())),
              line(Icons.widgets_outlined, 'On your phone', 'The car on the home screen, charging in the status bar', () => HomeShell.tab.value = 4),
            ]),
          );
        },
      );
}
