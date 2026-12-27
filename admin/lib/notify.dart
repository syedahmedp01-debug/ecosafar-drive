import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'api.dart';
import 'stats.dart';

const _task = 'fleet-check';

/// Runs without the app's screens, about every 15 minutes (Android decides when exactly).
@pragma('vm:entry-point')
void backgroundCheck() {
  Workmanager().executeTask((task, data) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await Api.I.load();
      if (!Api.I.configured) return true;
      final fleet = await Api.I.fleet();
      final book = await Api.I.customers();
      await Notifier.I.look(fleet.cars, book.phones.where((p) => p.pending).length, leads: fleet.leads);
    } catch (e) {
      debugPrint('ADMIN: background check $e'); // no internet: the next one tries again
    }
    return true;
  });
}

/// Looks at the fleet while the app is closed and tells the owner what changed.
class Notifier {
  static final Notifier I = Notifier._();
  Notifier._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Notifications are switched on by the owner, never by themselves.
  final on = ValueNotifier<bool>(false);
  final kinds = ValueNotifier<Set<String>>({for (final k in kNoticeKinds) k.$1});

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    on.value = p.getBool('notify') ?? false;
    final l = p.getStringList('notify_kinds');
    // an owner who chose kinds before 3.1 has not been asked about enquiries yet: they are on
    if (l != null) kinds.value = {...l, if (!(p.getBool('notify_leads') ?? false)) 'lead'};
  }

  Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(const InitializationSettings(android: AndroidInitializationSettings('ic_stat_ecosafar')));
    _ready = true;
  }

  /// False when Android's permission was refused.
  Future<bool> setOn(bool v) async {
    if (v) {
      await _init();
      final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (await a?.requestNotificationsPermission() == false) return false;
      await Workmanager().initialize(backgroundCheck);
      await Workmanager().registerPeriodicTask(_task, _task,
          frequency: const Duration(minutes: 15),
          existingWorkPolicy: ExistingWorkPolicy.replace,
          constraints: Constraints(networkType: NetworkType.connected));
    } else {
      await Workmanager().cancelByUniqueName(_task);
    }
    await (await SharedPreferences.getInstance()).setBool('notify', v);
    on.value = v;
    return true;
  }

  Future<void> setKind(String k, bool v) async {
    kinds.value = v ? {...kinds.value, k} : ({...kinds.value}..remove(k));
    final p = await SharedPreferences.getInstance();
    await p.setStringList('notify_kinds', kinds.value.toList());
    await p.setBool('notify_leads', true);
  }

  /// Compares the fleet with the last look. [tell] is false while the owner has the app open.
  Future<void> look(List<Car> cars, int waiting, {int leads = 0, bool tell = true}) async {
    final p = await SharedPreferences.getInstance();
    await p.reload(); // the app and the background check are two programs
    await load();
    if (!on.value) return;
    Map<String, dynamic>? was;
    try {
      was = (jsonDecode(p.getString('notify_state') ?? 'null') as Map?)?.cast<String, dynamic>();
    } catch (_) {
      was = null;
    }
    final now = DateTime.now();
    final list = tell ? notices(was, cars, waiting, now, kinds.value, leads: leads) : const <Notice>[];
    await p.setString('notify_state', jsonEncode(noticeState(cars, waiting, now, leads: leads)));
    if (list.isEmpty) return;
    await _init();
    for (final x in list.take(8)) {
      final urgent = x.kind == 'alarm' || x.kind == 'hot';
      await _plugin.show(
        '${x.kind}${x.car}'.hashCode & 0x7fffffff,
        x.title,
        x.body,
        NotificationDetails(
          android: AndroidNotificationDetails(urgent ? 'urgent' : 'fleet', urgent ? 'Battery alarms' : 'Fleet updates',
              importance: urgent ? Importance.max : Importance.defaultImportance, priority: urgent ? Priority.max : Priority.defaultPriority),
        ),
      );
    }
  }
}
