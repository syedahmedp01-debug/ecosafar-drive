import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'store.dart';

/// Fleet data shared by all tabs, brought up to date every 30 seconds while the app is open.
class Fleet extends ChangeNotifier {
  static final Fleet I = Fleet._();
  Fleet._();

  List<Car> cars = [];
  List<Map<String, dynamic>> alerts = [];
  DateTime? updated;
  String? error;

  /// Of the server; 0 until known, or before v11.
  int version = 0;

  /// Enquiries from the website that nobody has looked at.
  int leads = 0;

  /// Separate from the data, so the spinner does not redraw every screen.
  final busy = ValueNotifier<bool>(false);
  Timer? _timer;
  int _session = 0;

  /// Something was changed from another screen (the number of new enquiries).
  void changed() => notifyListeners();

  Car? car(String id) => cars.where((c) => c.id == id).firstOrNull;

  Future<void> refresh() async {
    if (busy.value) return;
    busy.value = true;
    final mine = _session;
    try {
      final r = await Api.I.fleet();
      if (mine != _session) return; // signed out meanwhile
      cars = r.cars;
      alerts = r.alerts;
      version = r.version;
      leads = r.leads;
      updated = DateTime.now();
      error = null;
      debugPrint('ADMIN: fleet ${cars.length} cars, ${alerts.length} alerts');
    } catch (e) {
      if (mine != _session) return;
      error = e.toString();
      debugPrint('ADMIN: fleet error $e');
    } finally {
      busy.value = false;
      if (mine == _session) notifyListeners();
    }
  }

  Future<void> start() async {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
    if (updated == null && cars.isEmpty) {
      final m = await Store.read('fleet');
      if (m != null && cars.isEmpty) {
        final r = Api.parseFleet(m);
        cars = r.cars;
        alerts = r.alerts;
        version = r.version;
        leads = r.leads;
        notifyListeners();
      }
    }
    await refresh();
  }

  void stop() => _timer?.cancel();

  /// Signed out: nothing of the old account stays in memory.
  void clear() {
    stop();
    _session++;
    cars = [];
    alerts = [];
    version = leads = 0;
    updated = null;
    error = null;
  }
}
