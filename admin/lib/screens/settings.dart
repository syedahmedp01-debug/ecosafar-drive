import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../book.dart';
import '../core/theme.dart';
import '../fleet.dart';
import '../notify.dart';
import '../stats.dart';
import '../ui/widgets/kit.dart';
import '../widgets/allow_card.dart';
import '../widgets/sections.dart';

class SettingsScreen extends StatelessWidget {
  final VoidCallback onSignOut;
  const SettingsScreen({super.key, required this.onSignOut});

  @override
  Widget build(BuildContext context) {
    final a = Api.I;
    Widget link(IconData i, String title, String sub, String url) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(i, color: C.green),
          title: Text(title, style: tBody),
          subtitle: Text(sub, style: tSmall),
          trailing: Icon(Icons.open_in_new, color: C.faint, size: 18),
          onTap: url.isEmpty ? null : () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
      Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text('Settings', style: tHeader.copyWith(fontSize: 30))),
      const SizedBox(height: 12),
      const AiBox(),
      const NotifyBox(),
      const FleetSettingsBox(),
      const WebsiteBox(),
      Box(
        title: 'Your data in Google Drive',
        child: Column(children: [
          link(Icons.table_chart_outlined, 'EcoSafar Fleet Data (Google Sheet)', 'Every car, trip, charge, day and event',
              a.sheetUrl),
          link(Icons.folder_outlined, 'EcoSafar Fleet folder', 'Daily GPS and battery files per car', a.folderUrl),
        ]),
      ),
      Box(
        title: 'How the data arrives',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              'Each customer\'s EcoSafar Drive app records the battery (from the BMS) and the phone\'s GPS all the time, '
              'even without internet. When the phone has mobile data or Wi-Fi it sends everything here: every 3 minutes '
              'while the car is used, every 15 minutes when it is parked. Nothing is lost while offline: it is sent later.',
              style: tSmall),
          SizedBox(height: 8),
          Text('A car shows "Offline" when its phone has sent nothing for 20 minutes: no internet, phone off, '
              'or the phone is not in the car.', style: tSmall),
        ]),
      ),
      Box(
        title: 'Server',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          KV('Link', a.server.length > 46 ? '${a.server.substring(0, 46)}…' : a.server),
          KV('Built into the app', kBuiltInServer.isNotEmpty ? 'yes' : 'no'),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout, size: 18),
            label: const Text('Sign out of this phone'),
          ),
        ]),
      ),
      const Hint('EcoSafar Admin 3.1 · only for the company owner. Keep this phone locked.'),
    ]);
  }
}

/// The Google AI Studio (Gemini) key for AI insights. It goes straight to the owner's server and is not kept here.
class AiBox extends StatefulWidget {
  const AiBox({super.key});
  @override
  State<AiBox> createState() => _AiBoxState();
}

class _AiBoxState extends State<AiBox> {
  final key_ = TextEditingController();
  bool busy = false, old = false;
  bool? get ready => Api.I.ai.value?.ready;

  /// A key is saved, but Google does not let the server use the internet.
  NetBlock? get block => ready == true ? Api.I.ai.value!.block : null;

  @override
  void initState() {
    super.initState();
    Api.I.ai.addListener(_changed);
    _load();
  }

