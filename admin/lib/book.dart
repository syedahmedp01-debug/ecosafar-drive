import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';

/// Customers, their phones and the fleet settings, refreshed while the app is open.
class Customers extends ChangeNotifier {
  static final Customers I = Customers._();
  Customers._();

  List<Customer> customers = [];
  List<Phone> phones = [];
  FleetSettings settings = FleetSettings('off', null, null, '');
  bool loaded = false, loading = false;
  String? error;
  Timer? _timer;

  List<Phone> get pending => phones.where((p) => p.pending).toList();
  List<Phone> phonesOf(String vehicle) => phones.where((p) => p.vehicle == vehicle && !p.pending).toList();

  void _take(Book b) {
    customers = b.customers;
    phones = b.phones;
    settings = b.settings;
    loaded = true;
    error = null;
    debugPrint('ADMIN: customers ${customers.length}, phones ${phones.length}, pending ${pending.length}, esp ${settings.esp}');
  }

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    notifyListeners();
    try {
      _take(await Api.I.customers());
    } catch (e) {
      error = e.toString();
      debugPrint('ADMIN: customers error $e');
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Runs an owner change; returns null when done, else the error message.
  Future<String?> change(Future<Book> Function() f) async {
    loading = true;
    notifyListeners();
    try {
      _take(await f());
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => refresh());
    refresh();
  }

  void stop() => _timer?.cancel();
}
