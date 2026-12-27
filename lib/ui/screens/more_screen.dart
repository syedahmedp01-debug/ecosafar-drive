import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_state.dart';
import '../../bms/bms_service.dart';
import '../../bms/jk_protocol.dart';
import '../../cloud/uploader.dart';
import '../register_panel.dart';
import '../../core/errors.dart';
import '../../core/format.dart';
import '../drive/design.dart';
import '../pages/energy_page.dart';
import '../pages/impact_page.dart';
import '../pages/insights_page.dart';
import '../pages/reach_page.dart';
import '../pages/share_page.dart';
import '../pages/status_page.dart';
import '../../platform/native.dart';
import '../../platform/perms.dart';
import '../widgets/common.dart';
import '../widgets/inbox_card.dart';
import '../widgets/oem_guide.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: Listenable.merge([a.cfg, a.uploader, a.admin, a.bms, a.cloud, a.inbox]),
      builder: (context, _) {
        final cfg = a.cfg;
        Future<void> open(Widget page) async {
          if (await requireAdmin(context) && context.mounted) go(context, page);
        }

        final locked = !a.admin.unlocked;
        final phone = cfg.supportPhone.replaceAll(' ', '');
        return ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
          const TabHead('More'),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cfg.displayName, style: dNum(24)),
              const SizedBox(height: 7),
              Text('${cfg.vehicleModel}, ${cfg.cellsSeries} cells of ${f0(cfg.ratedAh)} Ah LiFePO4, ${f1(cfg.ratedKwh)} kWh', style: dSub),
              if (cfg.customerName.isNotEmpty) Text('Owner: ${cfg.customerName}', style: dSub),
            ]),
          ),
          Panel(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            child: Column(children: [
              _Item(Icons.auto_awesome_outlined, 'Insights', 'What the app found out about your car', () => go(context, const InsightsPage())),
              _Item(Icons.bolt_outlined, 'Energy', 'Where every unit goes', () => go(context, const EnergyPage())),
              _Item(Icons.map_outlined, 'How far can I get', 'Range on the map, and a trip check', () => go(context, const ReachPage())),
              _Item(Icons.share_location, 'Share', 'Live trip, battery passport, iPhone and computer', () => go(context, const SharePage())),
              _Item(Icons.eco_outlined, 'Money and air', 'Savings, CO₂ avoided, payback', () => go(context, const ImpactPage())),
              _Item(Icons.monitor_heart_outlined, 'Status', 'What is recorded and sent, and what stops it', () => go(context, const StatusPage())),
            ]),
          ),
          Panel(
            title: 'Appearance',
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, icon: Icon(Icons.brightness_auto_outlined, size: 18), label: Text('Auto')),
                  ButtonSegment(value: 1, icon: Icon(Icons.light_mode_outlined, size: 18), label: Text('Light')),
                  ButtonSegment(value: 2, icon: Icon(Icons.dark_mode_outlined, size: 18), label: Text('Dark')),
                ],
                selected: {cfg.themeMode},
                onSelectionChanged: (v) async {
                  // only the look: not locked by the admin password
                  cfg.themeMode = v.first;
                  await cfg.save();
                  ThemeCtl.set(v.first);
                },
              ),
            ),
          ),
          Panel(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            child: _Item(Icons.widgets_outlined, 'On the home screen', 'Battery, range and charging without opening the app', () async {
              final asked = await Native.addWidget();
              if (!asked && context.mounted) {
                toast(context, 'Hold a free place on the home screen, choose Widgets, then EcoSafar Drive');
              }
            }),
          ),
          if (a.inbox.items.isNotEmpty)
            Panel(
              title: 'Messages from EcoSafar',
              child: Column(children: [for (final m in a.inbox.items.reversed.take(10)) MessageCard(m)]),
            ),
          Panel(
            title: 'Data sharing with EcoSafar',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(cfg.cloudReady ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, color: cfg.cloudReady ? Hue.mGreen : C.muted),
                const SizedBox(width: 10),
                Expanded(child: Text(a.uploader.summary, style: dBody)),
              ]),
              const SizedBox(height: 8),
              Text(
                cfg.consent
                    ? 'Shared: battery readings, charging, trips with GPS route, and when the car is on. Used by EcoSafar '
                        'for warranty, service and safety only.'
                    : 'Nothing is shared. Data stays on this phone.',
                style: dSub,
              ),
              if (cfg.consent && cfg.serverSet && !cfg.registered) ...[
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () => go(context, const RegisterPage()),
                  icon: const Icon(Icons.key_outlined, size: 18),
                  label: const Text('Register this phone'),
                ),
              ],
              if (cfg.cloudReady) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: a.uploader.busy
                      ? null
                      : () async {
                          final r = await a.uploader.run(force: true);
                          if (context.mounted) toast(context, r ?? 'All data sent');
                        },
                  icon: const Icon(Icons.sync, size: 18),
                  label: const Text('Send now'),
                ),
              ],
            ]),
          ),
          if (a.cloud.phones.length > 1)
            Panel(
              title: 'Phones on this car',
              child: Column(children: [
                for (final p in a.cloud.phones)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Icon(p['me'] == true ? Icons.smartphone : Icons.phone_android_outlined,
                          color: (p['st'] is Map && (p['st'] as Map)['car'] == 1) ? Hue.mGreen : C.muted, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('${'${p['model'] ?? ''}'.isEmpty ? 'Phone' : p['model']}${p['me'] == true ? ' (this phone)' : ''}', style: dBody),
                      ),
                      Text(
                          (p['st'] is Map && (p['st'] as Map)['car'] == 1)
                              ? 'with the car'
                              : ((p['seen'] is num && (p['seen'] as num) > 0)
                                  ? ago(DateTime.fromMillisecondsSinceEpoch((p['seen'] as num).toInt()))
                                  : ''),
                          style: dSub),
                    ]),
                  ),
                const Note('Everyone logged in to this car sees its trips, charging and location.'),
              ]),
            ),
          if (phone.isNotEmpty)
            Panel(
              title: 'EcoSafar support',
              child: Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: const Text('Call'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse('https://wa.me/${phone.replaceAll('+', '')}'), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.chat_outlined, size: 18),
                    label: const Text('WhatsApp'),
                  ),
                ),
              ]),
            ),
          Panel(
            title: 'EcoSafar admin',
            trailing: locked ? Icon(Icons.lock_outline, size: 17, color: C.faint) : TextButton(onPressed: a.admin.lock, child: const Text('Lock')),
            child: Column(children: [
              _Item(Icons.bluetooth, 'BMS connection', a.bms.status, () => open(const AdminBmsPage()), locked: locked),
              _Item(Icons.directions_car_outlined, 'Vehicle & customer', cfg.customerName.isEmpty ? 'Not set' : cfg.customerName,
                  () => open(const AdminVehiclePage()), locked: locked),
              _Item(
                  Icons.cloud_upload_outlined,
                  'Cloud upload',
                  !cfg.serverSet ? 'Not set up' : (cfg.registered ? 'Google Drive, ${cfg.vehicleId}' : 'Not registered'),
                  () => open(const AdminCloudPage()),
                  locked: locked),
              _Item(Icons.tune, 'Alerts, prices & tuning', 'Thresholds, electricity and petrol prices', () => open(const AdminTuningPage()), locked: locked),
              _Item(Icons.battery_saver_outlined, 'Background running', 'Permissions and battery settings', () => open(const BackgroundPage()), locked: locked),
              _Item(Icons.bug_report_outlined, 'Diagnostics', 'Connection log and raw BMS data', () => open(const DiagnosticsPage()), locked: locked),
            ]),
          ),
          const SizedBox(height: 8),
          const Center(child: BrandWordmark(size: 20)),
          const SizedBox(height: 4),
          Center(child: Text('Drive Electric. Drive Clean. v$kAppVersion', style: dSub)),
        ]);
      },
    );
  }
}

