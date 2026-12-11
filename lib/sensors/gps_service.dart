import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../core/mathx.dart';

class Fix {
  final DateTime t;
  final double lat, lon, speedKmh, accuracy, heading;
  Fix(this.t, this.lat, this.lon, this.speedKmh, this.accuracy, this.heading);
}

/// Phone GPS: speed, distance (odometer) and fixes for the trip track.
/// Keeps running in the background because the app holds a foreground
/// service of type "location". A watchdog restarts the stream if it stalls.
class GpsService extends ChangeNotifier {
  double speedKmh = 0;
  double odoKm = 0; // distance driven while the app was running
  Fix? last;
  bool running = false, demo = false;
  String status = 'GPS off';
  void Function(Fix f)? onFix;

  StreamSubscription<Position>? _sub;
  Timer? _watch;
  Fix? _prevGood;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  bool get hasFix => last != null && DateTime.now().difference(last!.t).inSeconds < 20;

  Future<bool> permitted() async {
    final p = await Geolocator.checkPermission();
    return p == LocationPermission.always || p == LocationPermission.whileInUse;
  }

  Future<void> start() async {
    if (running || demo) return;
    try {
      if (!await permitted()) {
        status = 'Location permission needed';
        notifyListeners();
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        status = 'Phone location (GPS) is off';
        notifyListeners();
        _arm();
        return;
      }
      // The phone's own GPS (LocationManager), not Google's fused provider: the fused one shows a
      // "Location Accuracy" pop-up when Google location accuracy is off, and stops the stream if the
      // user says No. Plain GPS is what a moving car needs anyway.
      final settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 2),
        forceLocationManager: true,
      );
      await _sub?.cancel();
      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(_onPos, onError: (Object e) {
        status = 'GPS error: $e';
        running = false;
        notifyListeners();
      });
      running = true;
      status = 'Searching for GPS…';
      notifyListeners();
    } catch (e) {
      status = 'GPS error: $e';
      running = false;
      notifyListeners();
    }
    _arm();
  }

  void _arm() {
    _watch?.cancel();
    _watch = Timer.periodic(const Duration(seconds: 60), (_) async {
      if (demo) return;
      final stale = last == null || DateTime.now().difference(last!.t).inSeconds > 150;
      if (!running || stale) {
        running = false;
        await _sub?.cancel();
        await start();
      }
    });
  }

  void _onPos(Position p) {
    if (demo) return;
    final f = Fix(p.timestamp.toLocal(), p.latitude, p.longitude, p.speed > 0.4 ? p.speed * 3.6 : 0, p.accuracy,
        p.heading);
    _accept(f);
  }

  void _accept(Fix f) {
    last = f;
    speedKmh = f.speedKmh;
    status = 'GPS ±${f.accuracy.toStringAsFixed(0)} m';
    if (f.accuracy <= 30) {
      final g = _prevGood;
      if (g != null) {
        final m = haversineM(g.lat, g.lon, f.lat, f.lon);
        final dt = f.t.difference(g.t).inMilliseconds / 1000.0;
        // Count distance only when actually moving, and ignore GPS jumps.
        if (dt > 0 && m / dt < 55 && (f.speedKmh > 3 || m > 3 * f.accuracy)) {
          odoKm += m / 1000;
        }
      }
      _prevGood = f;
    }
    onFix?.call(f);
    final now = DateTime.now();
    if (now.difference(_lastNotify).inMilliseconds > 800) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  /// Demo mode feeds a simulated drive around Islamabad.
  double _dLat = 33.6844, _dLon = 73.0479, _dHdg = 40;
  void demoTick(double kmh, double dtSec) {
    demo = dtSec > 0;
    if (!demo) {
      speedKmh = 0;
      _prevGood = null;
      last = null;
      notifyListeners();
      return;
    }
    final m = kmh / 3.6 * dtSec;
    _dHdg += (kmh > 1 ? 4 : 0) * (DateTime.now().millisecond % 3 - 1);
    final rad = _dHdg * math.pi / 180;
    _dLat += m * math.cos(rad) / 111320;
    _dLon += m * math.sin(rad) / (111320 * math.cos(_dLat * math.pi / 180));
    final base = last?.t ?? DateTime.now();
    _accept(Fix(base.add(Duration(milliseconds: (dtSec * 1000).round())), _dLat, _dLon, kmh, 5, _dHdg));
  }

  Future<void> stop() async {
    _watch?.cancel();
    await _sub?.cancel();
    running = false;
    status = 'GPS off';
    notifyListeners();
  }
}
