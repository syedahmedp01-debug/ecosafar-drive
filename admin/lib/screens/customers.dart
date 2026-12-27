import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../book.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../fleet.dart';
import '../ui/widgets/kit.dart';
import 'copy_panel.dart';
import 'enquiries.dart';

const kDriveApk = 'https://github.com/syedahmedp01-debug/ecosafar-drive/releases/download/latest/EcoSafar-Drive.apk';

/// 03001234567 -> 923001234567 (for WhatsApp links).
String waNumber(String phone) {
  var d = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('0')) d = '92${d.substring(1)}';
  return d;
}

Future<void> sendKeyOnWhatsApp(Customer c) async {
  final text = 'Assalam o Alaikum ${c.name}!\n\n'
      'Your EcoSafar Drive registration:\n'
      'Car number: ${c.vehicle}\n'
      'Key: ${c.key}\n\n'
      'Install the app: $kDriveApk\n'
      'Open it, tap "Start setup" and enter the car number and the key.\n\n'
      '${Customers.I.settings.site.isEmpty ? '' : 'On an iPhone or a computer, open your car in the browser with the same number and key:\n${Customers.I.settings.site}/my/\n\n'}'
      'EcoSafar';
  final to = waNumber(c.phone);
  final uri = Uri.parse('https://wa.me/${to.isEmpty ? '' : to}?text=${Uri.encodeComponent(text)}');
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Owner's list of customers with their keys, and phones waiting to be activated.
class CustomersScreen extends StatelessWidget {
  const CustomersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final b = Customers.I;
    return ListenableBuilder(
      listenable: Listenable.merge([b, Fleet.I]),
      builder: (context, _) {
        final pend = b.pending;
        return RefreshIndicator(
          onRefresh: b.refresh,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
            Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
              Text('Customers', style: tHeader.copyWith(fontSize: 30)),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (b.loading) const Padding(padding: EdgeInsets.only(right: 8), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
                Flexible(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CustomerForm())),
                    icon: const Icon(Icons.person_add_alt_1, size: 18),
                    label: const Text('Add customer', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ]),
            ]),
            const SizedBox(height: 12),
            if (b.error != null) Box(child: Hint(b.error!, color: C.warn, icon: Icons.cloud_off_outlined)),
            if (Fleet.I.version >= 11) const EnquiriesTile(),
            if (pend.isNotEmpty)
              Box(
                title: 'Waiting for you to activate',
                accent: C.warn,
                child: Column(children: [for (final p in pend) _PendingRow(p)]),
              ),
            if (b.loaded && b.customers.isEmpty)
              const Box(
                child: EmptyNote(Icons.person_add_alt_1,
                    'No customers yet. Tap "Add customer": you get a key to send the customer on WhatsApp.'),
              ),
            for (final c in b.customers) _CustomerCard(c),
            const Hint('The customer types the car number and the key in EcoSafar Drive. Only registered phones '
                'can send data. If a customer can\'t, they tap "Ask EcoSafar to activate" and the phone shows up above.'),
          ]),
        );
      },
    );
  }
}

class _PendingRow extends StatelessWidget {
  final Phone p;
  const _PendingRow(this.p);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(p.code, style: numStyle(26, color: C.warn)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name.isEmpty ? 'Unknown' : p.name, style: tTitle.copyWith(fontSize: 15)),
              Text([
                if (p.phone.isNotEmpty) p.phone,
                if (p.asked.isNotEmpty) 'car ${p.asked}',
                if (p.requested != null) ago(p.requested),
              ].join(' · '), style: tSmall),
              if (p.model.isNotEmpty) Text(p.model, style: tSmall),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _activate(context, p),
              icon: const Icon(Icons.check, size: 18),
              label: const Text('Activate'),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            onPressed: () async {
              if (!await confirm(context, 'Reject this phone?', '${p.name} (code ${p.code}) will be blocked.',
                  yes: 'Reject', danger: true)) {
                return;
              }
              final e = await Customers.I.change(() => Api.I.block(p.id));
              if (context.mounted) toast(context, e ?? 'Phone blocked');
            },
            child: const Text('Reject'),
          ),
        ]),
      ]),
    );
  }
}