class _Item extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  final bool locked;
  const _Item(this.icon, this.title, this.sub, this.onTap, {this.locked = false});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(children: [
            Icon(icon, size: 23, color: C.text),
            const SizedBox(width: 15),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: dBody.copyWith(fontWeight: FontWeight.w600)),
                Text(sub, style: dSub, maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
            Icon(locked ? Icons.lock_outline : Icons.chevron_right, color: C.faint, size: 20),
          ]),
        ),
      );
}

// ------------------------------------------------------------------ BMS

class AdminBmsPage extends StatelessWidget {
  const AdminBmsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return Scaffold(
      appBar: AppBar(title: const Text('BMS connection')),
      body: ListenableBuilder(
        listenable: a.bms,
        builder: (context, _) {
          final b = a.bms;
          final scanning = b.scanning;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
            Box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(b.status, style: tTitle),
                const SizedBox(height: 6),
                KV('Paired BMS', a.cfg.bmsId.isEmpty ? 'none' : '${a.cfg.bmsName} (${a.cfg.bmsId})'),
                if (b.info != null) KV('Model', '${b.info!.model} · sw ${b.info!.software}'),
                if (b.state == LinkState.connected) ...[
                  KV('Bluetooth module', b.dualChannel ? 'new type (two FFE1 channels)' : 'classic (one FFE1 channel)'),
                  KV('Frames received', '${b.framesOk}'),
                ],
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (b.state != LinkState.demo)
                    FilledButton.icon(
                      onPressed: scanning
                          ? null
                          : () async {
                              if (!await Perms.requestCore()) {
                                if (context.mounted) toast(context, 'Bluetooth and location permission are needed');
                                return;
                              }
                              final e = await b.scan();
                              if (e != null && context.mounted) toast(context, e);
                            },
                      icon: const Icon(Icons.bluetooth_searching, size: 18),
                      label: Text(scanning ? 'Searching…' : 'Search'),
                    ),
                  if (a.cfg.bmsId.isNotEmpty && b.state != LinkState.demo)
                    OutlinedButton(onPressed: b.reconnect, child: const Text('Reconnect')),
                  if (a.cfg.bmsId.isNotEmpty && b.state != LinkState.demo)
                    OutlinedButton(
                      onPressed: () async {
                        if (await confirm(context, 'Forget this BMS?', 'The app stops connecting to it.', yes: 'Forget')) {
                          await b.forget();
                        }
                      },
                      child: const Text('Forget'),
                    ),
                ]),
              ]),
            ),
            if (scanning && b.found.isEmpty)
              const Box(child: Hint('Searching… the BMS shows up within a few seconds when it is awake.')),
            for (final r in b.found.where((x) => x.name.isNotEmpty || x.jk))
              MergeSemantics(child: Box(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                onTap: () => b.pick(r),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.battery_charging_full, color: r.jk ? C.green : C.muted),
                  title: Text(r.name.isEmpty ? 'JK module (no name)' : r.name, style: tBody),
                  subtitle: Text('${r.mac} · ${r.signal}', style: tSmall),
                  trailing: const Text('Connect', style: TextStyle(fontFamily: kFont, color: C.green)),
                ),
              )),
            Box(
              title: 'Data layout',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                DropdownButton<JkLayout>(
                  value: a.cfg.layout,
                  isExpanded: true,
                  dropdownColor: C.card2,
                  items: const [
                    DropdownMenuItem(value: JkLayout.auto, child: Text('Automatic (recommended)')),
                    DropdownMenuItem(value: JkLayout.s32, child: Text('JK02 32-cell (firmware 11+)')),
                    DropdownMenuItem(value: JkLayout.s24, child: Text('JK02 24-cell (older firmware)')),
                  ],
                  onChanged: (v) async {
                    if (v == null) return;
                    a.cfg.layout = v;
                    await a.cfg.save();
                  },
                ),
                Hint('Detected: ${b.layout.name}. Only change this if the numbers look wrong.'),
              ]),
            ),
            Box(
              title: 'Demo mode',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Shows a simulated car at 20× speed, for showing customers. Nothing is saved or uploaded.', style: tSmall),
                const SizedBox(height: 10),
                b.state == LinkState.demo
                    ? OutlinedButton(onPressed: a.stopDemo, child: const Text('Stop demo'))
                    : OutlinedButton(onPressed: a.startDemo, child: const Text('Start demo')),
              ]),
            ),
            const Box(
              child: Hint('If it won\'t connect: close the JK app on every phone (the BMS allows one connection), '
                  'do not pair the BMS in Android Bluetooth settings, and keep the phone within a few metres.'),
            ),
          ]);
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ vehicle

