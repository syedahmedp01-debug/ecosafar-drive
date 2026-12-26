import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../bms/jk_protocol.dart';
import '../data/db.dart';

/// This car as the EcoSafar cloud knows it, for a phone that is not connected to the car itself:
/// what the phone that is with the car reported (place, battery, cells, mode), and the trips and
/// charging the car's other phones recorded. The server only ever answers for the car this phone
/// is registered to.
class CloudCar extends ChangeNotifier {
  final Db db;
  CloudCar(this.db);

  /// The car's last status (soc, mode, lat, lon, battery snapshot …), or null.
  Map<String, dynamic>? status;

  /// When the car was last reported, and by which phone ("this phone" or the other phone's model).
  DateTime? seen;
  String via = '';
  List<Map<String, dynamic>> trips = [], charges = [], phones = [];
  DateTime? syncedAt;
  String? error;
  bool busy = false;

  /// EcoSafar's corrections ("cal") and the server's own figures of this car ("summary").
  Map<String, dynamic> cal = {}, summary = {};

  /// Battery health corrected by EcoSafar: shown to the customer, always marked as corrected.
  ({double value, double? measured, String reason})? get ownerSoh {
    final s = cal['soh'];
    if (s is! Map || s['value'] is! num) return null;
    return (value: (s['value'] as num).toDouble(), measured: (s['measured'] as num?)?.toDouble(), reason: '${s['reason'] ?? ''}');
  }

  /// Real capacity measured on the server from all phones of this car (newer servers only).
  int? get realAh => (summary['real_ah'] as num?)?.toInt();

  static Map<String, dynamic> _map(Object? o) => o is Map ? o.cast<String, dynamic>() : {};

  bool get hasCar => status != null && seen != null;

  void changed() => notifyListeners();
  bool get fromOtherPhone => hasCar && via.isNotEmpty && via != 'this phone';

  /// Another phone of this car is with it right now (it reported the car on, driving or charging
  /// in the last 4 minutes).
  bool get liveElsewhere {
    if (!fromOtherPhone) return false;
    if (DateTime.now().difference(seen!).inMinutes >= 4) return false;
    final m = '${status?['mode'] ?? ''}';
    return m == 'Driving' || m == 'Charging' || m == 'Car on' || m == 'Parked';
  }

  /// The pack as last reported (cells etc.), or null.
  Map<String, dynamic>? get battery {
    final b = status?['battery'];
    return b is Map ? b.cast<String, dynamic>() : null;
  }

  /// Trips and charging recorded by the car's other phones (newest first).
  List<Map<String, dynamic>> get otherTrips => trips.where((t) => t['mine'] != true).toList();
  List<Map<String, dynamic>> get otherCharges => charges.where((c) => c['mine'] != true).toList();

  /// Cursors: only newer rows are asked for.
  int get tripsAfter => trips.isEmpty ? 0 : trips.map((t) => _ms(t['start'])).reduce((a, b) => a > b ? a : b);
  int get chargesAfter => charges.isEmpty ? 0 : charges.map((t) => _ms(t['start'])).reduce((a, b) => a > b ? a : b);

  static int _ms(Object? v) => v is num ? v.toInt() : 0;

  Future<void> load() async {
    try {
      final s = await db.get('cloud_car');
      if (s == null) return;
      final j = jsonDecode(s);
      if (j is! Map) return;
      final m = j.cast<String, dynamic>();
      status = (m['status'] as Map?)?.cast<String, dynamic>();
      seen = _ms(m['seen']) > 0 ? DateTime.fromMillisecondsSinceEpoch(_ms(m['seen'])) : null;
      via = '${m['via'] ?? ''}';
      cal = _map(m['cal']);
      summary = _map(m['summary']);
      trips = _list(m['trips']);
      charges = _list(m['charges']);
      phones = _list(m['phones']);
      syncedAt = _ms(m['synced']) > 0 ? DateTime.fromMillisecondsSinceEpoch(_ms(m['synced'])) : null;
      notifyListeners();
    } catch (e) {
      debugPrint('CLOUD: cached car unreadable: $e');
    }
  }

  static List<Map<String, dynamic>> _list(Object? o) =>
      [for (final x in (o is List ? o : const [])) if (x is Map) x.cast<String, dynamic>()];

  /// A reply of the server's "sync" (newer trips and charges are added to the ones already here).
  Future<void> apply(Map<String, dynamic> j) async {
    final v = j['vehicle'];
    if (v is Map) {
      status = (v['status'] as Map?)?.cast<String, dynamic>();
      seen = _ms(v['seen']) > 0 ? DateTime.fromMillisecondsSinceEpoch(_ms(v['seen'])) : null;
      via = '${v['via'] ?? ''}';
      cal = _map(v['cal']);
      summary = _map(v['summary']);
    } else {
      status = null;
      seen = null;
      via = '';
    }
    List<Map<String, dynamic>> merge(List<Map<String, dynamic>> old, Object? fresh, int keep) {
      final byStart = {for (final x in old) _ms(x['start']): x};
      for (final x in _list(fresh)) {
        byStart[_ms(x['start'])] = x;
      }
      final out = byStart.values.toList()..sort((a, b) => _ms(b['start']).compareTo(_ms(a['start'])));
      return out.take(keep).toList();
    }

    trips = merge(trips, j['trips'], 150);
    charges = merge(charges, j['charges'], 80);
    phones = _list(j['phones']);
    syncedAt = DateTime.now();
    error = null;
    await db.set(
        'cloud_car',
        jsonEncode({
          'status': status,
          'seen': seen?.millisecondsSinceEpoch ?? 0,
          'via': via,
          'cal': cal,
          'summary': summary,
          'trips': trips,
          'charges': charges,
          'phones': phones,
          'synced': syncedAt!.millisecondsSinceEpoch,
        }));
    notifyListeners();
  }

  /// A cloud trip in the shape the app's own trips have (for the trip list and detail page).
  static Map<String, Object?> asLocalTrip(Map<String, dynamic> t) => {
        'id': 0,
        'remote': true,
        'via': '${t['via'] ?? ''}',
        'start_t': _ms(t['start']),
        'end_t': _ms(t['end']) > 0 ? _ms(t['end']) : _ms(t['start']),
        'km': (t['km'] as num?) ?? 0,
        'wh': (t['wh'] as num?) ?? 0,
        'ah': (t['ah'] as num?) ?? 0,
        'regen_wh': (t['regen_wh'] as num?) ?? 0,
        'soc_start': t['soc_start'],
        'soc_end': t['soc_end'],
        'max_a': (t['max_a'] as num?) ?? 0,
        'max_kw': (t['max_kw'] as num?) ?? 0,
        'max_spd': (t['max_spd'] as num?) ?? 0,
        'avg_spd': (t['avg_spd'] as num?) ?? 0,
        'move_s': 0,
        'max_temp': (t['max_temp'] as num?) ?? 0,
        'harsh': (t['harsh'] as num?)?.toInt() ?? 0,
        'score': (t['score'] as num?)?.toInt(),
        'start_lat': t['start_lat'],
        'start_lon': t['start_lon'],
        'end_lat': t['end_lat'],
        'end_lon': t['end_lon'],
      };

  /// The last reported pack as BmsData (to show cells etc. like a live reading), or null.
  BmsData? get batteryData {
    final b = battery;
    return b == null ? null : BmsData.fromSnapshot(b);
  }
}
