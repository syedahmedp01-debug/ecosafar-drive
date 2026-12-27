import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../book.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../fleet.dart';
import '../ui/widgets/kit.dart';
import 'customers.dart';

/// The enquiries from the website, shared by the Customers tab and the enquiries page.
class Leads extends ChangeNotifier {
  static final Leads I = Leads._();
  Leads._();

  List<Lead> all = [];
  bool loaded = false, busy = false;
  String? error;

  void _take(LeadBox b) {
    all = b.leads;
    loaded = true;
    Fleet.I.leads = b.fresh; // the badge on the Customers tab
    Fleet.I.changed();
  }

  /// Null when it worked, otherwise what went wrong.
  Future<String?> _run(Future<LeadBox> Function() f) async {
    busy = true;
    notifyListeners();
    try {
      _take(await f());
      return error = null;
    } catch (e) {
      return error = '$e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<String?> refresh() => _run(Api.I.leads);
  Future<String?> save(String id, {String? status, String? note}) => _run(() => Api.I.saveLead(id, status: status, note: note));
  Future<String?> delete(String id) => _run(() => Api.I.deleteLead(id));

  void clear() {
    all = [];
    loaded = false;
    error = null;
  }
}

const _states = {'new': 'New', 'contacted': 'Contacted', 'won': 'Customer', 'lost': 'Closed'};
Color _color(String s) => switch (s) { 'new' => C.blue, 'contacted' => C.warn, 'won' => C.green, _ => C.muted };

/// The way to the enquiries, on top of the Customers tab.
class EnquiriesTile extends StatelessWidget {
  const EnquiriesTile({super.key});
  @override
  Widget build(BuildContext context) {
    final k = Fleet.I.leads, site = Customers.I.settings.site;
    return Box(
      accent: k > 0 ? C.blue : null,
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EnquiriesPage())),
      child: Row(children: [
        const Icon(Icons.mark_chat_unread_outlined, color: C.blue),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Enquiries from the website', style: tBody.copyWith(fontWeight: FontWeight.w600)),
            Text(k > 0 ? (k == 1 ? 'One is waiting for an answer' : '$k are waiting for an answer') : (site.isEmpty ? 'Enter your website address in Settings' : 'Nothing new'),
                style: tSmall),
          ]),
        ),
        if (k > 0) Pill('$k', color: C.blue),
        Icon(Icons.chevron_right, color: C.faint),
      ]),
    );
  }
}

/// People who asked about a conversion: answer them, keep a note, make them a customer.
class EnquiriesPage extends StatefulWidget {
  const EnquiriesPage({super.key});
  @override
  State<EnquiriesPage> createState() => _EnquiriesPageState();
}

class _EnquiriesPageState extends State<EnquiriesPage> {
  String pick = 'open';

  @override
  void initState() {
    super.initState();
    unawaited(Leads.I.refresh());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Leads.I,
        builder: (context, _) {
          final l = Leads.I;
          final shown = l.all.where((x) => pick == 'all' || (pick == 'open' ? x.open : x.status == pick)).toList();
          return Scaffold(
            appBar: AppBar(title: const Text('Enquiries'), actions: [
              if (l.busy) const Padding(padding: EdgeInsets.all(18), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
            ]),
            body: RefreshIndicator(
              onRefresh: l.refresh,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final (k, name) in const [('open', 'Open'), ('won', 'Customers'), ('lost', 'Closed'), ('all', 'All')])
                    ChoiceChip(label: Text(name), selected: pick == k, onSelected: (_) => setState(() => pick = k)),
                ]),
                const SizedBox(height: 12),
                if (l.error != null) Box(child: Hint(l.error!, color: C.warn, icon: Icons.cloud_off_outlined)),
                if (l.loaded && shown.isEmpty)
                  Box(child: EmptyNote(Icons.mark_chat_read_outlined, l.all.isEmpty ? 'No enquiries yet. They come from the form on your website.' : 'Nothing here.')),
                for (final x in shown) _LeadCard(x),
              ]),
            ),
          );
        },
      );
}