/// Picks the customer (car) for a phone, then activates it.
Future<void> _activate(BuildContext context, Phone p) async {
  final cs = Customers.I.customers;
  if (cs.isEmpty) {
    toast(context, 'Add the customer first, then activate the phone.');
    return;
  }
  String norm(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final guess = cs.where((c) => norm(c.vehicle) == norm(p.asked) || (p.phone.isNotEmpty && waNumber(c.phone) == waNumber(p.phone)));
  final picked = await showModalBottomSheet<Customer>(
    context: context,
    backgroundColor: C.card,
    builder: (c) => SafeArea(
      child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
        Text('Which car is ${p.name}\'s phone for?', style: tTitle),
        const SizedBox(height: 8),
        for (final x in [...guess, ...cs.where((c) => !guess.contains(c))])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(guess.contains(x) ? Icons.star : Icons.directions_car_outlined,
                color: guess.contains(x) ? C.green : C.muted),
            title: Text(x.vehicle, style: tBody),
            subtitle: Text('${x.name} · ${x.phone}', style: tSmall),
            onTap: () => Navigator.pop(c, x),
          ),
      ]),
    ),
  );
  if (picked == null) return;
  final e = await Customers.I.change(() => Api.I.activate(p.id, picked.vehicle));
  debugPrint('ADMIN: activate ${p.code} -> ${picked.vehicle}: ${e ?? 'ok'}');
  if (context.mounted) toast(context, e ?? 'Activated for ${picked.vehicle}. The phone continues by itself.');
}

class _CustomerCard extends StatelessWidget {
  final Customer c;
  const _CustomerCard(this.c);

  @override
  Widget build(BuildContext context) {
    final phones = Customers.I.phonesOf(c.vehicle);
    final active = phones.where((p) => p.active && !p.web).length;
    return Box(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerPage(c.vehicle))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 6, children: [
            Text.rich(TextSpan(children: [TextSpan(text: c.vehicle, style: tTitle), TextSpan(text: '   ${c.name}', style: tBody)]), maxLines: 1, overflow: TextOverflow.ellipsis),
            Pill(active == 0 ? 'Not registered' : '$active phone${active == 1 ? '' : 's'}',
                color: active == 0 ? C.warn : C.green,
                icon: active == 0 ? Icons.hourglass_empty : Icons.phone_android),
          ]),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Text('KEY', style: tLabel),
          const SizedBox(width: 10),
          Expanded(
            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(c.key, style: numStyle(20, color: C.green))),
          ),
          IconButton(
            tooltip: 'Copy key',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: c.key));
              toast(context, 'Key copied');
            },
            icon: Icon(Icons.copy, size: 20, color: C.muted),
          ),
          IconButton(
            tooltip: 'Send on WhatsApp',
            onPressed: () => sendKeyOnWhatsApp(c),
            icon: const Icon(Icons.send, size: 20, color: C.green),
          ),
        ]),
      ]),
    );
  }
}

