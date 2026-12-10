import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';

const _axis = TextStyle(fontFamily: kFont, color: C.faint, fontSize: 10.5);

FlTitlesData _titles({required String Function(double) left, String Function(double)? bottom, double? bottomInterval}) =>
    FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 40,
          getTitlesWidget: (v, meta) => Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Text(left(v), style: _axis, textAlign: TextAlign.right),
          ),
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: bottom != null,
          reservedSize: 24,
          interval: bottomInterval,
          getTitlesWidget: (v, meta) =>
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(bottom == null ? '' : bottom(v), style: _axis)),
        ),
      ),
    );

FlGridData get _grid => FlGridData(
      show: true,
      drawVerticalLine: false,
      getDrawingHorizontalLine: (v) => const FlLine(color: C.line, strokeWidth: 0.6),
    );

String _auto(double v) => v.abs() >= 100 ? v.toStringAsFixed(0) : (v.abs() >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1));

Widget barChart(List<double> values, List<String> labels,
    {Color color = C.green, Set<int> highlight = const {}, double height = 180, String Function(double)? left, Color highlightColor = C.warn}) {
  if (values.isEmpty || values.every((v) => v == 0)) {
    return SizedBox(height: 60, child: Center(child: Text('No data yet', style: _axis.copyWith(fontSize: 13))));
  }
  final maxV = values.reduce(math.max);
  final step = math.max(1, (labels.length / 7).ceil());
  return SizedBox(
    height: height,
    child: BarChart(BarChartData(
      maxY: maxV <= 0 ? 1 : maxV * 1.18,
      gridData: _grid,
      borderData: FlBorderData(show: false),
      barTouchData: BarTouchData(
        enabled: true,
        touchTooltipData: BarTouchTooltipData(
          getTooltipColor: (_) => C.card2,
          getTooltipItem: (g, gi, rod, ri) => BarTooltipItem(
              '${labels[g.x]}\n${rod.toY.toStringAsFixed(rod.toY < 10 ? 2 : 0)}',
              const TextStyle(fontFamily: kFont, color: C.text, fontSize: 12)),
        ),
      ),
      titlesData: _titles(
        left: left ?? _auto,
        bottom: (v) {
          final i = v.toInt();
          return (i >= 0 && i < labels.length && i % step == 0) ? labels[i] : '';
        },
      ),
      barGroups: [
        for (var i = 0; i < values.length; i++)
          BarChartGroupData(x: i, barRods: [
            BarChartRodData(
              toY: values[i],
              width: values.length > 20 ? 7 : 14,
              borderRadius: BorderRadius.circular(4),
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: highlight.contains(i) ? [highlightColor.withValues(alpha: 0.6), highlightColor] : [color.withValues(alpha: 0.55), color],
              ),
            ),
          ]),
      ],
    )),
  );
}

Widget lineChart(List<List<FlSpot>> series,
    {List<Color> colors = const [C.green, C.blue],
    double height = 180,
    double? minY,
    double? maxY,
    String Function(double)? bottom,
    double? bottomInterval,
    String Function(double)? left,
    bool dots = false,
    bool fill = true}) {
  if (series.every((s) => s.length < 2)) {
    return SizedBox(height: 60, child: Center(child: Text('Not enough data yet', style: _axis.copyWith(fontSize: 13))));
  }
  return SizedBox(
    height: height,
    child: LineChart(LineChartData(
      minY: minY,
      maxY: maxY,
      gridData: _grid,
      borderData: FlBorderData(show: false),
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipColor: (_) => C.card2,
          getTooltipItems: (spots) => spots
              .map((s) => LineTooltipItem(s.y.toStringAsFixed(s.y.abs() < 10 ? 2 : 1),
                  TextStyle(fontFamily: kFont, color: s.bar.color ?? C.text, fontSize: 12)))
              .toList(),
        ),
      ),
      titlesData: _titles(left: left ?? _auto, bottom: bottom, bottomInterval: bottomInterval),
      lineBarsData: [
        for (var k = 0; k < series.length; k++)
          LineChartBarData(
            spots: series[k],
            isCurved: series[k].length > 3,
            curveSmoothness: 0.15,
            preventCurveOverShooting: true,
            color: colors[k % colors.length],
            barWidth: 2.2,
            dotData: FlDotData(show: dots),
            belowBarData: BarAreaData(
              show: fill && series.length == 1,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [colors[k % colors.length].withValues(alpha: 0.25), colors[k % colors.length].withValues(alpha: 0.0)],
              ),
            ),
          ),
      ],
    )),
  );
}
