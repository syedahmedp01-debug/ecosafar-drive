import 'dart:async';

import 'package:flutter/foundation.dart';

import 'analysis.dart';
import 'api.dart';

/// Live positions of the whole fleet while the Map tab is open (server v6). Asking keeps the
/// cars' live mode on: the phone that is with each car sends its position every 10 seconds.
/// Nothing is asked while the map is closed, so the customers' phones go back to normal.
class LiveFleet extends ChangeNotifier {
  static final LiveFleet I = LiveFleet._();
  LiveFleet._();

  /// Normalised car number → its latest live position.
  Map<String, LivePos> byCar = {};

  /// Where each car was since the map opened: [t, lat, lon, km/h], at most [_trail] points.
  final Map<String, List<List<double>>> trails = {};
  final Map<String, JumpFilter> _filters = {};
  static const _trail = 240;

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

  void clear() {
    stop();
    byCar = {};
    trails.clear();
    _filters.clear();
    updated = null;
  }

  @visibleForTesting
  void take(List<LivePos> list) {
    final next = <String, LivePos>{};
    for (final p in list) {
      final id = normVid(p.vehicle), old = byCar[id];
      final t = p.t ?? p.fetched.millisecondsSinceEpoch - p.ageS * 1000;
      final trail = trails.putIfAbsent(id, () => []);
      if (trail.isNotEmpty && t <= trail.last[0]) {
        next[id] = p.at(old?.lat ?? p.lat, old?.lon ?? p.lon); // the same report again
        continue;
      }
      if (!p.hasLocation) {
        next[id] = p;
        continue;
      }
      if (!_filters.putIfAbsent(id, JumpFilter.new).accept(p.lat!, p.lon!, t)) {
        next[id] = p.at(old?.lat, old?.lon); // speed and battery are new, the place is not believed yet
        continue;
      }
      next[id] = p;
      trail.add([t, p.lat!, p.lon!, p.spd ?? 0]);
      if (trail.length > _trail) trail.removeAt(0);
    }
    byCar = next;
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      take(await Api.I.live());
      updated = DateTime.now();
      error = null;
      unsupported = false;
    } on ApiError catch (e) {
      if (e.oldServer) {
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
