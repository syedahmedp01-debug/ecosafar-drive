import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'core/app_log.dart';
import 'core/errors.dart';
import 'core/theme.dart';
import 'platform/native.dart';
import 'ui/pages/hud_page.dart';
import 'ui/pages/reach_page.dart';
import 'ui/pages/share_page.dart';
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
          SystemChrome.setSystemUIOverlayStyle(barStyle(dark));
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

/// Splash → first-time setup → main app.
class RootGate extends StatefulWidget {
  const RootGate({super.key});
  @override
  State<RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<RootGate> {
  // once per start of the app; not again when the screens are rebuilt for a new light/dark look
  bool splash = !ThemeCtl.takeSwitch();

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

  /// Opens another tab from anywhere (0 home, 1 battery, 2 trips, 3 charging, 4 more).
  static final ValueNotifier<int> tab = ValueNotifier(0);

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  Timer? _sync;

  /// A tab is built when it is opened for the first time, then kept.
  final Set<int> _built = {0};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // while the app is on screen: this car from the cloud (other phones of the same car)
    _sync = Timer.periodic(const Duration(seconds: 60), (_) => _syncCar());
    Future.delayed(const Duration(seconds: 3), _syncCar);
    unawaited(_asked());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sync?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) return;
    _syncCar();
    unawaited(_asked());
    unawaited(AppState.I.widget.send(force: true)); // a widget added a moment ago shows the newest values
  }

  /// A tap on the notification, the widget or a shortcut (long press on the icon) brings its page along.
  Future<void> _asked() async {
    final page = await Native.takePage();
    if (!mounted || page == null || page.isEmpty) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    HomeShell.tab.value = page == 'charging' ? 3 : 0;
    final Widget? open = switch (page) { 'share' => const SharePage(), 'reach' => const ReachPage(), 'drive' => const HudPage(), _ => null };
    if (open != null) unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => open)));
  }

  void _syncCar() {
    if (!mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    unawaited(AppState.I.uploader.syncCar(quiet: true));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: HomeShell.tab,
        builder: (context, tab, _) {
          _built.add(tab);
          // Home draws its sky behind the status bar, the others stay below it
          const pages = <Widget>[
            HomeScreen(),
            SafeArea(bottom: false, child: BatteryScreen()),
            SafeArea(bottom: false, child: TripsScreen()),
            SafeArea(bottom: false, child: ChargingScreen()),
            SafeArea(bottom: false, child: MoreScreen()),
          ];
          return PopScope(
            // "back" goes to Home first, then leaves the app
            canPop: tab == 0,
            onPopInvokedWithResult: (did, _) {
              if (!did) HomeShell.tab.value = 0;
            },
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: barStyle(C.dark),
              child: Scaffold(
                // only the visible tab animates and listens to live values
                body: IndexedStack(index: tab, children: [
                  for (var i = 0; i < pages.length; i++)
                    _built.contains(i) ? TickerMode(enabled: i == tab, child: pages[i]) : const SizedBox(),
                ]),
                bottomNavigationBar: NavigationBar(
                  selectedIndex: tab,
                  onDestinationSelected: (i) => HomeShell.tab.value = i,
                  destinations: const [
                    NavigationDestination(icon: Icon(Icons.speed_outlined), selectedIcon: Icon(Icons.speed), label: 'Home'),
                    NavigationDestination(
                        icon: Icon(Icons.battery_std_outlined), selectedIcon: Icon(Icons.battery_charging_full), label: 'Battery'),
                    NavigationDestination(icon: Icon(Icons.route_outlined), selectedIcon: Icon(Icons.route), label: 'Trips'),
                    NavigationDestination(icon: Icon(Icons.ev_station_outlined), selectedIcon: Icon(Icons.ev_station), label: 'Charging'),
                    NavigationDestination(icon: Icon(Icons.more_horiz), selectedIcon: Icon(Icons.more_horiz), label: 'More'),
                  ],
                ),
              ),
            ),
          );
        },
      );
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
