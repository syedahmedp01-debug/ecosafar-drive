import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'core/theme.dart';
import 'fleet.dart';
import 'screens/alerts.dart';
import 'screens/fleet.dart';
import 'screens/login.dart';
import 'screens/map.dart';
import 'screens/settings.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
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
    if (!ready) return const Scaffold(backgroundColor: C.bg);
    if (!Api.I.configured) return LoginScreen(onDone: () => setState(() {}));
    return Shell(onSignOut: () async {
      Fleet.I.stop();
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
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Fleet.I.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      Fleet.I.start();
    } else if (s == AppLifecycleState.paused) {
      Fleet.I.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const FleetScreen(),
      const MapScreen(),
      const AlertsScreen(),
      SettingsScreen(onSignOut: widget.onSignOut),
    ];
    return ListenableBuilder(
      listenable: Fleet.I,
      builder: (context, _) {
        final problems = Fleet.I.cars.where((c) => c.problem).length;
        return Scaffold(
          body: SafeArea(bottom: false, child: IndexedStack(index: tab, children: pages)),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: [
              const NavigationDestination(
                  icon: Icon(Icons.directions_car_outlined), selectedIcon: Icon(Icons.directions_car), label: 'Fleet'),
              const NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: 'Map'),
              NavigationDestination(
                icon: Badge(
                    isLabelVisible: problems > 0, label: Text('$problems'), child: const Icon(Icons.notifications_none)),
                selectedIcon: const Icon(Icons.notifications),
                label: 'Alerts',
              ),
              const NavigationDestination(
                  icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
            ],
          ),
        );
      },
    );
  }
}
