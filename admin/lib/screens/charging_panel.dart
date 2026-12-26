import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../analysis.dart';
import '../api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets/kit.dart';
import '../widgets/sections.dart';
import '../widgets/time_chart.dart';

/// Charging sessions with their recorded curve. Sessions the BMS link or the phone cut into pieces
/// are one session here; the time without data stays visible.
class ChargingPanel extends StatefulWidget {
  final String vehicle;
  final int version;

  /// Joined sessions from the server (v7), or the single recordings of an older server.
  final List<Map<String, dynamic>> sessions;
  const ChargingPanel({super.key, required this.vehicle, required this.version, required this.sessions});
  @override
  State<ChargingPanel> createState() => _ChargingPanelState();
}

class _ChargingPanelState extends State<ChargingPanel> {
  Object? selected; // start of the chosen session
  int show = 0; // which measurement
  final Map<String, Future<ChargeCurve>> _curves = {};

  static const _cols = [('Battery %', 1, '%', 0), ('Current', 3, 'A', 1), ('Cells', 5, 'V', 3), ('Temperature', 6, '°C', 1)];

  @override
  Widget build(BuildContext context) {
    final l = widget.sessions;
    if (l.isEmpty) return const EmptyNote(Icons.ev_station_outlined, 'No charging recorded yet.');
    final s = l.firstWhere((x) => x['start'] == selected, orElse: () => l.first);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.version < 7) const NeedServer('The charging curve') else _curve(s),
      const SizedBox(height: 8),
      MoreList(l, (x) => _row(x, x['start'] == s['start']), key: ValueKey(l.length), step: 5),
    ]);
  }

  Widget _curve(Map<String, dynamic> s) {
    final start = n(s['start']) ?? 0, end = n(s['end']) ?? 0;
    // a session that is still running gets a new end with every upload, and so a new curve
    final f = _curves.putIfAbsent('$start-$end', () => Api.I.chargeCurve(widget.vehicle, start, end));
    return FutureBuilder<ChargeCurve>(
      future: f,
      builder: (context, r) {
        if (r.hasError) {
          return Column(children: [
            Hint('${r.error}', color: C.warn, icon: Icons.cloud_off_outlined),
            TextButton(onPressed: () => setState(() => _curves.remove('$start-$end')), child: const Text('Try again')),
          ]);
        }
        if (!r.hasData) return const SizedBox(height: 264, child: Center(child: CircularProgressIndicator()));
        final c = r.data!;
        final (name, col, unit, dec) = _cols[show];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var i = 0; i < _cols.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text(_cols[i].$1), selected: show == i, onSelected: (_) => setState(() => show = i)),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          TimeChart(
            [
              if (col == 5) ...[ChartLine('Highest cell', C.warn, c.lines(5)), ChartLine('Lowest cell', C.blue, c.lines(4))] else
                ChartLine(name, C.blue, c.lines(col)),
            ],
            gaps: c.gaps,
            unit: unit,
            decimals: dec,
            minY: col == 1 ? 0 : null,
            maxY: col == 1 ? 100 : null,
          ),
          if (c.gaps.isNotEmpty)
            Hint('Grey: ${dur(c.missing)} without data'
                '${{for (final g in c.gaps) if (g.why.isNotEmpty) g.why}.isEmpty ? '' : ' (${{for (final g in c.gaps) if (g.why.isNotEmpty) g.why}.join(', ')})'}. '
                'The battery can have kept charging then.'),
        ]);
      },
    );
  }

  Widget _row(Map<String, dynamic> x, bool on) {
    final start = asTime(x['start']), end = asTime(x['end']);
    final parts = n(x['parts']) ?? 1, gap = n(x['gap_ms']) ?? 0;
    final full = x['full'] == true || (n(x['full']) ?? 0) > 0;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => selected = x['start']),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
        decoration: BoxDecoration(color: on ? C.blue.withValues(alpha: 0.12) : null, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(Icons.ev_station, color: full ? C.green : C.teal, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(start == null ? '—' : dateTimeLabel(start), style: tBody),
              Text(
                  [
                    if (start != null && end != null) dur(end.difference(start)),
                    '${x['soc_start'] ?? '—'}→${x['soc_end'] ?? '—'}%',
                    if (full) 'full',
                    if (parts > 1) 'joined from ${f0(parts)} recordings, ${dur(Duration(milliseconds: gap.round()))} missing',
                  ].join(' · '),
                  style: tSmall),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${f1((n(x['wh']) ?? 0) / 1000)} kWh', style: numStyle(16)),
            if (n(x['ah']) != null) Text('${f0(n(x['ah'])!)} Ah', style: tSmall),
          ]),
        ]),
      ),
    );
  }
}

/// Where the car usually charges, worked out from where recorded charging began.
class PlacesPanel extends StatelessWidget {
  final List<Map<String, dynamic>> places;
  final int version;
  const PlacesPanel(this.places, this.version, {super.key});

  @override
  Widget build(BuildContext context) {
    if (version < 7) return const NeedServer('Charging places');
    if (places.isEmpty) return const EmptyNote(Icons.place_outlined, 'No charging place known yet. It needs a charge with GPS on.');
    final total = places.fold<double>(0, (a, p) => a + (n(p['n']) ?? 0));
    return Column(children: [
      for (final p in places.take(6))
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(p == places.first ? Icons.home_outlined : Icons.place_outlined, color: p == places.first ? C.green : C.muted),
          title: Text('${p['label'] ?? ''}'.isEmpty ? '${f3(n(p['lat']) ?? 0)}, ${f3(n(p['lon']) ?? 0)}' : '${p['label']}', style: tBody),
          subtitle: Text(
              [
                '${f0(n(p['n']) ?? 0)} of ${f0(total)} charges',
                if (n(p['kwh']) != null) '${f1(n(p['kwh'])!)} kWh',
                if (asTime(p['last']) != null) 'last ${ago(asTime(p['last']))}',
              ].join(' · '),
              style: tSmall),
          trailing: Icon(Icons.open_in_new, size: 18, color: C.muted),
          onTap: () => launchUrl(Uri.parse('https://maps.google.com/?q=${n(p['lat'])},${n(p['lon'])}'), mode: LaunchMode.externalApplication),
        ),
    ]);
  }
}
