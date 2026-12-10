import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';

/// Fleet data shared by all tabs, refreshed every minute while the app is open.
class Fleet extends ChangeNotifier {
  static final Fleet I = Fleet._();
  Fleet._();

  List<Car> cars = [];
  List<Map<String, dynamic>> alerts = [];
  DateTime? updated;
  String? error;
  bool loading = false;
  Timer? _timer;

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    notifyListeners();
    try {
      final r = await Api.I.fleet();
      cars = r.cars;
      alerts = r.alerts;
      updated = DateTime.now();
      error = null;
      debugPrint('ADMIN: fleet ${cars.length} cars, ${alerts.length} alerts');
    } catch (e) {
      error = e.toString();
      debugPrint('ADMIN: fleet error $e');
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => refresh());
    refresh();
  }

  void stop() => _timer?.cancel();
}
