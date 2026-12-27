import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'core/theme.dart';
import 'book.dart';
import 'fleet.dart';
import 'live.dart';
import 'notify.dart';
import 'screens/alerts.dart';
import 'screens/customers.dart';
import 'screens/enquiries.dart';
import 'screens/fleet.dart';
import 'screens/login.dart';
import 'screens/map.dart';
import 'screens/settings.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // the owner's app keeps the dark look
  ThemeCtl.mode.value = 2;
  ThemeCtl.resolve(Brightness.dark);
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: C.bg,
  ));
  runApp(const AdminApp());
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'EcoSafar Admin',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        builder: (context, child) => PageBackground(child: child!),
        home: const Gate(),
      );
}

class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  bool ready = false;

  @override
  void initState() {
    super.initState();
    Api.I.load().then((_) => setState(() => ready = true));
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return Scaffold(backgroundColor: C.bg);
    if (!Api.I.configured) return LoginScreen(onDone: () => setState(() {}));
    return Shell(onSignOut: () async {
      Fleet.I.clear();
      Customers.I.clear();
      LiveFleet.I.clear();
      Leads.I.clear();
      await Api.I.signOut();
      setState(() {});
    });
  }
}

class Shell extends StatefulWidget {
  final VoidCallback onSignOut;
  const Shell({super.key, required this.onSignOut});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Fleet.I.start();
    Customers.I.start();
    _live();
    Fleet.I.addListener(_seen);
    Notifier.I.load();
  }

  /// What the owner has seen in the app is not notified about later.
  void _seen() {
    if (Fleet.I.error == null && Fleet.I.updated != null) Notifier.I.look(Fleet.I.cars, Customers.I.pending.length, leads: Fleet.I.leads, tell: false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Fleet.I.removeListener(_seen);
    Fleet.I.stop();
    Customers.I.stop();
    LiveFleet.I.stop();
    super.dispose();
  }

  /// Live positions run only while the Fleet or the Map tab is on screen, with the app open.
  void _live() {
    final on = tab <= 1 && WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused;
    on ? LiveFleet.I.start() : LiveFleet.I.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      Fleet.I.start();
      Customers.I.start();
    } else if (s == AppLifecycleState.paused) {
      Fleet.I.stop();
      Customers.I.stop();
    }
    _live();
  }

  // built once: a refresh redraws the badges here, not all five pages
  late final pages = [
    const FleetScreen(),
    const MapScreen(),
    const CustomersScreen(),
    const AlertsScreen(),
    SettingsScreen(onSignOut: widget.onSignOut),
  ];
  final opened = <int>{0};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: tab, children: [
          for (var i = 0; i < pages.length; i++)
            opened.contains(i) ? TickerMode(enabled: i == tab, child: pages[i]) : const SizedBox(),
        ]),
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: Listenable.merge([Fleet.I, Customers.I]),
        builder: (context, _) {
          final problems = Fleet.I.cars.where((c) => c.problem).length;
          final waiting = Customers.I.pending.length + Fleet.I.leads;
          return NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) {
              setState(() {
                tab = i;
                opened.add(i);
              });
              if (i == 2) Customers.I.refresh();
              _live();
            },
            destinations: [
              const NavigationDestination(
                  icon: Icon(Icons.directions_car_outlined), selectedIcon: Icon(Icons.directions_car), label: 'Fleet'),
              const NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: 'Map'),
              NavigationDestination(
                icon: Badge(
                    isLabelVisible: waiting > 0, label: Text('$waiting'), child: const Icon(Icons.people_outline)),
                selectedIcon: const Icon(Icons.people),
                label: 'Customers',
              ),
              NavigationDestination(
                icon: Badge(
                    isLabelVisible: problems > 0, label: Text('$problems'), child: const Icon(Icons.notifications_none)),
                selectedIcon: const Icon(Icons.notifications),
                label: 'Alerts',
              ),
              const NavigationDestination(
                  icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
            ],
          );
        },
      ),
    );
  }
}
