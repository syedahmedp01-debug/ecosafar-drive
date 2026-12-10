import 'dart:math' as math;

double median(Iterable<double> xs) {
  final s = xs.where((x) => x.isFinite).toList()..sort();
  if (s.isEmpty) return double.nan;
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// Linear-interpolated percentile, p in 0..100.
double percentile(Iterable<double> xs, double p) {
  final s = xs.where((x) => x.isFinite).toList()..sort();
  if (s.isEmpty) return double.nan;
  if (s.length == 1) return s.first;
  final r = (p.clamp(0, 100) / 100) * (s.length - 1);
  final lo = r.floor(), hi = r.ceil();
  return s[lo] + (s[hi] - s[lo]) * (r - lo);
}

double mean(Iterable<double> xs) {
  var n = 0;
  var sum = 0.0;
  for (final x in xs) {
    if (!x.isFinite) continue;
    sum += x;
    n++;
  }
  return n == 0 ? double.nan : sum / n;
}

/// Least-squares line y = a + b*x. Returns (a, b, r2), or null with fewer than 2 points.
({double a, double b, double r2})? linearFit(List<double> xs, List<double> ys) {
  final n = math.min(xs.length, ys.length);
  if (n < 2) return null;
  double mx = 0, my = 0;
  for (var i = 0; i < n; i++) {
    mx += xs[i];
    my += ys[i];
  }
  mx /= n;
  my /= n;
  double sxy = 0, sxx = 0, syy = 0;
  for (var i = 0; i < n; i++) {
    sxy += (xs[i] - mx) * (ys[i] - my);
    sxx += (xs[i] - mx) * (xs[i] - mx);
    syy += (ys[i] - my) * (ys[i] - my);
  }
  if (sxx == 0) return null;
  final b = sxy / sxx;
  final r2 = syy == 0 ? 1.0 : (sxy * sxy) / (sxx * syy);
  return (a: my - b * mx, b: b, r2: r2);
}

/// Great-circle distance in metres (haversine).
double haversineM(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final p1 = lat1 * math.pi / 180, p2 = lat2 * math.pi / 180;
  final dp = (lat2 - lat1) * math.pi / 180, dl = (lon2 - lon1) * math.pi / 180;
  final a = math.sin(dp / 2) * math.sin(dp / 2) + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
  return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// Exponentially weighted value with a half-life measured in the same unit as `weight`.
class Ewma {
  final double halfLife;
  double? value;
  Ewma(this.halfLife, [this.value]);
  void add(double x, double weight) {
    if (!x.isFinite || weight <= 0) return;
    final v = value;
    if (v == null) {
      value = x;
      return;
    }
    final k = 1 - math.pow(0.5, weight / halfLife).toDouble();
    value = v + (x - v) * k;
  }
}

double clampD(double x, double lo, double hi) => x < lo ? lo : (x > hi ? hi : x);
