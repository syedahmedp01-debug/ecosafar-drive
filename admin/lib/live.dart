import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';

/// Live positions of the whole fleet while the Map tab is open (server v6). Asking keeps the
/// cars' live mode on: the phone that is with each car sends its position every 10 seconds.
/// Nothing is asked while the map is closed, so the customers' phones go back to normal.
class LiveFleet extends ChangeNotifier {
  static final LiveFleet I = LiveFleet._();
  LiveFleet._();

  /// Normalised car number → its latest live position.
  Map<String, LivePos> byCar = {};
  DateTime? updated;
  String? error;
  bool unsupported = false;
  Timer? _timer;
  bool _busy = false;

  LivePos? of(String vehicle) {
    final p = byCar[normVid(vehicle)];
    return p != null && p.fresh ? p : null;
  }

  int get liveCount => byCar.values.where((p) => p.fresh).length;

  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
    _tick();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final list = await Api.I.live();
      byCar = {for (final p in list) normVid(p.vehicle): p};
      updated = DateTime.now();
      error = null;
      unsupported = false;
    } on ApiError catch (e) {
      if (e.message == 'unknown action') {
        unsupported = true;
        stop(); // older server: no live map
      } else {
        error = e.message;
      }
    } catch (e) {
      error = '$e';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
