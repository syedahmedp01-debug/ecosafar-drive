import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/theme.dart';

export 'kit.dart';

Future<bool> requireAdmin(BuildContext context) async {
  final a = AppState.I.admin;
  if (a.unlocked) return true;
  final ctrl = TextEditingController();
  String? err;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setS) {
      void go() {
        final e = a.unlock(ctrl.text);
        if (e == null) {
          Navigator.pop(c, true);
        } else {
          setS(() => err = e);
        }
      }

      return AlertDialog(
        backgroundColor: C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(children: [
          Icon(Icons.lock_outline, color: C.green),
          SizedBox(width: 8),
          Text('EcoSafar admin', style: tTitle),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Settings are locked. Enter the EcoSafar admin password.', style: tSmall),
          const SizedBox(height: 14),
          TextField(
            controller: ctrl,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(labelText: 'Admin password', errorText: err),
            onSubmitted: (_) => go(),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: go, child: const Text('Unlock')),
        ],
      );
    }),
  );
  return ok == true;
}