class AdminVehiclePage extends StatefulWidget {
  const AdminVehiclePage({super.key});
  @override
  State<AdminVehiclePage> createState() => _AdminVehiclePageState();
}

class _AdminVehiclePageState extends State<AdminVehiclePage> {
  final cfg = AppState.I.cfg;
  late final vid = TextEditingController(text: cfg.vehicleId);
  late final model = TextEditingController(text: cfg.vehicleModel);
  late final cust = TextEditingController(text: cfg.customerName);
  late final phone = TextEditingController(text: cfg.customerPhone);
  late final date = TextEditingController(text: cfg.conversionDate);
  late final cost = TextEditingController(text: cfg.conversionCost > 0 ? f0(cfg.conversionCost) : '');
  late final cells = TextEditingController(text: '${cfg.cellsSeries}');
  late final ah = TextEditingController(text: f0(cfg.ratedAh));
  late final support = TextEditingController(text: cfg.supportPhone);

  Future<void> _save() async {
    final c = int.tryParse(cells.text.trim()), r = parseNum(ah.text);
    if (vid.text.trim().isEmpty || c == null || c < 4 || c > 32 || r == null || r < 10) {
      toast(context, 'Check vehicle number, cell count and capacity');
      return;
    }
    cfg
      ..vehicleId = vid.text.trim()
      ..vehicleModel = model.text.trim()
      ..customerName = cust.text.trim()
      ..customerPhone = phone.text.trim()
      ..conversionDate = date.text.trim()
      ..conversionCost = parseNum(cost.text) ?? 0
      ..cellsSeries = c
      ..ratedAh = r
      ..supportPhone = support.text.trim();
    await cfg.save();
    await AppState.I.engine.event('profile_changed', cfg.vehicleId);
    if (mounted) {
      toast(context, 'Saved');
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Vehicle & customer')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
          TextIn(vid, 'Vehicle number'),
          TextIn(model, 'Vehicle model'),
          TextIn(cust, 'Customer name'),
          TextIn(phone, 'Customer phone', type: TextInputType.phone),
          Row(children: [
            Expanded(child: NumField(cells, 'Cells in series', decimal: false)),
            const SizedBox(width: 12),
            Expanded(child: NumField(ah, 'Cell capacity (Ah)')),
          ]),
          TextIn(date, 'Conversion date'),
          NumField(cost, 'Conversion price (Rs)'),
          TextIn(support, 'EcoSafar support number', type: TextInputType.phone),
          FilledButton(onPressed: _save, child: const Text('Save')),
          const SizedBox(height: 16),
          Text('Device ID: ${cfg.deviceId}', style: tSmall),
        ]),
      );
}

