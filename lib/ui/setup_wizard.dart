import 'package:flutter/material.dart';

import '../app_state.dart';
import '../bms/bms_service.dart';
import '../core/theme.dart';
import '../data/config.dart';
import '../platform/native.dart';
import '../platform/perms.dart';
import 'widgets/common.dart';

/// First run on a customer's phone, done by EcoSafar staff.
class SetupWizard extends StatefulWidget {
  final VoidCallback onDone;
  const SetupWizard({super.key, required this.onDone});

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  final a = AppState.I;
  int step = 0;
  String? err;
  bool busy = false;
  String? cloudMsg;
  bool customServer = !kHasBuiltInCloud;
  PermState? perms;

  final pwd1 = TextEditingController(), pwd2 = TextEditingController();
  late final vid = TextEditingController(text: a.cfg.vehicleId);
  late final model = TextEditingController(text: a.cfg.vehicleModel);
  late final cust = TextEditingController(text: a.cfg.customerName);
  late final phone = TextEditingController(text: a.cfg.customerPhone);
  late final date = TextEditingController(text: a.cfg.conversionDate);
  late final cost = TextEditingController(text: a.cfg.conversionCost > 0 ? a.cfg.conversionCost.toStringAsFixed(0) : '');
  late final cells = TextEditingController(text: '${a.cfg.cellsSeries}');
  late final ah = TextEditingController(text: a.cfg.ratedAh.toStringAsFixed(0));
  late final support = TextEditingController(text: a.cfg.supportPhone);
  late final url = TextEditingController(text: a.cfg.cloudUrl);
  late final key = TextEditingController(text: a.cfg.cloudKey);

  static const titles = [
    'Welcome',
    'Admin password',
    'Vehicle & customer',
    'Cloud upload',
    'Customer consent',
    'Permissions',
    'Connect the BMS',
  ];

  @override
  void initState() {
    super.initState();
    _refreshPerms();
  }

  Future<void> _refreshPerms() async {
    final p = await Perms.status();
    if (mounted) setState(() => perms = p);
  }