/// One customer: details, key, phones (block / unblock), edit.
class CustomerPage extends StatelessWidget {
  final String vehicle;
  const CustomerPage(this.vehicle, {super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Customers.I,
      builder: (context, _) {
        final b = Customers.I;
        final c = b.customers.where((x) => x.vehicle == vehicle).firstOrNull;
        if (c == null) return Scaffold(appBar: AppBar(), body: Center(child: Text('Not found', style: tBody)));
        final phones = b.phonesOf(c.vehicle);
        return Scaffold(
          appBar: AppBar(title: Text(c.vehicle), actions: [
            IconButton(
              tooltip: 'Edit',
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerForm(edit: c))),
              icon: const Icon(Icons.edit_outlined),
            ),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
            Box(
              title: 'Customer',
              child: Column(children: [
                KV('Name', c.name),
                KV('Phone', c.phone),
                KV('Car', c.model),
                KV('Battery', '${c.cells}S ${c.ah.toStringAsFixed(0)} Ah'),
                if (c.date.isNotEmpty) KV('Converted', c.date),
                if (c.cost > 0) KV('Price', 'Rs ${c.cost.toStringAsFixed(0)}'),
              ]),
            ),
            Box(
              title: 'Registration key',
              accent: C.green,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.key, style: numStyle(34, color: C.green)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => sendKeyOnWhatsApp(c),
                      icon: const Icon(Icons.send, size: 18),
                      label: const Text('WhatsApp'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: c.key));
                        toast(context, 'Key copied');
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy'),
                    ),
                  ),
                ]),
                TextButton(
                  onPressed: () async {
                    if (!await confirm(context, 'New key?',
                        'The old key stops working for new phones. Phones already registered keep working.',
                        yes: 'Make new key')) {
                      return;
                    }
                    final e = await Customers.I.change(() => Api.I.resetKey(c.vehicle));
                    if (context.mounted) toast(context, e ?? 'New key made');
                  },
                  child: const Text('Make a new key'),
                ),
              ]),
            ),
            Box(
              title: 'Phones',
              child: phones.isEmpty
                  ? const EmptyNote(Icons.phone_android, 'No phone registered yet. Send the key to the customer.')
                  : Column(children: [
                      for (final p in phones)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(p.blocked ? Icons.block : (p.web ? Icons.language : Icons.phone_android), color: p.blocked ? C.danger : C.green),
                          title: Text('${p.name.isEmpty ? 'Phone' : p.name}${p.model.isEmpty ? '' : ' · ${p.model}'}',
                              style: tBody),
                          subtitle: Text(
                              [
                                p.blocked ? 'Blocked' : (p.via == 'owner' ? 'Activated by you' : 'Registered with key'),
                                if (p.web) 'My EcoSafar in a browser' else if (p.app.isNotEmpty) 'app ${p.app}',
                                if (p.seen != null) 'seen ${ago(p.seen)}',
                              ].join(' · '),
                              style: tSmall),
                          trailing: TextButton(
                            onPressed: () async {
                              if (p.blocked) {
                                final e = await Customers.I.change(() => Api.I.activate(p.id, c.vehicle));
                                if (context.mounted) toast(context, e ?? 'Phone allowed again');
                                return;
                              }
                              if (!await confirm(context, 'Block this phone?',
                                  'Its data will no longer be accepted. You can allow it again later.',
                                  yes: 'Block', danger: true)) {
                                return;
                              }
                              final e = await Customers.I.change(() => Api.I.block(p.id));
                              if (context.mounted) toast(context, e ?? 'Phone blocked');
                            },
                            child: Text(p.blocked ? 'Allow' : 'Block'),
                          ),
                          onLongPress: () => _deletePhone(context, p),
                        ),
                      const Hint('Press and hold a phone to delete it.'),
                    ]),
            ),
            Box(
              title: 'Delete',
              accent: C.danger,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Removes the customer, the key and the phones, and takes the car out of the fleet. You choose if the recorded data goes too.',
                    style: tSmall),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: C.danger),
                  onPressed: () => deleteCarDialog(context, c.vehicle),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text('Delete ${c.vehicle}'),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

Future<void> _deletePhone(BuildContext context, Phone p) async {
  if (!await confirm(context, 'Delete ${p.model.isEmpty ? 'this phone' : p.model}?',
      'It can send nothing until it registers again. What it recorded stays.', yes: 'Delete', danger: true)) {
    return;
  }
  final e = await Customers.I.change(() => Api.I.deletePhone(p.id));
  if (context.mounted) toast(context, _old(e) ?? 'Phone deleted');
}

String? _old(String? e) => e == 'unknown action' ? 'This needs server version 7. Update the script first.' : e;

/// Deletes a car after the owner typed its number. Returns to the first page when done.
Future<void> deleteCarDialog(BuildContext context, String vehicle) async {
  final nav = Navigator.of(context);
  final done = await showDialog<bool>(context: context, builder: (_) => _DeleteCarDialog(vehicle));
  if (done != true) return;
  Fleet.I.refresh();
  nav.popUntil((r) => r.isFirst);
}

class _DeleteCarDialog extends StatefulWidget {
  final String vehicle;
  const _DeleteCarDialog(this.vehicle);
  @override
  State<_DeleteCarDialog> createState() => _DeleteCarDialogState();
}

class _DeleteCarDialogState extends State<_DeleteCarDialog> {
  final typed = TextEditingController();
  bool data = false, busy = false;
  String? err;

  @override
  void dispose() {
    typed.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() {
      busy = true;
      err = null;
    });
    final e = await Customers.I.change(() => Api.I.deleteCar(widget.vehicle, typed.text, data: data));
    if (!mounted) return;
    if (e == null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      busy = false;
      err = _old(e);
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: C.card,
        title: Text('Delete ${widget.vehicle}?', style: tTitle),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('The customer, the key and the phones are removed for good. The customer\'s app stops sending.', style: tSmall),
            NotCopiedWarning(widget.vehicle, Fleet.I.cars),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: data,
              onChanged: busy ? null : (v) => setState(() => data = v == true),
              title: Text('Also delete the recorded data', style: tBody),
              subtitle: Text('Trips, charging and events cannot be brought back. The files stay in the Google Drive trash for 30 days.', style: tSmall),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: typed,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: 'Type ${widget.vehicle} to confirm'),
            ),
            if (err != null) Hint(err!, color: C.danger, icon: Icons.error_outline),
          ]),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.danger),
            onPressed: busy || normVid(typed.text) != normVid(widget.vehicle) ? null : _go,
            child: Text(busy ? 'Deleting…' : 'Delete'),
          ),
        ],
      );
}