class _LeadCard extends StatelessWidget {
  final Lead x;
  const _LeadCard(this.x);

  /// A new enquiry that was answered is not new any more.
  void _answered() {
    if (x.status == 'new') unawaited(Leads.I.save(x.id, status: 'contacted'));
  }

  Future<void> _open(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    _answered();
  }

  @override
  Widget build(BuildContext context) {
    final hello = x.urdu
        ? 'السلام علیکم ${x.name}، ایکو سفر سے رابطہ کرنے کا شکریہ۔ '
        : 'Assalam o Alaikum ${x.name}, thank you for writing to EcoSafar. ';
    return Box(
      accent: x.status == 'new' ? C.blue : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(x.name, style: tTitle, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Pill(_states[x.status] ?? x.status, color: _color(x.status)),
        ]),
        const SizedBox(height: 4),
        Text([ago(x.at), x.phone, x.city, x.car, if (x.km != null) '${thousands(x.km!)} km a month'].where((s) => s.isNotEmpty).join(' · '), style: tSmall),
        if (x.text.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(x.text, textDirection: x.urdu ? TextDirection.rtl : TextDirection.ltr, style: tBody.copyWith(height: x.urdu ? 1.7 : 1.35)),
        ],
        if (x.note.isNotEmpty) Hint(x.note, icon: Icons.edit_note),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 4, children: [
          FilledButton.icon(
              onPressed: () => _open('https://wa.me/${waNumber(x.phone)}?text=${Uri.encodeComponent(hello)}'),
              icon: const Icon(Icons.chat_outlined, size: 18),
              label: const Text('WhatsApp')),
          OutlinedButton.icon(
              onPressed: () => _open('tel:${x.phone.replaceAll(RegExp(r'[^0-9+]'), '')}'), icon: const Icon(Icons.call_outlined, size: 18), label: const Text('Call')),
          TextButton(onPressed: () => showDialog<void>(context: context, builder: (_) => _LeadDialog(x)), child: const Text('Note and state')),
          if (x.status != 'won')
            TextButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerForm(from: x))), child: const Text('Make customer')),
        ]),
      ]),
    );
  }
}

class _LeadDialog extends StatefulWidget {
  final Lead x;
  const _LeadDialog(this.x);
  @override
  State<_LeadDialog> createState() => _LeadDialogState();
}

class _LeadDialogState extends State<_LeadDialog> {
  late final note = TextEditingController(text: widget.x.note);
  late String status = widget.x.status;
  bool busy = false;
  String? err;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> _do(Future<String?> Function() f) async {
    setState(() => busy = true);
    final e = await f();
    if (!mounted) return;
    if (e == null) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      busy = false;
      err = e;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: C.card,
        title: Text(widget.x.name, style: tTitle),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in _states.entries) ChoiceChip(label: Text(e.value), selected: status == e.key, onSelected: busy ? null : (_) => setState(() => status = e.key)),
            ]),
            const SizedBox(height: 14),
            TextField(controller: note, minLines: 2, maxLines: 5, maxLength: 500, decoration: const InputDecoration(labelText: 'Your note (only you see it)')),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: C.danger),
              onPressed: busy
                  ? null
                  : () async {
                      if (await confirm(context, 'Delete this enquiry?', 'Name, phone number and message are removed from your sheet.', yes: 'Delete', danger: true)) {
                        await _do(() => Leads.I.delete(widget.x.id));
                      }
                    },
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Delete enquiry'),
            ),
            if (err != null) Hint(err!, color: C.danger, icon: Icons.error_outline),
          ]),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: busy ? null : () => _do(() => Leads.I.save(widget.x.id, status: status, note: note.text.trim())), child: Text(busy ? 'Saving…' : 'Save')),
        ],
      );
}
