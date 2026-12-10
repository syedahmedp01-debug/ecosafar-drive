import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'core/theme.dart';
import 'ui/screens/battery_screen.dart';
import 'ui/screens/charging_screen.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/more_screen.dart';
import 'ui/screens/trips_screen.dart';
import 'ui/setup_wizard.dart';
import 'ui/splash.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: C.bg2,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  // Starts logging even when the app is launched in the background by the system.
  unawaited(AppState.I.init());
  runApp(const EcoSafarApp());
}

class EcoSafarApp extends StatelessWidget {
  const EcoSafarApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'EcoSafar Drive',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const RootGate(),
      );
}

/// Splash → first-time setup → main app. The splash replays when the app is
/// opened again after a while in the background.
class RootGate extends StatefulWidget {
  const RootGate({super.key});
  @override
  State<RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<RootGate> {
  bool splash = true;
  int _run = 0;
  DateTime? _hiddenAt;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onHide: () => _hiddenAt = DateTime.now(),
      onShow: () {
        final h = _hiddenAt;
        if (h != null && DateTime.now().difference(h).inMinutes >= 5 && mounted) {
          setState(() {
            splash = true;
            _run++;
          });
        }
      },
    );
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppState.I.ready,
      builder: (context, ready, _) {
        final Widget main;
        if (!ready) {
          main = const Scaffold(backgroundColor: C.bg, body: Center(child: CircularProgressIndicator()));
        } else if (!AppState.I.cfg.setupDone) {
          main = SetupWizard(onDone: () => setState(() {}));
        } else {
          main = const HomeShell();
        }
        return Stack(children: [
          Positioned.fill(child: main),
          if (splash)
            Positioned.fill(
              child: Splash(
                key: ValueKey(_run),
                onDone: () {
                  if (mounted) setState(() => splash = false);
                },
              ),
            ),
        ]);
      },
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    const pages = [HomeScreen(), BatteryScreen(), TripsScreen(), ChargingScreen(), MoreScreen()];
    return Scaffold(
      body: SafeArea(bottom: false, child: IndexedStack(index: tab, children: pages)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.speed_outlined), selectedIcon: Icon(Icons.speed), label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.battery_std_outlined), selectedIcon: Icon(Icons.battery_charging_full), label: 'Battery'),
          NavigationDestination(icon: Icon(Icons.route_outlined), selectedIcon: Icon(Icons.route), label: 'Trips'),
          NavigationDestination(icon: Icon(Icons.ev_station_outlined), selectedIcon: Icon(Icons.ev_station), label: 'Charging'),
          NavigationDestination(icon: Icon(Icons.more_horiz), selectedIcon: Icon(Icons.more_horiz), label: 'More'),
        ],
      ),
    );
  }
}
