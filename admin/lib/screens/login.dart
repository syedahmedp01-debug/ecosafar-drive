import 'package:flutter/material.dart';

import '../api.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';

/// First screen: connect to the EcoSafar Fleet server. The first time, the owner
/// creates the password (once, it cannot be changed); after that it is remembered.
class LoginScreen extends StatefulWidget {
  final VoidCallback onDone;
  const LoginScreen({super.key, required this.onDone});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final server = TextEditingController(text: Api.I.server);
  final pw1 = TextEditingController();
  final pw2 = TextEditingController();
  bool editServer = Api.I.server.isEmpty;
  bool? hasPassword; // null = not asked yet
  bool busy = false;
  String? err;

  @override
  void initState() {
    super.initState();
    if (Api.I.server.isNotEmpty) _check();
  }

  Future<void> _check() async {
    setState(() {
      busy = true;
      err = null;
    });
    Api.I.server = server.text.trim();
    try {
      final h = await Api.I.hasPassword();
      setState(() {
        hasPassword = h;
        editServer = false;
      });
    } catch (e) {
      setState(() {
        err = e.toString();
        editServer = true;
      });
    } finally {
      setState(() => busy = false);
    }
  }

  Future<void> _go() async {
    final p = pw1.text;
    if (hasPassword == false) {
      if (p.length < 8) {
        setState(() => err = 'Use at least 8 characters');
        return;
      }
      if (p != pw2.text) {
        setState(() => err = 'The two passwords are different');
        return;
      }
    }
    setState(() {
      busy = true;
      err = null;
    });
    try {
      if (hasPassword == false) {
        await Api.I.setup(p);
      } else {
        await Api.I.login(p);
      }
      debugPrint('ADMIN: signed in');
      widget.onDone();
    } catch (e) {
      setState(() => err = e is ApiError && e.wrongPassword ? 'Wrong password' : e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final creating = hasPassword == false;
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(22, 40, 22, 24), children: [
          const Row(children: [BrandMark(size: 46), SizedBox(width: 12), BrandWordmark(size: 32)]),
          const SizedBox(height: 6),
          const Text('Admin · owner\'s view of every car', style: tSmall),
          const SizedBox(height: 34),
          if (editServer) ...[
            const Text('Server link', style: tTitle),
            const SizedBox(height: 6),
            const Text('The web-app link of your EcoSafar Fleet script (it ends in /exec).', style: tSmall),
            const SizedBox(height: 12),
            TextIn(server, 'Server link', type: TextInputType.url),
            FilledButton(onPressed: busy ? null : _check, child: Text(busy ? 'Checking…' : 'Continue')),
          ] else if (hasPassword == null) ...[
            const Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator())),
          ] else ...[
            Text(creating ? 'Create the owner password' : 'Owner password', style: tTitle),
            const SizedBox(height: 6),
            Text(
                creating
                    ? 'This password protects all customer data and locations. It is set once and cannot be changed. '
                        'Use 8+ characters and write it down somewhere safe.'
                    : 'Enter the owner password. The app remembers it on this phone.',
                style: tSmall),
            const SizedBox(height: 14),
            TextIn(pw1, creating ? 'New owner password' : 'Owner password', obscure: true),
            if (creating) TextIn(pw2, 'Repeat password', obscure: true),
            FilledButton(onPressed: busy ? null : _go, child: Text(busy ? 'Please wait…' : (creating ? 'Create and open' : 'Open'))),
            const SizedBox(height: 8),
            TextButton(onPressed: busy ? null : () => setState(() => editServer = true), child: const Text('Change server')),
          ],
          if (err != null) ...[const SizedBox(height: 12), Hint(err!, color: C.danger, icon: Icons.error_outline)],
        ]),
      ),
    );
  }
}