  Future<void> _load() async {
    try {
      await Api.I.aiStatus();
    } catch (e) {
      if (mounted) setState(() => old = e is ApiError && e.oldServer);
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    Api.I.ai.removeListener(_changed);
    key_.dispose();
    super.dispose();
  }

  Future<void> _save(String k) async {
    setState(() => busy = true);
    String? e;
    try {
      await Api.I.saveAiKey(k);
      key_.clear();
    } catch (x) {
      e = '$x';
    }
    if (!mounted) return;
    setState(() => busy = false);
    toast(context,
        e ?? (block != null ? 'Key saved. Google must still allow the internet.' : (ready == true ? 'Key saved on your server. AI insights are on.' : 'Key removed. AI insights are off.')));
  }

  @override
  Widget build(BuildContext context) => Box(
        title: 'AI insights',
        trailing: ready == null
            ? null
            : (block != null ? const Pill('Not allowed yet', color: C.warn) : Pill(ready! ? 'On' : 'Off', color: ready! ? C.green : C.muted)),
        child: old
            ? const NeedServer('AI insights')
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (block != null) AllowCard(block!, onAllowed: () => toast(context, 'Google allows it now. AI insights are on.')),
                Text('Google\'s Gemini reads a car\'s battery, trip and charging figures and tells you what matters. The free tier of Google AI Studio is enough.',
                    style: tSmall),
                const SizedBox(height: 10),
                TextField(
                  controller: key_,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: ready == true ? 'Replace the Google AI Studio key' : 'Google AI Studio key'),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  FilledButton(
                      onPressed: busy || key_.text.trim().isEmpty ? null : () => _save(key_.text.trim()),
                      child: Text(busy ? 'Saving…' : 'Save key')),
                  if (ready == true) TextButton(onPressed: busy ? null : () => _save(''), child: const Text('Remove key')),
                ]),
                TextButton.icon(
                  onPressed: () => launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Get a key from Google AI Studio'),
                ),
                const Hint('The key is kept on your server, not on this phone. On the free tier Google may use what is sent to improve its '
                    'products, and people may read it. So names, phone numbers, car numbers, places and trip times are never sent.'),
              ]),
      );
}

/// What this phone tells the owner while the app is closed.
class NotifyBox extends StatefulWidget {
  const NotifyBox({super.key});
  @override
  State<NotifyBox> createState() => _NotifyBoxState();
}

class _NotifyBoxState extends State<NotifyBox> {
  bool busy = false;

  Future<void> _set(bool v) async {
    setState(() => busy = true);
    var msg = '';
    try {
      if (!await Notifier.I.setOn(v)) msg = 'Android does not allow notifications for this app. Allow them in the phone\'s settings first.';
    } catch (e) {
      msg = 'Notifications could not be switched on: $e';
    }
    if (!mounted) return;
    setState(() => busy = false);
    if (msg.isNotEmpty) toast(context, msg);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Notifier.I.on, Notifier.I.kinds]),
        builder: (context, _) {
          final on = Notifier.I.on.value;
          return Box(
            title: 'Notifications',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: on,
                onChanged: busy ? null : _set,
                title: Text('Watch the cars while the app is closed', style: tBody),
                subtitle: Text('This phone looks about every 15 minutes', style: tSmall),
              ),
              if (on)
                for (final (k, title, sub) in kNoticeKinds)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: Notifier.I.kinds.value.contains(k),
                    onChanged: (v) => Notifier.I.setKind(k, v == true),
                    title: Text(title, style: tBody),
                    subtitle: Text(sub, style: tSmall),
                  ),
              if (on) const Hint('Android can look less often to save battery. If nothing arrives, set the battery use of EcoSafar Admin to "Unrestricted".'),
            ]),
          );
        },
      );
}

/// The address of the free website. The apps need it for their links, and customers without an Android
/// phone open their car there.
class WebsiteBox extends StatefulWidget {
  const WebsiteBox({super.key});
  @override
  State<WebsiteBox> createState() => _WebsiteBoxState();
}

class _WebsiteBoxState extends State<WebsiteBox> {
  final site = TextEditingController();
  bool filled = false, busy = false;