// ------------------------------------------------------------------ cloud

class AdminCloudPage extends StatefulWidget {
  const AdminCloudPage({super.key});
  @override
  State<AdminCloudPage> createState() => _AdminCloudPageState();
}

class _AdminCloudPageState extends State<AdminCloudPage> {
  final a = AppState.I;
  late final url = TextEditingController(text: a.cfg.cloudUrl);
  late final key = TextEditingController(text: a.cfg.cloudKey);
  String? msg;
  bool busy = false;

  Future<void> _apply() async {
    a.cfg
      ..cloudUrl = url.text.trim()
      ..cloudKey = key.text.trim();
    await a.cfg.save();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Cloud upload')),
        body: ListenableBuilder(
          listenable: Listenable.merge([a.cfg, a.uploader]),
          builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
            Box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Upload to EcoSafar Google Drive', style: tBody),
                  value: a.cfg.cloudEnabled,
                  onChanged: (v) async {
                    a.cfg.cloudEnabled = v;
                    await a.cfg.save();
                  },
                ),
                KV('Customer consent', a.cfg.consent ? 'Agreed ${dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(a.cfg.consentAt))}' : 'Not given',
                    color: a.cfg.consent ? C.green : C.warn),
                KV('Status', a.uploader.summary),
                KV('Waiting to send', '${a.uploader.pending} rows'),
                KV('Registered', a.cfg.registered
                    ? 'yes · ${a.cfg.vehicleId}'
                    : (a.cfg.regState == 'pending' ? 'waiting for EcoSafar (code ${a.cfg.regCode})' : 'no'),
                    color: a.cfg.registered ? C.green : C.warn),
                KV('EcoSafar box', espLabel(a.cfg.espMode)),
                if (!a.cfg.consent)
                  TextButton(
                    onPressed: () async {
                      final ok = await confirm(
                          context,
                          'Customer consent',
                          'Hand the phone to the customer.\n\nThis app sends the car\'s battery readings, charging, trips with '
                              'GPS location and on/off times to EcoSafar for warranty, service and safety. It is not shared with '
                              'anyone else. Do you agree?',
                          yes: 'I agree');
                      if (ok) {
                        a.cfg
                          ..consent = true
                          ..consentAt = DateTime.now().millisecondsSinceEpoch;
                        await a.cfg.save();
                      }
                    },
                    child: const Text('Ask the customer again'),
                  ),
              ]),
            ),
            if (!a.cfg.registered) Box(title: 'Register this phone', child: const RegisterPanel()),
            TextIn(url, 'Web app link', hint: 'https://script.google.com/macros/s/…/exec'),
            TextIn(key, 'Secret key', obscure: true),
            Row(children: [
              Expanded(
                child: FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() => busy = true);
                          await _apply();
                          final m = await a.uploader.test();
                          setState(() {
                            busy = false;
                            msg = m;
                          });
                        },
                  child: const Text('Save & test'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          await _apply();
                          final r = await a.uploader.run(force: true);
                          setState(() => msg = r ?? 'All data sent');
                        },
                  child: const Text('Send now'),
                ),
              ),
            ]),
            if (msg != null) Hint(msg!, color: msg!.startsWith('Connected') || msg == 'All data sent' ? C.green : C.warn),
            const Hint('Set up the Google Apps Script once (see cloud/SETUP.md). Every phone uses the same link and key.'),
          ]),
        ),
      );
}

