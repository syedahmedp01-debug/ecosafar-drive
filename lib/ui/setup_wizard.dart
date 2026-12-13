import 'package:flutter/material.dart';

import '../app_state.dart';
import '../bms/bms_service.dart';
import '../core/theme.dart';
import '../platform/native.dart';
import '../platform/perms.dart';
import 'register_panel.dart';
import 'widgets/common.dart';
import 'widgets/oem_guide.dart';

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

  static const titles = [
    'Welcome',
    'Register with EcoSafar',
    'Admin password',
    'Vehicle & customer',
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
        if (!cfg.registered) {
          setState(() => err = 'Register this phone first, or ask EcoSafar to activate it.');
          return;
        }
        _fillFromConfig();
        break;
      case 2:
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
      case 3:
        final c = int.tryParse(cells.text.trim()), r = parseNum(ah.text);
        if (cust.text.trim().isEmpty || phone.text.trim().isEmpty) {
          setState(() => err = 'Customer name and phone are required.');
          return;
        }
        if (c == null || c < 4 || c > 32 || r == null || r < 10) {
          setState(() => err = 'Check the cell count and capacity.');
          return;
        }
        // the car number comes from the EcoSafar server (registration) and is not edited here
        cfg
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
      case 5:
        final p = await Perms.status();
        setState(() => perms = p);
        if (!p.core || !p.notifications) {
          setState(() => err = 'Allow Bluetooth, location and notifications first (tap Allow on the first row).');
          return;
        }
        if (!p.locationAlways) {
          setState(() => err = 'Location must be "Allow all the time". Without it trips stop being recorded when the '
              'app is closed or the phone restarts.');
          return;
        }
        final h = await Native.health();
        if (OemGuide.family('${h['brand'] ?? ''}') != null && !cfg.oemDone) {
          setState(() => err = 'Do the ${h['brand']} steps above, then tick "Done".');
          return;
        }
        break;
      case 6:
        await _finish();
        return;
    }
    setState(() => step++);
  }

  /// After registration: show the details EcoSafar entered for this customer.
  void _fillFromConfig() {
    final c = a.cfg;
    vid.text = c.vehicleId;
    model.text = c.vehicleModel;
    cust.text = c.customerName;
    phone.text = c.customerPhone;
    date.text = c.conversionDate;
    cost.text = c.conversionCost > 0 ? c.conversionCost.toStringAsFixed(0) : '';
    cells.text = '${c.cellsSeries}';
    ah.text = c.ratedAh.toStringAsFixed(0);
    support.text = c.supportPhone;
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
              const BrandWordmark(size: 26),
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
          Hint('You need the car number and the key from EcoSafar, and internet. It takes about 3 minutes. '
              'Keep the car\'s BMS switched on nearby.'),
        ]);
      case 1:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Only phones registered with EcoSafar can use the EcoSafar cloud. Registration is needed once '
              'and needs internet.', style: tSmall),
          const SizedBox(height: 14),
          RegisterPanel(onRegistered: () {
            if (!mounted || step != 1) return;
            _fillFromConfig();
            setState(() {
              err = null;
              step = 2;
            });
          }),
        ]);
      case 2:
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
      case 3:
        return Column(children: [
          Box(
            accent: C.green,
            child: Row(children: [
              const Icon(Icons.verified_outlined, color: C.green),
              const SizedBox(width: 10),
              Expanded(child: Text('Car ${a.cfg.vehicleId}', style: tTitle)),
              const Text('from EcoSafar', style: tSmall),
            ]),
          ),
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
      case 4:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Pill('Please hand the phone to the customer', icon: Icons.person_outline, color: C.blue),
          const SizedBox(height: 16),
          Text('Dear ${a.cfg.customerName.isEmpty ? 'customer' : a.cfg.customerName},', style: tTitle),
          const SizedBox(height: 10),
          const Text(
            'This app records your car\'s battery readings, charging, when the car is switched on, and your trips '
            'with GPS location. It keeps recording in the background, also when the app is closed or not in use, '
            'so no trip or charge is missed.\n\n'
            'With your permission, this information is sent to EcoSafar, the company that converted your car. '
            'EcoSafar uses it only for your warranty, service and safety, for example to call you if the battery '
            'shows a problem. It is not sold or shared with anyone else. Every phone logged in to this car '
            '(for example your family\'s) also sees the car\'s trips, charging, battery and location.\n\n'
            'For safety and service, EcoSafar can also check and change the battery\'s settings, switch charging '
            'or driving power on or off (switch the car off) from its office, follow the car live on its map '
            'while the car is on, send you messages, and ask this phone for its app log when something does not '
            'work. Driving power is never switched off while the car is moving; the app tells you before it '
            'happens.\n\n'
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
          row('Bluetooth, location, notifications', 'Needed to talk to the BMS and record trips',
              (p?.core ?? false) && (p?.notifications ?? false), () async {
            await Perms.requestCore();
            await _refreshPerms();
            final q = perms;
            // refused before: Android no longer asks, so open the app's settings page instead
            if (q != null && !(q.core && q.notifications)) await Native.openAppInfo();
          }),
          row('Location: Allow all the time', 'Needed: keeps recording when the app is closed', p?.locationAlways ?? false, () async {
            await Perms.requestAlways();
            await _refreshPerms();
          }),
          row('Battery: Unrestricted', 'Stops Android from closing the app (pairing with the car also does this)',
              p?.battery ?? false, () async {
            await Perms.requestBattery();
            await Future.delayed(const Duration(seconds: 2));
            await _refreshPerms();
          }),
          OemGuide(onChanged: () => setState(() {})),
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
              const SizedBox(height: 6),
              const Hint('Not near the car (for example a second phone of the family)? Tap Finish. This phone then '
                  'shows the car from the EcoSafar cloud, and connects by itself when it is next to the car.'),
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
