import 'package:flutter/material.dart';
import '../app_state.dart';
import '../bms_service.dart';
import '../jk_protocol.dart';
import '../main.dart' show TopBar;
import '../theme.dart';

class LiveScreen extends StatelessWidget {
  const LiveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    return ListenableBuilder(
      listenable: Listenable.merge([a.bms, a.engine, a.gps]),
      builder: (context, _) {
        final d = a.engine.d;
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          const TopBar('Live'),
          if (!a.bms.live) const _ConnectPanel(),
          if (d != null) ...[
            _rangePanel(a, d),
            Panel(
              child: MetricRow([
                Metric('Voltage', f1(d.voltage), 'V'),
                Metric('Current', f1(d.current), 'A', color: d.current >= 0 ? Brand.green : Brand.blue),
                Metric('Power', f1(d.powerKw), 'kW'),
                Metric('Speed', f0(a.gps.speedKmh), 'km/h'),
              ]),
            ),
            _tripPanel(a),
            _cellsPanel(d),
            _tempPanel(d),
          ],
        ]);
      },
    );
  }

  Widget _rangePanel(AppState a, BmsData d) {
    final e = a.engine;
    return Panel(
      child: Row(children: [
        SizedBox(
          width: 140,
          height: 140,
          child: CustomPaint(
            painter: SocRing(d.soc / 100),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${d.soc}%', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                const Text('Battery', style: TextStyle(color: Brand.muted, fontSize: 11)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Range left', style: TextStyle(color: Brand.muted, fontSize: 12)),
            Text('${f0(e.rangeKm)} km',
                style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: Brand.green)),
            Text(e.rangeBasis, style: const TextStyle(color: Brand.muted, fontSize: 11)),
            const SizedBox(height: 8),
            Text('${f2(e.kmPerAh)} km/Ah · ${f0(e.whPerKm)} Wh/km',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            Text('${f0(e.usableAh)} Ah usable · full = ${f0(e.fullRangeKm)} km',
                style: const TextStyle(color: Brand.muted, fontSize: 12)),
            const SizedBox(height: 6),
            _chip(e.mode),
          ]),
        ),
      ]),
    );
  }

  Widget _chip(String mode) {
    final c = mode == 'Charging' ? Brand.green : (mode == 'Driving' ? Brand.blue : Brand.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withOpacity(0.15), borderRadius: BorderRadius.circular(12)),
      child: Text(mode, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }

  Widget _tripPanel(AppState a) {
    final e = a.engine;
    return Panel(
      title: e.tripActive ? 'Trip in progress' : 'Trip',
      trailing: FilledButton.tonal(
        onPressed: () => e.tripActive ? e.endTrip() : e.startTrip(),
        child: Text(e.tripActive ? 'End trip' : 'Start trip'),
      ),
      child: e.tripActive
          ? MetricRow([
              Metric('Distance', f1(e.tripKm), 'km'),
              Metric('Used', f1(e.tripAh - e.tripRegenAh), 'Ah'),
              Metric('Regen', f2(e.tripRegenWh / 1000), 'kWh', color: Brand.green),
              Metric('Wh/km', e.tripWhPerKm == null ? '—' : f0(e.tripWhPerKm!), ''),
            ])
          : const Text('Trips start automatically when you drive, and end after 3 minutes parked.',
              style: TextStyle(color: Brand.muted, fontSize: 12)),
    );
  }

  Widget _cellsPanel(BmsData d) {
    final bal = d.balanceCurrent.abs() > 0.01;
    final dColor = d.deltaMv > 50 ? Brand.danger : (d.deltaMv > 20 ? Brand.warn : Brand.green);
    return Panel(
      title: '${d.cells.length} cells · Δ ${f0(d.deltaMv)} mV',
      trailing: bal
          ? Text('Balancing ${f2(d.balanceCurrent.abs())} A', style: const TextStyle(color: Brand.warn, fontSize: 11))
          : Text('Spread', style: TextStyle(color: dColor, fontSize: 11)),
      child: GridView.count(
        crossAxisCount: 4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 2.1,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        children: [
          for (var i = 0; i < d.cells.length; i++)
            Container(
              decoration: BoxDecoration(
                color: Brand.bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: i == d.maxIdx ? Brand.green : (i == d.minIdx ? Brand.blue : Brand.line),
                  width: i == d.maxIdx || i == d.minIdx ? 1.5 : 1,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(children: [
                Text('${i + 1}', style: const TextStyle(color: Brand.muted, fontSize: 10)),
                const Spacer(),
                Text(f3(d.cells[i]), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _tempPanel(BmsData d) {
    Metric t(String label, double? v) =>
        Metric(label, v == null ? 'N/A' : f1(v), v == null ? '' : '°C', color: v == null ? Brand.warn : null);
    final missing = d.t1 == null && d.t2 == null;
    return Panel(
      title: 'Temperatures',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        MetricRow([t('Battery T1', d.t1), t('Battery T2', d.t2), t('BMS MOSFET', d.mosTemp)]),
        if (missing)
          const Note('No battery temperature sensor is reading. Check the NTC plug and the sensor switches in the JK app.',
              color: Brand.warn),
      ]),
    );
  }
}

class _ConnectPanel extends StatelessWidget {
  const _ConnectPanel();
  @override
  Widget build(BuildContext context) {
    final bms = AppState.I.bms;
    final busy = bms.state == LinkState.scanning || bms.state == LinkState.connecting;
    return Panel(
      title: 'Connect your BMS',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(bms.status, style: const TextStyle(color: Brand.muted)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: busy ? null : bms.scan,
              icon: busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.bluetooth_searching),
              label: const Text('Scan'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: busy ? null : bms.startDemo,
              icon: const Icon(Icons.play_circle_outline),
              label: const Text('Demo'),
            ),
          ),
        ]),
        for (final r in bms.found)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.battery_charging_full,
                color: r.device.platformName.toUpperCase().contains('JK') ? Brand.green : Brand.muted),
            title: Text(r.device.platformName),
            subtitle: Text('${r.device.remoteId.str}  ·  ${r.rssi} dBm',
                style: const TextStyle(color: Brand.muted, fontSize: 11)),
            onTap: () => bms.connect(r.device),
          ),
      ]),
    );
  }
}
