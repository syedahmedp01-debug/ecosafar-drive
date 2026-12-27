import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../app_state.dart';
import '../core/format.dart';
import '../logic/engine.dart';
import '../ui/drive/car_now.dart';
import '../ui/drive/scene.dart' show CarState;
import 'native.dart';

/// Keeps the widget on the phone's home screen up to date (CarWidget.kt): the same car as on the Home
/// tab, told only when something changed that a person would notice.
class HomeWidget {
  final AppState a;
  HomeWidget(this.a);

  /// How many widgets are on the home screen (known after the first [send]).
  int placed = 0;
  Timer? _t;
  String _last = '';
  DateTime? _sent;

  void start() {
    for (final l in <Listenable>[a.engine, a.engine.live, a.bms, a.cloud]) {
      l.addListener(_soon);
    }
    _soon();
  }

  void _soon() => _t ??= Timer(const Duration(seconds: 8), () {
        _t = null;
        unawaited(send());
      });

  /// What the widget shows now. Null: leave it as it is (a demo must never look like the real car, and
  /// right after a restart nothing has been read yet: the last figures, with their time, are better).
  @visibleForTesting
  Map<String, Object?>? values() {
    final n = CarNow.read(), e = a.engine;
    if (n.demo || n.soc == null) return null;
    final eta = e.etaMin;
    // to the next 5 minutes: the estimate moves a little with every reading
    final full = eta == null || n.fromCloud ? null : e.carTime.add(Duration(minutes: (eta / 5).ceil() * 5));
    final today = e.summarize(1);
    final used = e.book.now?.days.where((d) => d.day == dayKey(DateTime.now())).firstOrNull?.used ?? 0;
    return {
      'soc': n.soc!.round(),
      if (n.range != null) 'km': n.range!.round(),
      'charging': n.state == CarState.charging,
      'state': switch (n.state) {
        CarState.charging when full != null => 'Charging, full around ${hm(full)}',
        CarState.driving when !n.fromCloud && e.tripKm >= 1 => 'Driving, ${f0(e.tripKm)} km so far',
        _ => n.label,
      },
      if (n.seen != null) 'at': n.seen!.millisecondsSinceEpoch,
      'more': today.km < 0.5 ? '' : 'Today ${f0(today.km)} km${used > 0 ? ', $used% used' : ''}${today.saved > 0 ? ', ${rs(today.saved)} saved' : ''}',
    };
  }

  /// Sends the values if they changed, or if the time of the reading is 5 minutes further.
  Future<void> send({bool force = false}) async {
    final now = DateTime.now(), fresh = _sent != null && now.difference(_sent!).inMinutes < 5;
    if (!force && placed == 0 && fresh) return; // nobody looks: new values now and then, for a widget added later
    final v = values();
    if (v == null) return;
    final what = jsonEncode({...v}..remove('at'));
    if (!force && what == _last && fresh) return;
    _last = what;
    _sent = now;
    placed = await Native.widget(v);
  }
}