  @override
  void dispose() {
    site.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    var v = site.text.trim();
    if (v.isNotEmpty && !v.contains('://')) v = 'https://$v';
    setState(() => busy = true);
    final e = await Customers.I.change(() => Api.I.saveSettings({'site': v.replaceFirst(RegExp('^http:'), 'https:')}));
    if (!mounted) return;
    setState(() {
      busy = false;
      if (e == null) site.text = Customers.I.settings.site;
    });
    toast(context, e ?? 'Saved. The apps get it at their next upload.');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Customers.I, Fleet.I]),
        builder: (context, _) {
          final now = Customers.I.settings.site;
          if (!filled && Customers.I.loaded) {
            site.text = now;
            filled = true;
          }
          Future<void> open(String path) => launchUrl(Uri.parse('$now$path'), mode: LaunchMode.externalApplication);
          return Box(
            title: 'Website',
            trailing: now.isEmpty ? null : const Pill('Connected', color: C.green),
            child: Fleet.I.version > 0 && Fleet.I.version < 11
                ? const NeedServer('The website', version: 11)
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('With the address of your website the apps can share live trips and battery passports, and customers can '
                        'open their car on an iPhone or a computer.', style: tSmall),
                    const SizedBox(height: 18),
                    TextField(
                      controller: site,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: const InputDecoration(labelText: 'Address of your website', hintText: 'https://ecosafar.pages.dev'),
                    ),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      FilledButton(onPressed: !Customers.I.loaded || busy ? null : _save, child: Text(busy ? 'Saving…' : 'Save')),
                      if (now.isNotEmpty) TextButton(onPressed: () => open('/'), child: const Text('Open website')),
                      if (now.isNotEmpty) TextButton(onPressed: () => open('/fleet/'), child: const Text('Fleet Control')),
                    ]),
                  ]),
          );
        },
      );
}

/// Settings every customer app follows: the EcoSafar box (later) and prices.
class FleetSettingsBox extends StatefulWidget {
  const FleetSettingsBox({super.key});
  @override
  State<FleetSettingsBox> createState() => _FleetSettingsBoxState();
}

class _FleetSettingsBoxState extends State<FleetSettingsBox> {
  final petrol = TextEditingController();
  final kwh = TextEditingController();
  String esp = 'off';
  bool filled = false, busy = false;

  void _fill() {
    final s = Customers.I.settings;
    esp = s.esp;
    petrol.text = s.petrol == null ? '' : s.petrol!.toStringAsFixed(0);
    kwh.text = s.kwh == null ? '' : s.kwh!.toStringAsFixed(0);
    filled = true;
  }

  Future<void> _save(Map<String, Object?> s, String done) async {
    setState(() => busy = true);
    final e = await Customers.I.change(() => Api.I.saveSettings(s));
    debugPrint('ADMIN: settings $s: ${e ?? 'ok'}');
    if (!mounted) return;
    setState(() => busy = false);
    toast(context, e ?? done);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Customers.I,
        builder: (context, _) {
          if (!filled && Customers.I.loaded) _fill();
          return Box(
            title: 'For all cars',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('EcoSafar box in the car', style: tTitle),
              const SizedBox(height: 4),
              Text('For later, when the EcoSafar box (ESP32) is fitted. Off: the app sends data straight to '
                  'your server, as now. Optional: the app uses the box when the car has one. Required: every car '
                  'must have the box.', style: tSmall),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'off', label: Text('Off')),
                  ButtonSegment(value: 'optional', label: Text('Optional')),
                  ButtonSegment(value: 'required', label: Text('Required')),
                ],
                selected: {esp},
                onSelectionChanged: !Customers.I.loaded || busy
                    ? null
                    : (v) async {
                        final next = v.first;
                        debugPrint('ADMIN: box setting tapped $next');
                        if (next != 'off' &&
                            !await confirm(context, 'EcoSafar box: ${next == 'required' ? 'Required' : 'Optional'}?',
                                'The box is not built yet, so this changes nothing in the apps today. '
                                'Every car will follow this setting once the box arrives.',
                                yes: 'Save')) {
                          return;
                        }
                        setState(() => esp = next);
                        await _save({'esp': next}, 'Saved. All cars follow it at their next upload.');
                      },
              ),
              const SizedBox(height: 18),
              Text('Prices (for the customers\' savings)', style: tTitle),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: NumField(petrol, 'Petrol Rs/litre')),
                const SizedBox(width: 12),
                Expanded(child: NumField(kwh, 'Electricity Rs/kWh')),
              ]),
              FilledButton(
                onPressed: !Customers.I.loaded || busy
                    ? null
                    : () => _save({'petrol': petrol.text.trim(), 'kwh': kwh.text.trim()},
                        'Prices saved. All cars update at their next upload.'),
                child: const Text('Save prices'),
              ),
              const Hint('Leave a price empty to let each car keep its own.'),
            ]),
          );
        },
      );
}
