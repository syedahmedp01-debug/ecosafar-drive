// A QR code as rows of true/false, for the battery passport and the links to the website. Bytes, error
// correction M (15 %), up to version 10 (213 bytes), after ISO/IEC 18004: the same code as on the website
// (web/assets/qr.js), and test/qr_test.dart compares the two.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

const _ecc = [0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26];
const _blocks = [0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5];
const _total = [0, 26, 44, 70, 100, 134, 172, 196, 242, 292, 346];
const _align = [
  <int>[], <int>[], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46], [6, 28, 50],
];

final Uint8List _exp = _powers();
final Uint8List _log = _logs();

Uint8List _powers() {
  final e = Uint8List(512);
  for (var i = 0, x = 1; i < 255; i++) {
    e[i] = e[i + 255] = x;
    x = x & 128 != 0 ? ((x << 1) ^ 0x11d) & 0xff : x << 1;
  }
  return e;
}

Uint8List _logs() {
  final l = Uint8List(256);
  for (var i = 0; i < 255; i++) {
    l[_exp[i]] = i;
  }
  return l;
}

int _mul(int a, int b) => a == 0 || b == 0 ? 0 : _exp[_log[a] + _log[b]];

/// The error-correction bytes (Reed-Solomon) for [data].
List<int> _remainder(List<int> data, int n) {
  var g = [1];
  for (var i = 0; i < n; i++) {
    final q = List.filled(g.length + 1, 0);
    for (var j = 0; j < g.length; j++) {
      q[j] ^= g[j];
      q[j + 1] ^= _mul(g[j], _exp[i]);
    }
    g = q;
  }
  final r = [...data, ...List.filled(n, 0)];
  for (var i = 0; i < data.length; i++) {
    final f = r[i];
    if (f == 0) continue;
    for (var j = 0; j < g.length; j++) {
      r[i + j] ^= _mul(g[j], f);
    }
  }
  return r.sublist(data.length);
}

