import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';

/// Google does not let the server use the internet yet, which only the AI needs. One tap opens Google's own page for it.
/// Back in the app the server is asked again, and [onAllowed] goes on with what the owner wanted.
class AllowCard extends StatefulWidget {
  final NetBlock block;
  final VoidCallback onAllowed;
  const AllowCard(this.block, {super.key, required this.onAllowed});
  @override
  State<AllowCard> createState() => _AllowCardState();
}

class _AllowCardState extends State<AllowCard> with WidgetsBindingObserver {
  late NetBlock block = widget.block;
  bool away = false, busy = false, still = false;
  String? note;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && away) _check();
  }

  String get _who => block.account.isEmpty ? 'the Google account that holds the script' : block.account;

  Future<void> _open(String page) async {
    away = true;
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(page), mode: LaunchMode.externalApplication);
    } catch (_) {
      // no browser: said below
    }
    if (!ok && mounted) setState(() => note = 'This phone could not open the page. Is a browser installed?');
  }

  Future<void> _check() async {
    if (busy) return;
    away = false;
    setState(() {
      busy = true;
      note = null;
    });
    try {
      final now = (await Api.I.aiStatus()).block;
      if (!mounted) return;
      if (now == null) return widget.onAllowed();
      block = now;
      still = true;
      note = 'Still not allowed. Google\'s page must show $_who, and every box must be ticked.'
          '${block.url.isEmpty ? '' : ' If that does not help, open the script, choose allowInternet next to Run and press Run.'}';
    } catch (e) {
      note = '$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _step(int i, String s) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 22, child: Text('$i.', style: tBody.copyWith(color: C.warn, fontWeight: FontWeight.w600))),
          Expanded(child: Text(s, style: tBody)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final steps = block.old
        ? const [
            'Paste server version 10.1 or newer over your script, save it and deploy a new version.',
            'Choose allowInternet next to Run, press Run, and tick every box Google shows.',
          ]
        : block.url.isNotEmpty
            ? ['Open Google\'s page and choose $_who.', 'Tick every box it shows, then tap Continue or Allow.', 'Come back to this app.']
            : ['Open the script with $_who.', 'Choose allowInternet next to Run and press Run.', 'Tick every box Google shows, then come back to this app.'];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: C.warn.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(18), border: Border.all(color: C.warn.withValues(alpha: 0.45))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.lock_open_outlined, size: 20, color: C.warn),
          const SizedBox(width: 10),
          Expanded(child: Text('Google must allow this once', style: tBody.copyWith(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 8),
        Text('Your server is not allowed to use the internet yet. Only the AI needs it: everything else works.', style: tSmall),
        for (final (i, s) in steps.indexed) _step(i + 1, s),
        if (note != null) Hint(note!, color: C.warn, icon: Icons.warning_amber_rounded),
        if (!block.old) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton.icon(
              onPressed: busy ? null : () => _open(block.page),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text(block.url.isNotEmpty ? 'Allow on Google' : 'Open the script'),
            ),
            TextButton(onPressed: busy ? null : _check, child: Text(busy ? 'Checking…' : 'Check again')),
            // the second way, for when Google's page did not do it
            if (still && block.url.isNotEmpty && block.script.isNotEmpty)
              TextButton(onPressed: busy ? null : () => _open(block.script), child: const Text('Open the script')),
          ]),
        ],
        const Hint('Google may warn that it has not verified the app. It is your own script: tap Advanced, then Go to EcoSafar Fleet.'),
      ]),
    );
  }
}
