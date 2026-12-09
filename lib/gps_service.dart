import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// Phone GPS: live speed and distance. Runs as a foreground service so logging
/// continues with the screen off.
class GpsService extends ChangeNotifier {
  double speedKmh = 0;
  double totalKm = 0; // all distance driven while the app runs
  double tripKm = 0; // distance of the current trip
  bool counting = false, running = false, demo = false;
  String status = 'GPS off';
  Position? _last;
  StreamSubscription<Position>? _sub;

  Future<void> start() async {
    if (running || demo) return;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      status = 'Location permission denied';
      notifyListeners();
      return;
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      status = 'Turn on phone location (GPS)';
      notifyListeners();
      return;
    }
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 1),
      foregroundNotificationConfig: const ForegroundNotificationConfig(
        notificationTitle: 'EcoSafar Drive',
        notificationText: 'Logging trip and battery data',
        enableWakeLock: true,
      ),
    );
    _sub = Geolocator.getPositionStream(locationSettings: settings).listen(_onPos, onError: (e) {
      status = 'GPS error: $e';
      running = false;
      notifyListeners();
    });
    running = true;
    status = 'GPS on';
    notifyListeners();
  }

  void _onPos(Position p) {
    speedKmh = p.speed > 0.5 ? p.speed * 3.6 : 0;
    if (p.accuracy > 25) {
      notifyListeners();
      return;
    }
    final l = _last;
    _last = p;
    if (l != null) {
      final m = Geolocator.distanceBetween(l.latitude, l.longitude, p.latitude, p.longitude);
      final dt = p.timestamp.difference(l.timestamp).inMilliseconds / 1000.0;
      if (dt > 0 && m / dt < 60 && speedKmh > 3) {
        totalKm += m / 1000;
        if (counting) tripKm += m / 1000;
      }
    }
    notifyListeners();
  }

  void startTrip() {
    tripKm = 0;
    counting = true;
  }

  void stopTrip() => counting = false;

  /// Used by demo mode instead of real GPS.
  void demoTick(double kmh, double dtSec) {
    demo = dtSec > 0;
    speedKmh = kmh;
    if (kmh > 3) {
      final km = kmh * dtSec / 3600;
      totalKm += km;
      if (counting) tripKm += km;
    }
  }

  Future<void> stop() async {
    await _sub?.cancel();
    running = false;
    status = 'GPS off';
    notifyListeners();
  }
}
