import 'package:flutter/material.dart';
import 'app_state.dart';
import 'bms_service.dart';
import 'screens/charging_screen.dart';
import 'screens/health_screen.dart';
import 'screens/live_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/usage_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppState.I.init();
  runApp(const EcoSafarApp());
}

class EcoSafarApp extends StatelessWidget {
  const EcoSafarApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'EcoSafar Drive',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const HomeShell(),
      );
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;

  @override
  void initState() {
    super.initState();
    // Reconnect to the saved BMS automatically.
    final bms = AppState.I.bms;
    if (bms.savedId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => bms.scan());
    }
  }

  @override
  Widget build(BuildContext context) {
    const pages = [LiveScreen(), UsageScreen(), ChargingScreen(), HealthScreen(), SettingsScreen()];
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: tab, children: pages)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.speed_outlined), selectedIcon: Icon(Icons.speed), label: 'Live'),
          NavigationDestination(icon: Icon(Icons.route_outlined), selectedIcon: Icon(Icons.route), label: 'Usage'),
          NavigationDestination(
              icon: Icon(Icons.ev_station_outlined), selectedIcon: Icon(Icons.ev_station), label: 'Charging'),
          NavigationDestination(
              icon: Icon(Icons.favorite_outline), selectedIcon: Icon(Icons.favorite), label: 'Health'),
          NavigationDestination(icon: Icon(Icons.tune_outlined), selectedIcon: Icon(Icons.tune), label: 'Settings'),
        ],
      ),
    );
  }
}

/// Top bar used on every tab.
class TopBar extends StatelessWidget {
  final String title;
  const TopBar(this.title, {super.key});
  @override
  Widget build(BuildContext context) {
    final bms = AppState.I.bms;
    return ListenableBuilder(
      listenable: bms,
      builder: (c, _) {
        final on = bms.live;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(children: [
            const Logo(size: 22),
            const SizedBox(width: 8),
            Text(title, style: const TextStyle(color: Brand.muted, fontSize: 15)),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: (on ? Brand.green : Brand.muted).withOpacity(0.15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(children: [
                Icon(Icons.bluetooth, size: 14, color: on ? Brand.green : Brand.muted),
                const SizedBox(width: 4),
                Text(bms.state == LinkState.demo ? 'Demo' : (on ? 'Live' : 'Offline'),
                    style: TextStyle(fontSize: 12, color: on ? Brand.green : Brand.muted)),
              ]),
            ),
          ]),
        );
      },
    );
  }
}