// ------------------------------------------------------------------ tuning

class AdminTuningPage extends StatefulWidget {
  const AdminTuningPage({super.key});
  @override
  State<AdminTuningPage> createState() => _AdminTuningPageState();
}

class _AdminTuningPageState extends State<AdminTuningPage> {
  final cfg = AppState.I.cfg;
  late final kwh = TextEditingController(text: f0(cfg.kwhPrice));
  late final petrol = TextEditingController(text: f0(cfg.petrolPrice));
  late final kml = TextEditingController(text: f1(cfg.petrolKmL));
  late final eff = TextEditingController(text: f0(cfg.chargerEff * 100));
  late final ign = TextEditingController(text: f1(cfg.ignitionAmps));
  late final low = TextEditingController(text: '${cfg.lowSocAlert}');
  late final hot = TextEditingController(text: f0(cfg.highTempAlert));
  late final delta = TextEditingController(text: f0(cfg.deltaAlertMv));
  late final reserve = TextEditingController(text: f0(cfg.reservePct));
  late final whkm = TextEditingController(text: f0(cfg.defaultWhKm));
  late final cycles = TextEditingController(text: f0(cfg.ratedCycles));

  Future<void> _save() async {
    double g(TextEditingController c, double old, double lo, double hi) {
      final v = parseNum(c.text);
      return v == null ? old : v.clamp(lo, hi).toDouble();
    }

    cfg
      ..kwhPrice = g(kwh, cfg.kwhPrice, 1, 500)
      ..petrolPrice = g(petrol, cfg.petrolPrice, 1, 2000)
      ..petrolKmL = g(kml, cfg.petrolKmL, 1, 50)
      ..chargerEff = g(eff, cfg.chargerEff * 100, 50, 100) / 100
      ..ignitionAmps = g(ign, cfg.ignitionAmps, 0.5, 30)
      ..lowSocAlert = g(low, cfg.lowSocAlert.toDouble(), 5, 50).round()
      ..highTempAlert = g(hot, cfg.highTempAlert, 35, 70)
      ..deltaAlertMv = g(delta, cfg.deltaAlertMv, 15, 300)
      ..reservePct = g(reserve, cfg.reservePct, 0, 30)
      ..defaultWhKm = g(whkm, cfg.defaultWhKm, 40, 400)
      ..ratedCycles = g(cycles, cfg.ratedCycles, 500, 15000);
    await cfg.save();
    await AppState.I.engine.refresh();
    if (mounted) {
      toast(context, 'Saved');
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Alerts, prices & tuning')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
          Padding(padding: EdgeInsets.only(bottom: 10), child: Text('PRICES', style: tLabel)),
          NumField(kwh, 'Electricity (Rs per kWh)'),
          NumField(petrol, 'Petrol (Rs per litre)'),
          NumField(kml, 'Petrol car mileage (km per litre)', hint: 'For the savings comparison'),
          NumField(eff, 'Charger efficiency (%)', hint: 'Grid energy = battery energy ÷ efficiency'),
          Padding(padding: EdgeInsets.only(bottom: 10, top: 6), child: Text('ALERTS', style: tLabel)),
          NumField(low, 'Low battery alert (%)', decimal: false),
          NumField(hot, 'Battery temperature alert (°C)'),
          NumField(delta, 'Cell imbalance alert (mV)'),
          Padding(padding: EdgeInsets.only(bottom: 10, top: 6), child: Text('LOGIC', style: tLabel)),
          NumField(ign, 'Car-on current (A)', hint: 'Discharge above this = car switched on'),
          NumField(reserve, 'Range reserve (%)', hint: 'Range shows 0 km with this much left'),
          NumField(whkm, 'Starting consumption (Wh/km)', hint: 'Used until 10 km of trips are logged'),
          NumField(cycles, 'Rated cycles to 80%', hint: 'From the cell datasheet at your depth of discharge'),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ]),
      );
}

