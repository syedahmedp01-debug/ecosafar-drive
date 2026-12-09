import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'theme.dart';

const _axis = TextStyle(color: Brand.muted, fontSize: 10);

FlTitlesData _titles({
  required String Function(double) left,
  String Function(double)? bottom,
  double bottomInterval = 1,
}) =>
    FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 38,
          getTitlesWidget: (v, meta) => Text(left(v), style: _axis),
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: bottom != null,
          reservedSize: 22,
          interval: bottomInterval,
          getTitlesWidget: (v, meta) =>
              Padding(padding: const EdgeInsets.only(top: 4), child: Text(bottom == null ? '' : bottom(v), style: _axis)),
        ),
      ),
    );

FlGridData get _grid => FlGridData(
      show: true,
      drawVerticalLine: false,
      getDrawingHorizontalLine: (v) => const FlLine(color: Brand.line, strokeWidth: 0.6),
    );

/// Simple bar chart. [highlight] colours bars that need attention.
Widget bars(List<double> values, List<String> labels,
    {Color color = Brand.green, Set<int> highlight = const {}, double height = 170, String Function(double)? left}) {
  if (values.isEmpty) return const SizedBox(height: 40, child: Center(child: Text('No data yet')));
  final maxV = values.reduce(math.max);
  final step = math.max(1, (labels.length / 7).ceil());
  return SizedBox(
    height: height,
    child: BarChart(BarChartData(
      maxY: maxV <= 0 ? 1 : maxV * 1.15,
      gridData: _grid,
      borderData: FlBorderData(show: false),
      titlesData: _titles(
        left: left ?? ((v) => v.toStringAsFixed(v < 10 ? 1 : 0)),
        bottom: (v) {
          final i = v.toInt();
          return (i >= 0 && i < labels.length && i % step == 0) ? labels[i] : '';
        },
      ),
      barTouchData: BarTouchData(enabled: true),
      barGroups: [
        for (var i = 0; i < values.length; i++)
          BarChartGroupData(x: i, barRods: [
            BarChartRodData(
              toY: values[i],
              width: values.length > 20 ? 6 : 12,
              color: highlight.contains(i) ? Brand.warn : color,
              borderRadius: BorderRadius.circular(3),
            ),
          ]),
      ],
    )),
  );
}

/// Line chart with one or more series. Series are lists of (x, y) points.
Widget lines(List<List<FlSpot>> series,
    {List<Color> colors = const [Brand.green, Brand.blue],
    double height = 170,
    double? minY,
    double? maxY,
    String Function(double)? bottom,
    double bottomInterval = 1,
    String Function(double)? left,
    bool dots = false}) {
  if (series.every((s) => s.isEmpty)) return const SizedBox(height: 40, child: Center(child: Text('No data yet')));
  return SizedBox(
    height: height,
    child: LineChart(LineChartData(
      minY: minY,
      maxY: maxY,
      gridData: _grid,
      borderData: FlBorderData(show: false),
      titlesData: _titles(
        left: left ?? ((v) => v.toStringAsFixed(v.abs() < 10 ? 1 : 0)),
        bottom: bottom,
        bottomInterval: bottomInterval,
      ),
      lineBarsData: [
        for (var k = 0; k < series.length; k++)
          LineChartBarData(
            spots: series[k],
            isCurved: false,
            color: colors[k % colors.length],
            barWidth: 2,
            dotData: FlDotData(show: dots),
          ),
      ],
    )),
  );
}
