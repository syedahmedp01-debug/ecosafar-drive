import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';
import 'bits.dart';
import 'car_art.dart';
import 'sections.dart';

Color carColor(Car c) {
  if (c.alarms.isNotEmpty) return C.danger;
  if (!c.online) return C.faint;
  if (c.charging) return C.green;
  if (c.driving) return C.blue;
  if (c.lowBattery) return C.warn;
  if (c.carOff) return C.muted;
  return C.teal;
}

String carState(Car c) {
  if (!c.online) return c.seen == null ? 'Never seen' : 'Offline · ${ago(c.seen)}';
  if (c.charging) return 'Charging';
  if (c.driving) return 'Driving';
  if (c.mode == 'Car on') return 'Car on';
  if (c.carOff) return 'Car off';
  return 'Parked';
}

IconData carIcon(Car c) {
  if (c.charging) return Icons.ev_station;
  if (c.driving) return Icons.directions_car;
  if (!c.online) return Icons.cloud_off_outlined;
  if (c.carOff) return Icons.power_settings_new;
  return Icons.local_parking;
}

/// One car in the fleet list: its picture, what it does, battery and range.
class CarCard extends StatelessWidget {
  final Car car;
  final LivePos? live;
  final VoidCallback onTap;
  const CarCard(this.car, {super.key, this.live, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = car, p = live;
    final soc = p?.soc ?? c.soc;
    final mode = carMode(c, p);
    final col = p == null ? carColor(c) : (mode == CarMode.charging ? C.green : C.blue);
    final state = p == null ? carState(c) : (p.mode.isEmpty ? 'Car on' : p.mode);
    final bar = soc != null && soc <= 20 ? C.danger : (soc != null && soc <= 35 ? C.warn : C.green);
    return MergeSemantics(
      child: Panel(
        onTap: onTap,
        accent: c.alarms.isNotEmpty ? C.danger : null,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.id, style: tHeader.copyWith(fontSize: 22), overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(c.customer.isEmpty ? c.model : c.customer, style: tSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 10),
                Row(children: [
                  Icon(p != null ? Icons.sensors : carIcon(c), size: 16, color: col),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                        [
                          state,
                          if (p != null && mode == CarMode.driving) '${f0(p.spd ?? 0)} km/h',
                          if (p != null && mode == CarMode.charging && p.kw != null) '${f1(p.kw!.abs())} kW',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tBody.copyWith(color: col, fontWeight: FontWeight.w600)),
                  ),
                ]),
              ]),
            ),
            SizedBox(width: 158, child: CarArt(mode: mode, soc: soc, height: 74, animate: false)),
          ]),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Rolling(soc, suffix: '%', style: numStyle(26, weight: FontWeight.w700)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                  [
                    if (c.realSoc != null) 'really ${f0(c.realSoc!)}%',
                    if (c.rangeKm != null) '${f0(c.rangeKm!)} km range',
                  ].join(' · '),
                  style: tSmall.copyWith(color: c.realSoc != null ? C.warn : C.muted)),
            ),
            if (c.todayKm != null && c.seen != null && dayKey(c.seen!) == dayKey(DateTime.now())) Text('${f1(c.todayKm!)} km today', style: tSmall),
          ]),
          const SizedBox(height: 8),
          Meter((soc ?? 0) / 100, color: bar, height: 6),
          if (c.alarms.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(children: [
              const Icon(Icons.warning_amber_rounded, size: 16, color: C.danger),
              const SizedBox(width: 6),
              Expanded(child: Text(c.alarms, style: tSmall.copyWith(color: C.danger, fontWeight: FontWeight.w600))),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// Call and WhatsApp buttons for a customer.
class ContactButtons extends StatelessWidget {
  final String phone;
  const ContactButtons(this.phone, {super.key});

  static String intl(String p) {
    var d = p.replaceAll(RegExp(r'[^0-9+]'), '');
    if (d.startsWith('+')) return d.substring(1);
    if (d.startsWith('00')) return d.substring(2);
    if (d.startsWith('0')) return '92${d.substring(1)}'; // Pakistan
    return d;
  }

  @override
  Widget build(BuildContext context) {
    if (phone.trim().isEmpty) return const SizedBox();
    return Row(children: [
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () => launchUrl(Uri.parse('tel:${phone.replaceAll(' ', '')}')),
          icon: const Icon(Icons.call_outlined, size: 18),
          label: const Text('Call customer'),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () => launchUrl(Uri.parse('https://wa.me/${intl(phone)}'), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.chat_outlined, size: 18),
          label: const Text('WhatsApp'),
        ),
      ),
    ]);
  }
}

String eventTitle(String type) => switch (type) {
      'alert' => 'Alert',
      'trip_start' => 'Trip started',
      'trip_end' => 'Trip ended',
      'charge_start' => 'Charging started',
      'charge_end' => 'Charging ended',
      'ignition_on' => 'Car switched on',
      'ignition_off' => 'Car switched off',
      'bms_connected' => 'BMS connected',
      'bms_disconnected' => 'BMS disconnected',
      'bms_setting' => 'BMS setting changed',
      'app_start' => 'App started',
      'app_crash' => 'App crashed',
      'app_error' => 'App error',
      'app_stopped' => 'App stopped by the phone',
      'phone_setup' => 'Phone settings',
      'gps_problem' => 'Location problem',
      'remote_command' => 'Remote command',
      'car_off' => 'Car off (BMS off)',
      _ => type.replaceAll('_', ' '),
    };

IconData eventIcon(String type) => switch (type) {
      'alert' => Icons.warning_amber_rounded,
      'trip_start' || 'trip_end' => Icons.route,
      'charge_start' || 'charge_end' => Icons.ev_station,
      'ignition_on' || 'ignition_off' || 'car_off' => Icons.power_settings_new,
      'bms_connected' || 'bms_disconnected' => Icons.bluetooth,
      'bms_setting' => Icons.tune,
      'app_crash' || 'app_error' => Icons.bug_report_outlined,
      'app_stopped' => Icons.do_not_disturb_on_outlined,
      'phone_setup' => Icons.phone_android,
      'gps_problem' => Icons.location_off_outlined,
      'remote_command' => Icons.settings_remote_outlined,
      _ => Icons.info_outline,
    };

Color eventColor(String type) => switch (type) {
      'alert' || 'app_crash' => C.danger,
      'app_error' || 'bms_disconnected' || 'bms_setting' || 'app_stopped' || 'gps_problem' || 'phone_setup' => C.warn,
      'remote_command' => C.blue,
      'charge_start' || 'charge_end' => C.green,
      'trip_start' || 'trip_end' => C.blue,
      _ => C.muted,
    };

/// One event row (alerts list, vehicle history).
class EventTile extends StatelessWidget {
  final Map<String, dynamic> e;
  final bool showVehicle;
  final VoidCallback? onTap;
  const EventTile(this.e, {super.key, this.showVehicle = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final type = '${e['type'] ?? ''}';
    final t = n(e['t']);
    final when = t == null ? '' : dateTimeLabel(DateTime.fromMillisecondsSinceEpoch(t.toInt()));
    final lat = n(e['lat']), lon = n(e['lon']);
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(eventIcon(type), color: eventColor(type), size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(showVehicle ? '${e['vehicle']} · ${eventTitle(type)}' : eventTitle(type), style: tBody),
                if ('${e['detail'] ?? ''}'.isNotEmpty) Text('${e['detail']}', style: tSmall),
                Text(when, style: tSmall.copyWith(color: C.faint)),
              ]),
            ),
            if (lat != null && lon != null)
              IconButton(
                tooltip: 'Open in Google Maps',
                icon: Icon(Icons.place_outlined, color: C.muted, size: 20),
                onPressed: () => launchUrl(Uri.parse('https://maps.google.com/?q=$lat,$lon'), mode: LaunchMode.externalApplication),
              ),
          ]),
        ),
      ),
    );
  }
}