// ------------------------------------------------------------------ background

class BackgroundPage extends StatefulWidget {
  const BackgroundPage({super.key});
  @override
  State<BackgroundPage> createState() => _BackgroundPageState();
}

class _BackgroundPageState extends State<BackgroundPage> {
  PermState? p;
  bool svc = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final s = await Perms.status();
    final r = await Native.serviceRunning();
    if (mounted) {
      setState(() {
        p = s;
        svc = r;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget row(String t, String sub, bool ok, Future<void> Function() act) => Box(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(ok ? Icons.check_circle : Icons.error_outline, color: ok ? C.green : C.warn),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: tBody.copyWith(fontWeight: FontWeight.w600)),
                Text(sub, style: tSmall),
              ]),
            ),
            if (!ok)
              TextButton(
                onPressed: () async {
                  await act();
                  await Future.delayed(const Duration(milliseconds: 800));
                  await _refresh();
                },
                child: const Text('Fix'),
              ),
          ]),
        );
    final s = p;
    return Scaffold(
      appBar: AppBar(title: const Text('Background running')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        row('Logging service', 'Keeps recording with the app closed', svc, () async {
          await AppState.I.startRuntime();
          await Native.startService('EcoSafar · ${AppState.I.cfg.displayName}', 'Logging');
        }),
        row('Bluetooth, location, notifications', 'Talk to the BMS and record trips', s?.core ?? false, () => Perms.requestCore()),
        row('Location: all the time', 'Keeps logging after a phone restart', s?.locationAlways ?? false, () => Perms.requestAlways()),
        row('Battery unrestricted', 'Android won\'t close the app', s?.battery ?? false, () => Perms.requestBattery()),
        const OemGuide(),
        TextButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh), label: const Text('Check again')),
      ]),
    );
  }
}

