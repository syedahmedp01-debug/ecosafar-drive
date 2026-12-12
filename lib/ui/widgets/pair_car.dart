import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/theme.dart';
import '../../platform/native.dart';
import 'kit.dart';

/// For phones set up before v2.6: pair the app with the car's BMS through Android's companion
/// system (battery exemption). Shown on Home until done; hidden on phones that don't support it.
class PairCarBanner extends StatefulWidget {
  const PairCarBanner({super.key});

  @override
  State<PairCarBanner> createState() => _PairCarBannerState();
}

class _PairCarBannerState extends State<PairCarBanner> {
  bool show = false, busy = false;
  String? msg;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final mac = AppState.I.cfg.bmsId;
    final need = mac.isNotEmpty && await Native.carSupported() && !await Native.carPaired(mac);
    if (mounted) setState(() => show = need);
  }

  @override
  Widget build(BuildContext context) {
    if (!show) return const SizedBox.shrink();
    return Box(
      accent: C.blue,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Row(children: [
          Icon(Icons.link, color: C.blue),
          SizedBox(width: 10),
          Expanded(child: Text('Pair EcoSafar with your car', style: tTitle)),
        ]),
        const SizedBox(height: 6),
        const Text('One tap on "Allow". Android then stops limiting the app\'s battery use and lets it restart '
            'itself in the background. Stand next to the car with the BMS on.', style: tSmall),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: busy
              ? null
              : () async {
                  setState(() {
                    busy = true;
                    msg = null;
                  });
                  final r = await AppState.I.bms.pairAgain();
                  if (!mounted) return;
                  setState(() {
                    busy = false;
                    msg = (r == 'ok' || r == 'already')
                        ? null
                        : 'Not paired yet ($r). Stand next to the car with the BMS on, then try again.';
                  });
                  await _check();
                },
          icon: busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.link, size: 18),
          label: Text(busy ? 'Pairing… tap Allow' : 'Pair now'),
        ),
        if (msg != null) Hint(msg!, color: C.warn, icon: Icons.info_outline),
      ]),
    );
  }
}