List<List<bool>> qrCode(String text) {
  final bytes = utf8.encode(text);
  var v = 1;
  while (v <= 10 && bytes.length + 2 + (v > 9 ? 1 : 0) > _total[v] - _ecc[v] * _blocks[v]) {
    v++;
  }
  if (v > 10) throw ArgumentError('too long for this QR code');
  final room = _total[v] - _ecc[v] * _blocks[v], bits = <int>[];
  void put(int x, int n) {
    for (var i = n - 1; i >= 0; i--) {
      bits.add((x >> i) & 1);
    }
  }

  put(4, 4);
  put(bytes.length, v > 9 ? 16 : 8);
  for (final b in bytes) {
    put(b, 8);
  }
  put(0, math.min(4, room * 8 - bits.length));
  while (bits.length % 8 != 0) {
    bits.add(0);
  }
  final data = [for (var i = 0; i < bits.length; i += 8) bits.sublist(i, i + 8).fold(0, (a, b) => a << 1 | b)];
  for (var p = 0xec; data.length < room; p ^= 0xec ^ 0x11) {
    data.add(p);
  }
  final n = _blocks[v], short = room ~/ n, long = room % n;
  final parts = <(List<int>, List<int>)>[];
  for (var i = 0, k = 0; i < n; i++) {
    final len = short + (i >= n - long ? 1 : 0), d = data.sublist(k, k + len);
    k += len;
    parts.add((d, _remainder(d, _ecc[v])));
  }
  final words = <int>[
    for (var i = 0; i <= short; i++)
      for (final p in parts)
        if (i < p.$1.length) p.$1[i],
    for (var i = 0; i < _ecc[v]; i++)
      for (final p in parts) p.$2[i],
  ];

  final s = v * 4 + 17;
  final m = List.generate(s, (_) => List.filled(s, false)), fixed = List.generate(s, (_) => List.filled(s, false));
  void set(int x, int y, bool on) {
    if (x < 0 || y < 0 || x >= s || y >= s) return;
    m[y][x] = on;
    fixed[y][x] = true;
  }

  for (var i = 0; i < s; i++) {
    set(6, i, i.isEven);
    set(i, 6, i.isEven);
  }
  for (final (cx, cy) in [(3, 3), (s - 4, 3), (3, s - 4)]) {
    for (var dy = -4; dy <= 4; dy++) {
      for (var dx = -4; dx <= 4; dx++) {
        final d = math.max(dx.abs(), dy.abs());
        set(cx + dx, cy + dy, d != 2 && d != 4);
      }
    }
  }
  final a = _align[v];
  for (var i = 0; i < a.length; i++) {
    for (var j = 0; j < a.length; j++) {
      if ((i == 0 && j == 0) || (i == 0 && j == a.length - 1) || (i == a.length - 1 && j == 0)) continue;
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          set(a[j] + dx, a[i] + dy, math.max(dx.abs(), dy.abs()) != 1);
        }
      }
    }
  }
  void format(int mask) {
    var r = mask; // level M is 00
    for (var i = 0; i < 10; i++) {
      r = (r << 1) ^ ((r >> 9) * 0x537);
    }
    final b = ((mask << 10) | r) ^ 0x5412;
    bool bit(int i) => (b >> i) & 1 == 1;
    for (var i = 0; i < 6; i++) {
      set(8, i, bit(i));
    }
    set(8, 7, bit(6));
    set(8, 8, bit(7));
    set(7, 8, bit(8));
    for (var i = 9; i < 15; i++) {
      set(14 - i, 8, bit(i));
    }
    for (var i = 0; i < 8; i++) {
      set(s - 1 - i, 8, bit(i));
    }
    for (var i = 8; i < 15; i++) {
      set(8, s - 15 + i, bit(i));
    }
    set(8, s - 8, true);
  }

  format(0);
  if (v >= 7) {
    var r = v;
    for (var i = 0; i < 12; i++) {
      r = (r << 1) ^ ((r >> 11) * 0x1f25);
    }
    final b = (v << 12) | r;
    for (var i = 0; i < 18; i++) {
      final on = (b >> i) & 1 == 1, x = s - 11 + i % 3, y = i ~/ 3;
      set(x, y, on);
      set(y, x, on);
    }
  }
  var k = 0;
  for (var right = s - 1; right >= 1; right -= 2) {
    if (right == 6) right = 5;
    for (var q = 0; q < s; q++) {
      for (var j = 0; j < 2; j++) {
        final x = right - j, y = ((right + 1) & 2) == 0 ? s - 1 - q : q;
        if (!fixed[y][x] && k < words.length * 8) {
          m[y][x] = (words[k >> 3] >> (7 - (k & 7))) & 1 == 1;
          k++;
        }
      }
    }
  }
  bool masked(int i, int x, int y) => switch (i) {
        0 => (x + y) % 2,
        1 => y % 2,
        2 => x % 3,
        3 => (x + y) % 3,
        4 => (x ~/ 3 + y ~/ 2) % 2,
        5 => x * y % 2 + x * y % 3,
        6 => (x * y % 2 + x * y % 3) % 2,
        _ => ((x + y) % 2 + x * y % 3) % 2,
      } == 0;
  void flip(int i) {
    for (var y = 0; y < s; y++) {
      for (var x = 0; x < s; x++) {
        if (!fixed[y][x] && masked(i, x, y)) m[y][x] = !m[y][x];
      }
    }
  }

  int cost() {
    var c = 0, dark = 0;
    void line(bool Function(int) f) {
      var run = 1;
      final h = StringBuffer();
      for (var i = 0; i < s; i++) {
        h.write(f(i) ? 1 : 0);
        if (i > 0 && f(i) == f(i - 1)) {
          run++;
          if (run == 5) {
            c += 3;
          } else if (run > 5) {
            c++;
          }
        } else {
          run = 1;
        }
      }
      final t = h.toString();
      for (var i = t.indexOf('1011101'); i >= 0; i = t.indexOf('1011101', i + 1)) {
        if ('0000'.startsWith(t.substring(math.max(0, i - 4), i)) || '0000'.startsWith(t.substring(i + 7, math.min(s, i + 11)))) c += 40;
      }
    }

    for (var y = 0; y < s; y++) {
      line((i) => m[y][i]);
      line((i) => m[i][y]);
      for (var x = 0; x < s; x++) {
        if (m[y][x]) dark++;
        if (x > 0 && y > 0 && m[y][x] == m[y][x - 1] && m[y][x] == m[y - 1][x] && m[y][x] == m[y - 1][x - 1]) c += 3;
      }
    }
    return c + 10 * ((dark * 20 - s * s * 10).abs() ~/ (s * s));
  }

  var best = 0, low = 1 << 30;
  for (var i = 0; i < 8; i++) {
    flip(i);
    format(i);
    final c = cost();
    if (c < low) {
      low = c;
      best = i;
    }
    flip(i);
  }
  flip(best);
  format(best);
  return m;
}
