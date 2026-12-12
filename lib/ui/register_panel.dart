import 'dart:async';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/theme.dart';
import '../data/config.dart';
import 'widgets/common.dart';

/// Registers this phone with EcoSafar. Two ways:
///  * the car number and the key EcoSafar gave the customer (e.g. K7M4-Q2XP), or
///  * "Ask EcoSafar to activate": the phone shows a 4-digit code and waits until
///    EcoSafar activates it from the EcoSafar Admin app. It moves on by itself.
/// Only registered phones can send data to the EcoSafar server.
class RegisterPanel extends StatefulWidget {
  final VoidCallback? onRegistered;
  const RegisterPanel({super.key, this.onRegistered});

  @override
  State<RegisterPanel> createState() => _RegisterPanelState();
}

class _RegisterPanelState extends State<RegisterPanel> {
  final a = AppState.I;
  bool ask = false;
  bool busy = false;
  bool customServer = !kHasBuiltInCloud;
  String? msg;
  Timer? _poll;

  late final vid = TextEditingController(text: a.cfg.vehicleId);
  final code = TextEditingController();
  late final name = TextEditingController(text: a.cfg.customerName);
  late final phone = TextEditingController(text: a.cfg.customerPhone);
  late final url = TextEditingController(text: a.cfg.cloudUrl);
  late final ukey = TextEditingController(text: a.cfg.cloudKey);

  @override
  void initState() {
    super.initState();
    if (a.cfg.regState == 'pending' && !a.cfg.registered) _startPoll();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _server() async {
    if (!customServer) return;
    a.cfg
      ..cloudUrl = url.text.trim()
      ..cloudKey = ukey.text.trim();
    await a.cfg.save();
  }

  Future<void> _run(Future<String?> Function() f) async {
    setState(() {
      busy = true;
      msg = null;
    });
    await _server();
    final r = await f();
    if (!mounted) return;
    setState(() => busy = false);
    if (r == null) {
      _done();
    } else if (r == 'pending') {
      _startPoll();
      setState(() {});
    } else {
      setState(() => msg = r);
    }
  }

  void _done() {
    _poll?.cancel();
    toast(context, 'Registered with EcoSafar: ${a.cfg.vehicleId}');
    setState(() {});
    widget.onRegistered?.call();
  }

  void _startPoll() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 8), (_) => _check(quiet: true));
  }

  Future<void> _check({bool quiet = false}) async {
    if (busy) return;
    if (!quiet) setState(() => busy = true);
    final r = await a.uploader.checkRegistration();
    if (!mounted) return;
    setState(() => busy = false);
    if (r == null) {
      _done();
    } else if (r != 'pending') {
      if (a.cfg.regState != 'pending') _poll?.cancel();
      setState(() => msg = r);
    } else if (!quiet) {
      setState(() => msg = 'Not activated yet. Please wait or call EcoSafar.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = a.cfg;
    if (cfg.registered) {
      return Hint('This phone is registered with EcoSafar: ${cfg.vehicleId}'
          '${cfg.customerName.isEmpty ? '' : ' · ${cfg.customerName}'}', color: C.green, icon: Icons.verified_outlined);
    }
    final children = <Widget>[];
    if (customServer) {
      children.addAll([
        TextIn(url, 'Server link', hint: 'https://script.google.com/macros/s/…/exec', type: TextInputType.url),
        TextIn(ukey, 'Server key', obscure: true),
      ]);
    }
    if (cfg.regState == 'pending') {
      children.addAll([
        Box(
          accent: C.blue,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('YOUR CODE', style: tLabel),
            const SizedBox(height: 4),
            Text(cfg.regCode.isEmpty ? '----' : cfg.regCode, style: numStyle(44, color: C.blue)),
            const SizedBox(height: 8),
            const Text('Request sent. EcoSafar will activate this phone; tell them this code if they ask. '
                'This screen moves on by itself.', style: tBody),
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 3),
          ]),
        ),
        Row(children: [
          OutlinedButton.icon(
            onPressed: busy ? null : () => _check(),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Check now'),
          ),
          const SizedBox(width: 10),
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    _poll?.cancel();
                    cfg.regState = '';
                    await cfg.save();
                    setState(() => msg = null);
                  },
            child: const Text('I have a key'),
          ),
        ]),
      ]);
    } else if (ask) {
      children.addAll([
        const Text('EcoSafar will activate this phone for you. Enter your name and phone number.', style: tBody),
        const SizedBox(height: 14),
        TextIn(name, 'Your name'),
        TextIn(phone, 'Your phone number', type: TextInputType.phone),
        TextIn(vid, 'Car number (if you know it)'),
        FilledButton.icon(
          onPressed: busy
              ? null
              : () {
                  if (name.text.trim().isEmpty || phone.text.trim().isEmpty) {
                    setState(() => msg = 'Enter your name and phone number.');
                    return;
                  }
                  _run(() => a.uploader.requestActivation(name.text, phone.text, vid.text));
                },
          icon: const Icon(Icons.send_outlined, size: 18),
          label: Text(busy ? 'Sending…' : 'Ask EcoSafar to activate'),
        ),
        TextButton(onPressed: busy ? null : () => setState(() => ask = false), child: const Text('I have a key')),
      ]);
    } else {
      children.addAll([
        const Text('Log in with the car number and the key you got from EcoSafar.', style: tBody),
        const Hint('The same car number and key work on every phone of your family. Each phone then sees the '
            'car\'s trips, charging, battery and location.'),
        const SizedBox(height: 14),
        TextIn(vid, 'Car number', hint: 'e.g. ES-01'),
        TextIn(code, 'Key from EcoSafar', hint: 'e.g. K7M4-Q2XP'),
        FilledButton.icon(
          onPressed: busy
              ? null
              : () {
                  if (vid.text.trim().isEmpty || code.text.trim().isEmpty) {
                    setState(() => msg = 'Enter the car number and the key.');
                    return;
                  }
                  _run(() => a.uploader.register(vid.text, code.text));
                },
          icon: busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.key_outlined, size: 18),
          label: Text(busy ? 'Checking…' : 'Register'),
        ),
        TextButton(
          onPressed: busy ? null : () => setState(() => ask = true),
          child: const Text('No key? Ask EcoSafar to activate this phone'),
        ),
      ]);
    }
    if (msg != null) children.add(Hint(msg!, color: C.warn, icon: Icons.error_outline));
    if (!customServer) {
      children.add(Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => setState(() => customServer = true),
          child: const Text('Use a different server', style: TextStyle(color: C.muted)),
        ),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

/// Stand-alone page (from More) for phones set up before registration existed.
class RegisterPage extends StatelessWidget {
  const RegisterPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Register with EcoSafar')),
        body: ListenableBuilder(
          listenable: AppState.I.cfg,
          builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            RegisterPanel(onRegistered: () {
              AppState.I.uploader.run(force: true);
            }),
          ]),
        ),
      );
}

String espLabel(String m) => switch (m) {
      'required' => 'Required (set by EcoSafar)',
      'optional' => 'Optional (set by EcoSafar)',
      _ => 'Not used',
    };