  Future<void> _next() async {
    setState(() => err = null);
    final cfg = a.cfg;
    switch (step) {
      case 1:
        if (!cfg.hasPassword) {
          if (pwd1.text.length < 6) {
            setState(() => err = 'Use at least 6 characters.');
            return;
          }
          if (pwd1.text != pwd2.text) {
            setState(() => err = 'The two passwords do not match.');
            return;
          }
          await a.admin.setPassword(pwd1.text);
        }
        break;
      case 2:
        final c = int.tryParse(cells.text.trim()), r = parseNum(ah.text);
        if (vid.text.trim().isEmpty || cust.text.trim().isEmpty || phone.text.trim().isEmpty) {
          setState(() => err = 'Vehicle number, customer name and phone are required.');
          return;
        }
        if (c == null || c < 4 || c > 32 || r == null || r < 10) {
          setState(() => err = 'Check the cell count and capacity.');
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
        break;
      case 3:
        cfg
          ..cloudUrl = url.text.trim()
          ..cloudKey = key.text.trim();
        await cfg.save();
        break;
      case 6:
        await _finish();
        return;
    }
    setState(() => step++);
  }

  Future<void> _finish() async {
    setState(() => busy = true);
    a.cfg.setupDone = true;
    await a.cfg.save();
    await a.startRuntime();
    widget.onDone();
  }

  Future<void> _consent(bool yes) async {
    a.cfg
      ..consent = yes
      ..consentAt = DateTime.now().millisecondsSinceEpoch;
    await a.cfg.save();
    setState(() => step++);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Row(children: [
              const BrandMark(size: 34),
              const SizedBox(width: 10),
              const BrandWordmark(size: 24),
              const Spacer(),
              Text('${step + 1} / ${titles.length}', style: tSmall),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Meter((step + 1) / titles.length, height: 4),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 20), children: [
              Text(titles[step], style: tHeader),
              const SizedBox(height: 14),
              _body(),
              if (err != null) Hint(err!, color: C.danger, icon: Icons.error_outline),
            ]),
          ),
          if (step != 4)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Row(children: [
                if (step > 0)
                  Expanded(
                    child: OutlinedButton(onPressed: busy ? null : () => setState(() => step--), child: const Text('Back')),
                  ),
                if (step > 0) const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: busy ? null : _next,
                    child: Text(step == 0 ? 'Start setup' : (step == titles.length - 1 ? 'Finish' : 'Next')),
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _body() {
    switch (step) {
      case 0:
        return const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('EcoSafar Drive connects to the car\'s JK BMS and the phone\'s GPS. It shows battery, range, trips '
              'and charging, and keeps logging in the background.', style: tBody),
          SizedBox(height: 12),
          Hint('This setup is for EcoSafar staff. It takes about 3 minutes. Keep the car\'s BMS switched on nearby.'),
        ]);
      case 1:
        if (a.cfg.hasPassword) {
          return const Hint('The admin password is already set.', color: C.green, icon: Icons.check_circle_outline);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('This password locks all settings on this phone, including the BMS settings.', style: tBody),
          const SizedBox(height: 14),
          TextIn(pwd1, 'Admin password', obscure: true),
          TextIn(pwd2, 'Repeat password', obscure: true),
          const Hint('It cannot be changed later. Keep it somewhere safe.', color: C.warn, icon: Icons.warning_amber_rounded),
        ]);
      case 2:
        return Column(children: [
          TextIn(vid, 'Vehicle number', hint: 'e.g. ICT-1234 or ES-01'),
          TextIn(model, 'Vehicle model'),
          TextIn(cust, 'Customer name'),
          TextIn(phone, 'Customer phone', type: TextInputType.phone),
          Row(children: [
            Expanded(child: NumField(cells, 'Cells in series', decimal: false)),
            const SizedBox(width: 12),
            Expanded(child: NumField(ah, 'Cell capacity (Ah)')),
          ]),
          TextIn(date, 'Conversion date', hint: 'e.g. 2026-12-10'),
          NumField(cost, 'Conversion price (Rs)', hint: 'Optional. Used to show the customer\'s payback time.'),
          TextIn(support, 'EcoSafar support number', type: TextInputType.phone),
        ]);
      case 3:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Trips, GPS and battery data are uploaded to the EcoSafar Google Drive whenever the phone has internet.',
              style: tBody),
          const SizedBox(height: 14),
          if (!customServer) ...[
            const Hint('This app is already linked to the EcoSafar cloud. Nothing to enter.',
                color: C.green, icon: Icons.check_circle_outline),
            const SizedBox(height: 8),
          ],
          if (customServer) ...[
            TextIn(url, 'Web app link', hint: 'https://script.google.com/macros/s/…/exec'),
            TextIn(key, 'Secret key', obscure: true),
          ],
          Row(children: [
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      a.cfg
                        ..cloudUrl = url.text.trim()
                        ..cloudKey = key.text.trim();
                      final m = await a.uploader.test();
                      setState(() {
                        busy = false;
                        cloudMsg = m;
                      });
                    },
              icon: const Icon(Icons.cloud_done_outlined),
              label: const Text('Test connection'),
            ),
          ]),
          if (cloudMsg != null)
            Hint(cloudMsg!, color: cloudMsg!.startsWith('Connected') ? C.green : C.warn),
          if (!customServer)
            TextButton(onPressed: () => setState(() => customServer = true), child: const Text('Use a different server'))
          else
            const Hint('You can skip this and add it later in More › Admin › Cloud upload.'),
        ]);
      case 4:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Pill('Please hand the phone to the customer', icon: Icons.person_outline, color: C.blue),
          const SizedBox(height: 16),
          Text('Dear ${a.cfg.customerName.isEmpty ? 'customer' : a.cfg.customerName},', style: tTitle),
          const SizedBox(height: 10),
          const Text(
            'This app records your car\'s battery readings, charging, when the car is switched on, and your trips '
            'with GPS location.\n\n'
            'With your permission, this information is sent to EcoSafar, the company that converted your car. '
            'EcoSafar uses it only for your warranty, service and safety, for example to call you if the battery '
            'shows a problem. It is not sold or shared with anyone else.\n\n'
            'The app shows a notification while it is recording. You can ask EcoSafar to stop sharing at any time.',
            style: TextStyle(fontFamily: kFont, color: C.text, fontSize: 15.5, height: 1.4),
          ),
          const SizedBox(height: 22),
          FilledButton(onPressed: () => _consent(true), child: const Text('I agree to share')),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: () => _consent(false), child: const Text('Don\'t share (keep data on this phone)')),
        ]);
      case 5:
        final p = perms;
        Widget row(String title, String sub, bool ok, VoidCallback act) => Box(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked, color: ok ? C.green : C.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: tTitle.copyWith(fontSize: 15)),
                    Text(sub, style: tSmall),
                  ]),
                ),
                if (!ok) TextButton(onPressed: act, child: const Text('Allow')),
              ]),
            );
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Allow these so the app can log trips and battery data in the background.', style: tBody),
          const SizedBox(height: 14),
          row('Bluetooth, location, notifications', 'Needed to talk to the BMS and record trips', p?.core ?? false, () async {
            await Perms.requestCore();
            await _refreshPerms();
          }),
          row('Location: Allow all the time', 'Keeps recording after the phone restarts', p?.locationAlways ?? false, () async {
            await Perms.requestAlways();
            await _refreshPerms();
          }),
          row('Battery: Unrestricted', 'Stops Android from closing the app', p?.battery ?? false, () async {
            await Perms.requestBattery();
            await Future.delayed(const Duration(seconds: 2));
            await _refreshPerms();
          }),
          Box(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              const Icon(Icons.phone_android, color: C.muted),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('On Infinix, Tecno, Xiaomi, Oppo, Vivo and Realme also turn on "Autostart" for EcoSafar Drive.',
                    style: tSmall),
              ),
              TextButton(
                onPressed: () async {
                  if (!await Native.openAutostartSettings()) await Perms.appSettings();
                },
                child: const Text('Open'),
              ),
            ]),
          ),
          TextButton.icon(onPressed: _refreshPerms, icon: const Icon(Icons.refresh), label: const Text('Check again')),
        ]);
      case 6:
        return ListenableBuilder(
          listenable: a.bms,
          builder: (context, _) {
            final b = a.bms;
            final d = b.last;
            final scanning = b.scanning;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Switch on the BMS and stay next to the car. Close the JK app on all phones first: '
                  'the BMS accepts only one connection.', style: tBody),
              const SizedBox(height: 12),
              Pill(b.status,
                  color: b.state == LinkState.connected ? C.green : (scanning ? C.blue : C.muted),
                  icon: b.state == LinkState.connected ? Icons.bluetooth_connected : Icons.bluetooth_searching),
              if (d != null) ...[
                const SizedBox(height: 12),
                Box(
                  accent: C.green,
                  child: StatGrid([
                    Stat('SOC', '${d.soc}', '%', color: C.green),
                    Stat('Voltage', d.voltage.toStringAsFixed(1), 'V'),
                    Stat('Cells', '${d.cells.length}', ''),
                  ]),
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: scanning
                    ? null
                    : () async {
                        if (!await Perms.requestCore()) {
                          setState(() => err = 'Bluetooth and location permission are needed.');
                          return;
                        }
                        final e = await b.scan();
                        if (e != null) setState(() => err = e);
                      },
                icon: scanning
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.bluetooth_searching),
                label: Text(scanning ? 'Searching…' : 'Search for BMS'),
              ),
              const SizedBox(height: 8),
              for (final r in b.found.where((x) => x.name.isNotEmpty || x.jk))
                MergeSemantics(child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.battery_charging_full, color: r.jk ? C.green : C.muted),
                  title: Text(r.name.isEmpty ? 'JK module (no name)' : r.name, style: tBody),
                  subtitle: Text('${r.mac} · ${r.signal}', style: tSmall),
                  trailing: const Icon(Icons.chevron_right, color: C.muted),
                  onTap: () => b.pick(r),
                )),
              const Hint('You can finish without a BMS and connect it later from More › Admin.'),
            ]);
          },
        );
    }
    return const SizedBox();
  }
}