// ------------------------------------------------------------------ diagnostics

class DiagnosticsPage extends StatelessWidget {
  const DiagnosticsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return Scaffold(
      appBar: AppBar(title: const Text('Diagnostics')),
      body: ListenableBuilder(
        listenable: Listenable.merge([a.bms, a.uploader, a.gps]),
        builder: (context, _) {
          final b = a.bms;
          final f = b.lastFrame;
          final hex = StringBuffer();
          if (f != null) {
            for (var i = 0; i < f.length; i += 16) {
              hex.write('${i.toString().padLeft(3)}: ');
              for (var j = i; j < i + 16 && j < f.length; j++) {
                hex.write('${f[j].toRadixString(16).padLeft(2, '0')} ');
              }
              hex.write('\n');
            }
          }
          final log = b.log.reversed.join('\n');
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
            Box(
              title: 'Status',
              child: Column(children: [
                KV('BMS', b.status),
                KV('Last data', b.lastFrameAt == null ? 'never' : ago(b.lastFrameAt)),
                KV('Layout', b.layout.name),
                KV('GPS', a.gps.status),
                KV('Cloud', a.uploader.summary),
                KV('Device ID', a.cfg.deviceId.substring(0, 8)),
              ]),
            ),
            Box(
              title: 'Connection log',
              trailing: IconButton(
                icon: Icon(Icons.copy, size: 18, color: C.muted),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: log));
                  toast(context, 'Log copied');
                },
              ),
              child: SelectableText(log.isEmpty ? 'Empty' : log,
                  style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: C.muted, height: 1.35)),
            ),
            Box(
              title: 'Errors',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                KV('Phone', a.phoneModel),
                if (AppErrors.lastNativeCrash != null)
                  SelectableText('Last crash:\n${AppErrors.lastNativeCrash}',
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: C.warn)),
                if (AppErrors.recent.isEmpty && AppErrors.lastNativeCrash == null)
                  Text('No errors recorded.', style: tSmall)
                else
                  for (final e in AppErrors.recent)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: SelectableText(e, style: TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: C.muted)),
                    ),
              ]),
            ),
            if (f != null)
              Box(
                title: 'Last frame (type 0x${f[4].toRadixString(16)})',
                trailing: IconButton(
                  icon: Icon(Icons.copy, size: 18, color: C.muted),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: hex.toString()));
                    toast(context, 'Frame copied');
                  },
                ),
                child: SelectableText(hex.toString(), style: TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: C.muted)),
              ),
            OutlinedButton(
              onPressed: () async {
                if (await confirm(context, 'Delete all data?', 'Trips, charging, health history and usage on this phone are erased. '
                    'Data already uploaded stays in Google Drive.', yes: 'Delete', danger: true)) {
                  await a.engine.wipe();
                  if (context.mounted) toast(context, 'Deleted');
                }
              },
              child: const Text('Delete all data on this phone', style: TextStyle(color: C.danger)),
            ),
          ]);
        },
      ),
    );
  }
}
