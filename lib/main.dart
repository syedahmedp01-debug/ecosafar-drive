import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'core/app_log.dart';
import 'core/errors.dart';
import 'core/theme.dart';
import 'ui/screens/battery_screen.dart';
import 'ui/screens/charging_screen.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/more_screen.dart';
import 'ui/screens/trips_screen.dart';
import 'ui/setup_wizard.dart';
import 'ui/splash.dart';

void main() {
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    AppLog.install();
    FlutterError.onError = (d) {
      FlutterError.presentError(d);
      AppErrors.record(d.exception, d.stack);
    };
    PlatformDispatcher.instance.onError = (e, s) {
      AppErrors.record(e, s);
      return true;
    };
    ErrorWidget.builder = (d) => Container(
          padding: const EdgeInsets.all(12),
          color: C.card,
          child: Text('This part could not be shown. It has been reported to EcoSafar.',
              style: TextStyle(fontFamily: kFont, color: C.muted, fontSize: 13)),
        );
    // Starts logging even when the app is launched in the background by the system.
    unawaited(AppState.I.init());
    runApp(const EcoSafarApp());
  }, AppErrors.record);
}

/// The app, in the light or dark look ([ThemeCtl]). Switching rebuilds every screen.
class EcoSafarApp extends StatefulWidget {
  const EcoSafarApp({super.key});

  @override
  State<EcoSafarApp> createState() => _EcoSafarAppState();
}

class _EcoSafarAppState extends State<EcoSafarApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // the phone switched between its light and dark mode
  @override
  void didChangePlatformBrightness() {
    if (ThemeCtl.mode.value == 0) setState(() {});
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: ThemeCtl.mode,
        builder: (context, _, __) {
          final dark = ThemeCtl.resolve(WidgetsBinding.instance.platformDispatcher.platformBrightness);
          SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: dark ? const Color(0xFF101E29) : const Color(0xFFFFFFFF),
            systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          ));
          return MaterialApp(
            title: 'EcoSafar Drive',
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            // every screen reads the theme colours when it is built: a new key rebuilds them all
            builder: (context, child) => PageBackground(child: KeyedSubtree(key: ValueKey(dark), child: child!)),
            home: const RootGate(),
          );
        },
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
  // no splash again when the screens are rebuilt for a new light/dark look
  bool splash = !ThemeCtl.takeSwitch();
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
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.I.ready, AppState.I.startError]),
      builder: (context, _) {
        final ready = AppState.I.ready.value;
        final Widget main;
        final err = AppState.I.startError.value;
        if (!ready && err != null) {
          main = _StartError(err);
        } else if (!ready) {
          main = const Scaffold(backgroundColor: Colors.transparent, body: Center(child: CircularProgressIndicator()));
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

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int tab = 0;
  Timer? _sync;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // while the app is on screen: this car from the cloud (other phones of the same car)
    _sync = Timer.periodic(const Duration(seconds: 60), (_) => _syncCar());
    Future.delayed(const Duration(seconds: 3), _syncCar);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sync?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _syncCar();
  }

  void _syncCar() {
    if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    unawaited(AppState.I.uploader.syncCar(quiet: true));
  }

  @override
  Widget build(BuildContext context) {
    const pages = [HomeScreen(), BatteryScreen(), TripsScreen(), ChargingScreen(), MoreScreen()];
    return Scaffold(
      // only the visible tab animates (the car on Home stops while another tab is open)
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: tab, children: [
          for (var i = 0; i < pages.length; i++) TickerMode(enabled: i == tab, child: pages[i]),
        ]),
      ),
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

class _StartError extends StatelessWidget {
  final String error;
  const _StartError(this.error);

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Spacer(),
              const Icon(Icons.error_outline, color: C.warn, size: 40),
              const SizedBox(height: 12),
              Text('EcoSafar Drive could not start', style: tHeader),
              const SizedBox(height: 8),
              Text(error, style: tSmall, maxLines: 8, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 20),
              FilledButton(onPressed: AppState.I.retry, child: const Text('Try again')),
              const Spacer(),
            ]),
          ),
        ),
      );
}
