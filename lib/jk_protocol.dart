import 'dart:math' as math;
import 'dart:typed_data';

/// JK BMS Bluetooth protocol ("JK02").
///
/// Phone -> BMS: 20-byte command  AA 55 90 EB <cmd> <len> <value x4> <zeros> <checksum>
/// BMS -> Phone: 300-byte frame   55 AA EB 90 <type> ...                    <checksum @299>
///   type 0x01 = settings, 0x02 = live cell data, 0x03 = device info.
///
/// Byte offsets follow the open-source esphome-jk-bms project. Newer boards
/// (32-cell firmware, the "PB"/inverter BMS and recent B2A24S) use the 32S
/// layout; older boards use the 24S layout. "Auto" tries both and keeps the one
/// whose pack voltage matches the sum of the cells.
const int kFrameLen = 300;
const int cmdCellInfo = 0x96;
const int cmdDeviceInfo = 0x97;

enum JkLayout { auto, s32, s24 }

List<int> jkCommand(int address, {int value = 0, int length = 0}) {
  final f = List<int>.filled(20, 0);
  f[0] = 0xAA;
  f[1] = 0x55;
  f[2] = 0x90;
  f[3] = 0xEB;
  f[4] = address & 0xFF;
  f[5] = length & 0xFF;
  f[6] = value & 0xFF;
  f[7] = (value >> 8) & 0xFF;
  f[8] = (value >> 16) & 0xFF;
  f[9] = (value >> 24) & 0xFF;
  var s = 0;
  for (var i = 0; i < 19; i++) {
    s += f[i];
  }
  f[19] = s & 0xFF;
  return f;
}

class BmsData {
  final DateTime t;
  final List<double> cells; // V
  final List<double> leadRes; // ohm (balance-wire resistance measured by the BMS)
  final double voltage; // V
  final double current; // A, + = charging, - = discharging
  final double mosTemp; // C
  final double? t1, t2; // C, null = sensor not connected
  final double balanceCurrent; // A
  final int soc; // %
  final double remainingAh, nominalAh;
  final int cycles, soh;
  final bool chargeOn, dischargeOn, demo;

  BmsData({
    required this.t,
    required this.cells,
    required this.leadRes,
    required this.voltage,
    required this.current,
    required this.mosTemp,
    required this.t1,
    required this.t2,
    required this.balanceCurrent,
    required this.soc,
    required this.remainingAh,
    required this.nominalAh,
    required this.cycles,
    required this.soh,
    required this.chargeOn,
    required this.dischargeOn,
    this.demo = false,
  });

  double get maxCell => cells.reduce(math.max);
  double get minCell => cells.reduce(math.min);
  int get maxIdx => cells.indexOf(maxCell);
  int get minIdx => cells.indexOf(minCell);
  double get deltaMv => (maxCell - minCell) * 1000;
  double get powerKw => voltage * current / 1000;

  /// Highest battery (not MOSFET) temperature, or null if no sensor works.
  double? get battTemp {
    final xs = [if (t1 != null) t1!, if (t2 != null) t2!];
    return xs.isEmpty ? null : xs.reduce(math.max);
  }
}

class JkParser {
  JkLayout layout;
  JkLayout? detected;
  Uint8List? lastFrame;
  String model = '', hwVersion = '', swVersion = '';
  final List<int> _buf = [];

  JkParser(this.layout);

  static bool _isHeader(List<int> b) =>
      b.length >= 4 && b[0] == 0x55 && b[1] == 0xAA && b[2] == 0xEB && b[3] == 0x90;

  /// Feed one Bluetooth notification. Returns live data when a full cell frame decodes.
  BmsData? feed(List<int> chunk) {
    if (_isHeader(chunk)) _buf.clear();
    _buf.addAll(chunk);
    if (_buf.length < kFrameLen) return null;
    if (!_isHeader(_buf)) {
      _buf.clear();
      return null;
    }
    final f = Uint8List.fromList(_buf.sublist(0, kFrameLen));
    _buf.clear();
    var sum = 0;
    for (var i = 0; i < kFrameLen - 1; i++) {
      sum += f[i];
    }
    if ((sum & 0xFF) != f[kFrameLen - 1]) return null;
    lastFrame = f;
    if (f[4] == 0x03) {
      _decodeInfo(f);
      return null;
    }
    if (f[4] != 0x02) return null;

    if (layout == JkLayout.s32) return _decode(f, true);
    if (layout == JkLayout.s24) return _decode(f, false);
    // auto
    if (detected != null) {
      final d = _decode(f, detected == JkLayout.s32);
      if (d != null) return d;
    }
    for (final s32 in [true, false]) {
      final d = _decode(f, s32);
      if (d != null) {
        detected = s32 ? JkLayout.s32 : JkLayout.s24;
        return d;
      }
    }
    return null;
  }

  static int u16(Uint8List f, int i) => f[i] | (f[i + 1] << 8);
  static int i16(Uint8List f, int i) {
    final v = u16(f, i);
    return v >= 0x8000 ? v - 0x10000 : v;
  }

  static int u32(Uint8List f, int i) => f[i] | (f[i + 1] << 8) | (f[i + 2] << 16) | (f[i + 3] << 24);
  static int i32(Uint8List f, int i) {
    final v = u32(f, i);
    return v >= 0x80000000 ? v - 0x100000000 : v;
  }

  static double? _temp(int raw) {
    final x = raw / 10.0;
    return (x <= -39 || x > 150) ? null : x; // -40 = open / no sensor
  }

  BmsData? _decode(Uint8List f, bool s32) {
    final n = s32 ? 32 : 24;
    final ro = s32 ? 16 : 0; // shift of the resistance block
    final o = s32 ? 32 : 0; // shift of everything after it
    final cells = <double>[];
    final res = <double>[];
    for (var i = 0; i < n; i++) {
      final mv = u16(f, 6 + i * 2);
      if (mv > 1000 && mv < 5000) {
        cells.add(mv / 1000.0);
        res.add(u16(f, 64 + ro + i * 2) / 1000.0);
      }
    }
    if (cells.isEmpty) return null;
    final v = u32(f, 118 + o) / 1000.0;
    final sumCells = cells.fold<double>(0, (a, b) => a + b);
    if ((v - sumCells).abs() > sumCells * 0.05) return null; // wrong layout
    return BmsData(
      t: DateTime.now(),
      cells: cells,
      leadRes: res,
      voltage: v,
      current: i32(f, 126 + o) / 1000.0,
      mosTemp: (s32 ? i16(f, 112 + o) : i16(f, 134)) / 10.0,
      t1: _temp(i16(f, 130 + o)),
      t2: _temp(i16(f, 132 + o)),
      balanceCurrent: i16(f, 138 + o) / 1000.0,
      soc: f[141 + o],
      remainingAh: u32(f, 142 + o) / 1000.0,
      nominalAh: u32(f, 146 + o) / 1000.0,
      cycles: u32(f, 150 + o),
      soh: f[158 + o],
      chargeOn: f[166 + o] == 1,
      dischargeOn: f[167 + o] == 1,
    );
  }

  void _decodeInfo(Uint8List f) {
    String ascii(int a, int b) =>
        String.fromCharCodes(f.sublist(a, b).where((c) => c >= 32 && c < 127)).trim();
    model = ascii(6, 22);
    hwVersion = ascii(22, 30);
    swVersion = ascii(30, 38);
  }
}