/// Add a customer (the server makes the key) or edit one.
class CustomerForm extends StatefulWidget {
  final Customer? edit;

  /// A new customer who asked on the website: name, phone and car are filled in.
  final Lead? from;
  const CustomerForm({super.key, this.edit, this.from});
  @override
  State<CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<CustomerForm> {
  late final c = widget.edit;
  late final vid = TextEditingController(text: c?.vehicle ?? _nextNumber());
  late final name = TextEditingController(text: c?.name ?? widget.from?.name ?? '');
  late final phone = TextEditingController(text: c?.phone ?? widget.from?.phone ?? '');
  late final model = TextEditingController(text: c?.model ?? ((widget.from?.car ?? '').isEmpty ? 'Suzuki Mehran EV' : widget.from!.car));
  late final cells = TextEditingController(text: '${c?.cells ?? 24}');
  late final ah = TextEditingController(text: (c?.ah ?? 305).toStringAsFixed(0));
  late final date = TextEditingController(text: c?.date ?? _today());
  late final cost = TextEditingController(text: (c?.cost ?? 0) > 0 ? c!.cost.toStringAsFixed(0) : '');
  bool busy = false;
  String? err;

  static String _today() {
    final d = DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// ES-01, ES-02, … : the next free EcoSafar number.
  static String _nextNumber() {
    var max = 0;
    for (final x in Customers.I.customers) {
      final m = RegExp(r'^ES-?(\d+)$', caseSensitive: false).firstMatch(x.vehicle);
      if (m != null) max = max < int.parse(m.group(1)!) ? int.parse(m.group(1)!) : max;
    }
    return 'ES-${(max + 1).toString().padLeft(2, '0')}';
  }

  Future<void> _save() async {
    if (vid.text.trim().isEmpty || name.text.trim().isEmpty) {
      setState(() => err = 'Car number and name are needed.');
      return;
    }
    setState(() {
      busy = true;
      err = null;
    });
    final data = {
      'vehicle': vid.text.trim(),
      'name': name.text.trim(),
      'phone': phone.text.trim(),
      'model': model.text.trim(),
      'cells': int.tryParse(cells.text.trim()) ?? 24,
      'ah': parseNum(ah.text) ?? 305,
      'date': date.text.trim(),
      'cost': parseNum(cost.text) ?? 0,
    };
    final e = await Customers.I.change(() => Api.I.saveCustomer(data, edit: c != null));
    debugPrint('ADMIN: save customer ${data['vehicle']}: ${e ?? 'ok'}');
    if (!mounted) return;
    setState(() => busy = false);
    if (e != null) {
      setState(() => err = e);
      return;
    }
    if (c != null) {
      Navigator.pop(context);
      return;
    }
    if (widget.from != null) unawaited(Leads.I.save(widget.from!.id, status: 'won'));
    String norm(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final saved = Customers.I.customers.where((x) => norm(x.vehicle) == norm(vid.text)).firstOrNull;
    Navigator.pop(context);
    if (saved != null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerPage(saved.vehicle)));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(c == null ? 'Add customer' : 'Edit ${c!.vehicle}')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
          if (c == null) TextIn(vid, 'Car number', hint: 'Your EcoSafar number, e.g. ES-02 (or the registration plate)'),
          TextIn(name, 'Customer name'),
          TextIn(phone, 'Customer phone (WhatsApp)', type: TextInputType.phone),
          TextIn(model, 'Car model'),
          Row(children: [
            Expanded(child: NumField(cells, 'Cells in series', decimal: false)),
            const SizedBox(width: 12),
            Expanded(child: NumField(ah, 'Cell capacity (Ah)')),
          ]),
          TextIn(date, 'Conversion date'),
          NumField(cost, 'Conversion price (Rs)', hint: 'Optional. Shows the customer their payback time.'),
          FilledButton(
            onPressed: busy ? null : _save,
            child: Text(busy ? 'Saving…' : (c == null ? 'Save and make key' : 'Save')),
          ),
          if (err != null) Hint(err!, color: C.danger, icon: Icons.error_outline),
          if (c == null)
            const Hint('The server makes a key like K7M4-Q2XP. Send it to the customer on WhatsApp from the next screen.'),
        ]),
      );
}
