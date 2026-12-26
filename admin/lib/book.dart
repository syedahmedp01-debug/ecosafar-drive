import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'store.dart';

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
  int _session = 0;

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

  /// [quiet] = in the background, without the spinner.
  Future<void> refresh({bool quiet = false}) async {
    if (loading) return;
    loading = true;
    if (!quiet) notifyListeners();
    final mine = _session;
    try {
      final b = await Api.I.customers();
      if (mine != _session) return;
      _take(b);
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

  Future<void> start() async {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => refresh(quiet: true));
    if (!loaded) {
      final m = await Store.read('customers');
      if (m != null && !loaded) {
        final b = Api.I.parseBook(m);
        customers = b.customers;
        phones = b.phones;
        settings = b.settings;
        notifyListeners();
      }
    }
    await refresh(quiet: true);
  }

  /// Signed out: nothing of the old account stays in memory.
  void clear() {
    stop();
    _session++;
    customers = [];
    phones = [];
    settings = FleetSettings('off', null, null, '');
    loaded = false;
    error = null;
  }

  void stop() => _timer?.cancel();
}
