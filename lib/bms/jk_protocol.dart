import 'dart:math' as math;
import 'dart:typed_data';

/// JK BMS Bluetooth protocol (JK02, 24S and 32S frame layouts).
///
/// Phone -> BMS : 20-byte command  AA 55 90 EB <reg> <len> <value LE x4> 0.. <sum>
/// BMS -> Phone : 300-byte frame   55 AA EB 90 <type> <counter> ...      <sum @299>
///                type 0x01 settings, 0x02 live cell data, 0x03 device info.
/// The BMS also sends "AT\r\n" filler and 20-byte acknowledgements (register
/// 0xC8) inside the same notifications, so frames are found by searching for
/// the preamble anywhere in a notification.
///
/// Offsets and register numbers follow the open-source esphome-jk-bms project
/// and are checked against real captured frames in test/jk_protocol_test.dart.
const int kFrameSize = 300;
const int kCmdCellInfo = 0x96;
const int kCmdDeviceInfo = 0x97;
const int kAckRegister = 0xC8;
const List<int> kRespHeader = [0x55, 0xAA, 0xEB, 0x90];
const List<int> kCmdHeader = [0xAA, 0x55, 0x90, 0xEB];

enum JkLayout { auto, s32, s24 }

const List<String> kJkAlarms = [
  'Balance-wire resistance too high', // 0
  'MOSFET over-temperature', // 1
  'Cell count does not match settings', // 2
  '', // 3 current sensor anomaly (reported constantly, hidden)
  'Battery fully charged', // 4
  'Pack over-voltage', // 5
  'Charge over-current', // 6
  'Charge short circuit', // 7
  'Charge over-temperature', // 8
  'Charge under-temperature', // 9
  'Coprocessor communication error', // 10
  'Cell under-voltage', // 11
  'Pack under-voltage', // 12
  'Discharge over-current', // 13
  'Discharge short circuit', // 14
  'Discharge over-temperature', // 15
  'Charge MOSFET fault', // 16
  'Discharge MOSFET fault', // 17
  'GPS disconnected', // 18
  'Password change due', // 19
  'Discharge switch-on failed', // 20
  'Battery over-temperature', // 21
  'Temperature sensor fault', // 22
  'Parallel module fault', // 23
  'Short-circuit release failed', // 24
  'Discharge over-current level 2', // 25
  'Discharge over-current level 3', // 26
  'Discharge under-temperature', // 27
  'GPS remote lock', // 28
  '', '', '',
];

/// Alarms that only inform (no protection tripped).
const Set<int> kInfoAlarmBits = {4, 18, 19};

int _sum(List<int> b, int from, int count) {
  var s = 0;
  for (var i = from; i < from + count; i++) {
    s += b[i];
  }
  return s & 0xFF;
}

List<int> jkCommand(int register, {int value = 0, int length = 0}) {
  final f = List<int>.filled(20, 0);
  f.setRange(0, 4, kCmdHeader);
  f[4] = register & 0xFF;
  f[5] = length & 0xFF;
  f[6] = value & 0xFF;
  f[7] = (value >> 8) & 0xFF;
  f[8] = (value >> 16) & 0xFF;
  f[9] = (value >> 24) & 0xFF;
  f[19] = _sum(f, 0, 19);
  return f;
}

int _find(List<int> d, List<int> pat, int from) {
  for (var i = math.max(0, from); i + pat.length <= d.length; i++) {
    var ok = true;
    for (var j = 0; j < pat.length; j++) {
      if (d[i + j] != pat[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return i;
  }
  return -1;
}

/// Rebuilds 300-byte frames from Bluetooth notifications.
class JkAssembler {
  final void Function(Uint8List frame) onFrame;
  final void Function(int status)? onAck;
  final List<int> _buf = [];
  int frames = 0, badCrc = 0;

  JkAssembler({required this.onFrame, this.onAck});

  void reset() => _buf.clear();

  void feed(List<int> data) {
    if (data.isEmpty) return;
    for (var i = _find(data, kCmdHeader, 0); i >= 0 && data.length - i >= 20; i = _find(data, kCmdHeader, i + 1)) {
      if (data[i + 4] == kAckRegister && data[i + 5] == 1 && _sum(data, i, 19) == data[i + 19]) {
        onAck?.call(data[i + 6]);
      }
    }
    final p = _find(data, kRespHeader, 0);
    if (p != 0 && _buf.isNotEmpty) {
      _buf.addAll(data.sublist(0, p < 0 ? data.length : p));
      _decode();
    }
    if (p < 0) return;
    _buf
      ..clear()
      ..addAll(data.sublist(p));
    _decode();
  }

  void _decode() {
    if (_buf.length < kFrameSize) return;
    final f = Uint8List.fromList(_buf.sublist(0, kFrameSize));
    _buf.clear();
    if (_sum(f, 0, kFrameSize - 1) != f[kFrameSize - 1]) {
      badCrc++;
      return;
    }
    frames++;
    onFrame(f);
  }
}

int u16(List<int> f, int i) => f[i] | (f[i + 1] << 8);
int i16(List<int> f, int i) {
  final v = u16(f, i);
  return v >= 0x8000 ? v - 0x10000 : v;
}

int u32(List<int> f, int i) => f[i] | (f[i + 1] << 8) | (f[i + 2] << 16) | (f[i + 3] << 24);
int i32(List<int> f, int i) {
  final v = u32(f, i);
  return v >= 0x80000000 ? v - 0x100000000 : v;
}

int i8(int b) => b >= 0x80 ? b - 0x100 : b;

String _ascii(List<int> f, int a, int b) {
  final out = <int>[];
  for (var i = a; i < b && i < f.length; i++) {
    if (f[i] == 0) break;
    if (f[i] >= 32 && f[i] < 127) out.add(f[i]);
  }
  return String.fromCharCodes(out).trim();
}

class JkDeviceInfo {
  final String model, hardware, software, name, serial, mfgDate;
  final int uptimeS, powerOnCount;

  JkDeviceInfo({
    required this.model,
    required this.hardware,
    required this.software,
    required this.name,
    required this.serial,
    required this.mfgDate,
    required this.uptimeS,
    required this.powerOnCount,
  });

  int get swMajor {
    final m = RegExp(r'^\s*(\d+)').firstMatch(software);
    return m == null ? 0 : int.parse(m.group(1)!);
  }

  /// Firmware 11 and newer uses the 32-cell frame layout.
  JkLayout get layout => swMajor >= 11 ? JkLayout.s32 : JkLayout.s24;

  static JkDeviceInfo parse(List<int> f) => JkDeviceInfo(
        model: _ascii(f, 6, 22),
        hardware: _ascii(f, 22, 30),
        software: _ascii(f, 30, 38),
        uptimeS: u32(f, 38),
        powerOnCount: u32(f, 42),
        name: _ascii(f, 46, 62),
        mfgDate: _ascii(f, 78, 86),
        serial: _ascii(f, 86, 97),
      );
}

/// One live reading of the pack.
class BmsData {
  final DateTime t;
  final JkLayout layout;
  final List<double> cells; // V
  final List<double> wireRes; // ohm, balance-lead resistance measured by the BMS
  final double voltage, current, mosTemp, balanceCurrent, remainingAh, nominalAh, cycleAh;
  final List<double?> temps; // battery sensors T1..T5, null = not connected
  final int soc, soh, cycles, balancing, alarms, runtimeS, wireWarnings;
  final bool chargeOn, dischargeOn, precharging, heating;
  final bool demo;

  BmsData({
    required this.t,
    required this.layout,
    required this.cells,
    required this.wireRes,
    required this.voltage,
    required this.current,
    required this.mosTemp,
    required this.balanceCurrent,
    required this.remainingAh,
    required this.nominalAh,
    required this.cycleAh,
    required this.temps,
    required this.soc,
    required this.soh,
    required this.cycles,
    required this.balancing,
    required this.alarms,
    required this.runtimeS,
    required this.wireWarnings,
    required this.chargeOn,
    required this.dischargeOn,
    required this.precharging,
    required this.heating,
    this.demo = false,
  });

  /// A reading as uploaded by EcoSafar Drive (Engine.batterySnapshot), e.g. to show the pack of a
  /// car that is not connected to this phone. Null when it has no cells.
  static BmsData? fromSnapshot(Map<String, dynamic> m) {
    double n(Object? v, [double d = 0]) => v is num ? v.toDouble() : d;
    int i(Object? v) => v is num ? v.toInt() : 0;
    final cells = [for (final v in (m['cells'] is List ? m['cells'] as List : const [])) n(v)];
    if (cells.isEmpty) return null;
    final layout = '${m['layout'] ?? ''}' == 's24' ? JkLayout.s24 : JkLayout.s32;
    return BmsData(
      t: DateTime.fromMillisecondsSinceEpoch(i(m['t']) > 0 ? i(m['t']) : DateTime.now().millisecondsSinceEpoch),
      layout: layout,
      cells: cells,
      wireRes: [for (final v in (m['res'] is List ? m['res'] as List : const [])) n(v)],
      voltage: n(m['v']),
      current: n(m['i']),
      mosTemp: n(m['mos']),
      balanceCurrent: n(m['bal_a']),
      remainingAh: n(m['remain_ah']),
      nominalAh: n(m['nominal_ah']),
      cycleAh: n(m['cycle_ah']),
      temps: [for (final v in (m['temps'] is List ? m['temps'] as List : const [])) v is num ? v.toDouble() : null],
      soc: i(m['soc']),
      soh: i(m['soh']),
      cycles: i(m['cycles']),
      balancing: m['bal'] is bool ? ((m['bal'] as bool) ? 1 : 0) : i(m['bal']),
      alarms: i(m['alarm_bits']),
      runtimeS: i(m['runtime_s']),
      wireWarnings: i(m['wire_warn']),
      chargeOn: m['chg'] != false,
      dischargeOn: m['dsg'] != false,
      precharging: m['prechg'] == true,
      heating: m['heat'] == true,
    );
  }

  double get maxCell => cells.reduce(math.max);
  double get minCell => cells.reduce(math.min);
  int get maxIdx => cells.indexOf(maxCell);
  int get minIdx => cells.indexOf(minCell);
  double get avgCell => cells.reduce((a, b) => a + b) / cells.length;
  double get deltaMv => (maxCell - minCell) * 1000;
  double get powerKw => voltage * current / 1000;
  bool get charging => current > 0.5;
  bool get discharging => current < -0.5;

  /// Battery temperature: the highest of the battery sensors T1 and T2 (never the MOSFET, which
  /// is the BMS's own temperature and runs warmer). Some firmware reports extra internal sensors
  /// as T3-T5; they are used only when neither T1 nor T2 is plugged in. Null if no sensor reads.
  double? get battTemp {
    double? hi(Iterable<double?> xs) {
      double? m;
      for (final x in xs) {
        if (x != null && (m == null || x > m)) m = x;
      }
      return m;
    }

    return hi(temps.take(2)) ?? hi(temps.skip(2));
  }

  bool get noTempSensor => battTemp == null;

  List<int> get alarmBits => [
        for (var b = 0; b < 32; b++)
          if ((alarms >> b) & 1 == 1 && kJkAlarms[b].isNotEmpty) b
      ];

  List<String> get alarmNames => alarmBits.map((b) => kJkAlarms[b]).toList();
  bool get hasFault => alarmBits.any((b) => !kInfoAlarmBits.contains(b));
}

double? _temp(int raw) {
  if (raw == -2000 || raw <= -400 || raw > 1500) return null; // -200.0 / -40.0 = sensor missing
  return raw / 10.0;
}

/// Decodes a 0x02 frame with the given layout. Returns null if the numbers
/// don't add up (wrong layout), so callers can try the other one.
BmsData? decodeCellInfo(List<int> f, JkLayout layout, {int? cellCount}) {
  if (f.length < kFrameSize || f[4] != 0x02 || layout == JkLayout.auto) return null;
  final s32 = layout == JkLayout.s32;
  final n = s32 ? 32 : 24;
  final ro = s32 ? 16 : 0; // shift of the block after the cell voltages
  final o = s32 ? 32 : 0; // shift of everything after the resistances
  final mask = u32(f, 54 + ro);
  final cells = <double>[];
  final res = <double>[];
  for (var i = 0; i < n; i++) {
    if (cellCount != null && cellCount > 0 && i >= cellCount) break;
    final enabled = mask == 0 || ((mask >> i) & 1) == 1;
    final mv = u16(f, 6 + i * 2);
    if (!enabled || mv < 500 || mv > 5000) continue;
    cells.add(mv / 1000.0);
    res.add(u16(f, 64 + ro + i * 2) / 1000.0);
  }
  if (cells.isEmpty) return null;
  final v = u32(f, 118 + o) / 1000.0;
  final sum = cells.reduce((a, b) => a + b);
  if (v <= 0 || (v - sum).abs() > sum * 0.03 + 0.2) return null;
  return BmsData(
    t: DateTime.now(),
    layout: layout,
    cells: cells,
    wireRes: res,
    voltage: v,
    current: i32(f, 126 + o) / 1000.0,
    mosTemp: (s32 ? i16(f, 112 + o) : i16(f, 134)) / 10.0,
    temps: [
      _temp(i16(f, 130 + o)),
      _temp(i16(f, 132 + o)),
      if (s32) _temp(i16(f, 226 + o)),
      if (s32) _temp(i16(f, 224 + o)),
      if (s32) _temp(i16(f, 222 + o)),
    ],
    alarms: s32 ? u32(f, 134 + o) : u16(f, 136),
    balanceCurrent: i16(f, 138 + o) / 1000.0,
    balancing: f[140 + o],
    soc: f[141 + o],
    remainingAh: u32(f, 142 + o) / 1000.0,
    nominalAh: u32(f, 146 + o) / 1000.0,
    cycles: u32(f, 150 + o),
    cycleAh: u32(f, 154 + o) / 1000.0,
    soh: f[158 + o],
    precharging: f[159 + o] == 1,
    runtimeS: u32(f, 162 + o),
    chargeOn: f[166 + o] == 1,
    dischargeOn: f[167 + o] == 1,
    heating: f[183 + o] == 1,
    wireWarnings: u32(f, 114 + o),
  );
}

// ---------------------------------------------------------------------------
// Settings (frame type 0x01) and writable parameters
// ---------------------------------------------------------------------------

class JkParam {
  final String key, label, unit, group, help;
  final int offset; // byte offset in the settings frame
  final int size; // 4 = int32 LE, 1 = int8
  final double scale; // raw = value * scale
  final int reg24, reg32; // write register per layout, 0 = not available
  final int writeLen;
  final double min, max;
  final int decimals;
  final bool readOnly;
  final bool only32;

  const JkParam(this.key, this.label, this.group, this.offset, this.scale, this.reg24, this.reg32,
      {this.unit = 'V',
      this.size = 4,
      this.writeLen = 4,
      required this.min,
      required this.max,
      this.decimals = 3,
      this.help = '',
      this.readOnly = false,
      this.only32 = false});

  int reg(JkLayout l) => l == JkLayout.s32 ? reg32 : reg24;
}

/// Ranges are deliberately tighter than what the BMS accepts: this app is for LiFePO4 EV packs.
const List<JkParam> kJkParams = [
  // Voltage protection
  JkParam('ovp', 'Cell OVP', 'Voltage protection', 18, 1000, 0x04, 0x04,
      min: 3.40, max: 3.65, help: 'Charging stops if any cell goes above this.'),
  JkParam('ovpr', 'Cell OVPR', 'Voltage protection', 22, 1000, 0x05, 0x05,
      min: 3.30, max: 3.60, help: 'Charging is allowed again below this. Must be lower than OVP.'),
  JkParam('soc100', 'SOC-100% voltage', 'Voltage protection', 30, 1000, 0, 0x07,
      min: 3.30, max: 3.60, only32: true, help: 'SOC is reset to 100% at this cell voltage.'),
  JkParam('rcv', 'Cell RCV', 'Voltage protection', 38, 1000, 0, 0x09,
      min: 3.30, max: 3.65, only32: true, help: 'Charge voltage requested from a connected inverter.'),
  JkParam('rfv', 'Cell RFV', 'Voltage protection', 42, 1000, 0, 0x0A,
      min: 3.30, max: 3.50, only32: true, help: 'Float voltage requested from a connected inverter.'),
  JkParam('uvpr', 'Cell UVPR', 'Voltage protection', 14, 1000, 0x03, 0x03,
      min: 2.80, max: 3.30, help: 'Discharge is allowed again above this. Must be higher than UVP.'),
  JkParam('soc0', 'SOC-0% voltage', 'Voltage protection', 34, 1000, 0, 0x08,
      min: 2.60, max: 3.20, only32: true, help: 'SOC is reset to 0% here. Keep it above UVP.'),
  JkParam('uvp', 'Cell UVP', 'Voltage protection', 10, 1000, 0x02, 0x02,
      min: 2.50, max: 3.20, help: 'Discharge stops if any cell drops below this.'),
  JkParam('pwroff', 'Power-off voltage', 'Voltage protection', 46, 1000, 0x0B, 0x0B,
      min: 2.40, max: 3.00, help: 'The BMS switches itself off below this. Keep it below UVP.'),
  JkParam('sleepv', 'Smart-sleep voltage', 'Voltage protection', 6, 1000, 0, 0x01,
      min: 2.50, max: 3.40, only32: true),
  // Balancer
  JkParam('balstart', 'Start balance voltage', 'Balancer', 138, 1000, 0x26, 0x22,
      min: 3.00, max: 3.50, help: 'Balancing only runs above this cell voltage. 3.40 V is good for LiFePO4.'),
  JkParam('baltrig', 'Balance trigger Δ', 'Balancer', 26, 1000, 0x06, 0x06,
      min: 0.003, max: 0.100, help: 'Balancing starts when cells differ by more than this.'),
  JkParam('balmax', 'Max balance current', 'Balancer', 78, 1000, 0x13, 0x13,
      unit: 'A', min: 0.1, max: 10.0, decimals: 1),
  // Current protection
  JkParam('maxchg', 'Max charge current', 'Current protection', 50, 1000, 0x0C, 0x0C,
      unit: 'A', min: 1, max: 600, decimals: 1, help: 'For 305 Ah cells, 150 A (0.5C) or less.'),
  JkParam('chgdly', 'Charge OCP delay', 'Current protection', 54, 1, 0x0D, 0x0D,
      unit: 's', min: 1, max: 600, decimals: 0),
  JkParam('chgocpr', 'Charge OCP recovery', 'Current protection', 58, 1, 0x0E, 0x0E,
      unit: 's', min: 1, max: 600, decimals: 0),
  JkParam('maxdsg', 'Max discharge current', 'Current protection', 62, 1000, 0x0F, 0x0F,
      unit: 'A', min: 1, max: 600, decimals: 1),
  JkParam('dsgdly', 'Discharge OCP delay', 'Current protection', 66, 1, 0x10, 0x10,
      unit: 's', min: 1, max: 600, decimals: 0, help: '30 to 60 s is enough. Long delays heat cables.'),
  JkParam('dsgocpr', 'Discharge OCP recovery', 'Current protection', 70, 1, 0x11, 0x11,
      unit: 's', min: 1, max: 600, decimals: 0),
  JkParam('scpdly', 'Short-circuit delay', 'Current protection', 134, 1, 0x25, 0x21,
      unit: 'µs', min: 1, max: 1500, decimals: 0, readOnly: true, help: 'Factory value. Not editable here.'),
  JkParam('scpr', 'Short-circuit recovery', 'Current protection', 74, 1, 0x12, 0x12,
      unit: 's', min: 1, max: 600, decimals: 0),
  // Temperature protection
  JkParam('chgotp', 'Charge OTP', 'Temperature protection', 82, 10, 0x14, 0x14,
      unit: '°C', min: 30, max: 80, decimals: 1, help: '50 °C keeps the cells healthy.'),
  JkParam('chgotpr', 'Charge OTPR', 'Temperature protection', 86, 10, 0x15, 0x15,
      unit: '°C', min: 25, max: 75, decimals: 1),
  JkParam('chgutp', 'Charge UTP', 'Temperature protection', 98, 10, 0x18, 0x18,
      unit: '°C', min: -20, max: 15, decimals: 1, help: 'Never charge LiFePO4 below 0 °C. 2 °C is safe.'),
  JkParam('chgutpr', 'Charge UTPR', 'Temperature protection', 102, 10, 0x19, 0x19,
      unit: '°C', min: -15, max: 20, decimals: 1),
  JkParam('dsgotp', 'Discharge OTP', 'Temperature protection', 90, 10, 0x16, 0x16,
      unit: '°C', min: 40, max: 80, decimals: 1),
  JkParam('dsgotpr', 'Discharge OTPR', 'Temperature protection', 94, 10, 0x17, 0x17,
      unit: '°C', min: 35, max: 75, decimals: 1),
  JkParam('dsgutp', 'Discharge UTP', 'Temperature protection', 296, 1, 0, 0x3A,
      unit: '°C', size: 1, writeLen: 1, min: -40, max: 10, decimals: 0, only32: true),
  JkParam('dsgutpr', 'Discharge UTPR', 'Temperature protection', 297, 1, 0, 0x3B,
      unit: '°C', size: 1, writeLen: 1, min: -35, max: 15, decimals: 0, only32: true),
  JkParam('mosotp', 'MOSFET OTP', 'Temperature protection', 106, 10, 0x1A, 0x1A,
      unit: '°C', min: 50, max: 110, decimals: 1),
  JkParam('mosotpr', 'MOSFET OTPR', 'Temperature protection', 110, 10, 0x1B, 0x1B,
      unit: '°C', min: 45, max: 100, decimals: 1),
  // Capacity
  JkParam('capacity', 'Battery capacity', 'Battery', 130, 1000, 0x20, 0x20,
      unit: 'Ah', min: 10, max: 2000, decimals: 1, help: 'Used by the BMS for SOC. 305 for AESC 305 Ah cells.'),
];

class JkSwitch {
  final String key, label, help;
  final int offset, bit; // bit == 0: whole byte is the flag
  final int reg24, reg32;
  final bool only32;
  const JkSwitch(this.key, this.label, this.offset, this.bit, this.reg24, this.reg32, {this.help = '', this.only32 = false});
  int reg(JkLayout l) => l == JkLayout.s32 ? reg32 : reg24;
}

const List<JkSwitch> kJkSwitches = [
  JkSwitch('charge', 'Charge MOSFET', 118, 0, 0x1D, 0x1D, help: 'Off = the battery cannot be charged.'),
  JkSwitch('discharge', 'Discharge MOSFET', 122, 0, 0x1E, 0x1E, help: 'Off = the car gets no power.'),
  JkSwitch('balancer', 'Balancer', 126, 0, 0x1F, 0x1F),
  JkSwitch('notemp', 'Disable battery temperature', 282, 0x02, 0, 0x28,
      only32: true, help: 'Only for a broken sensor, and only for a short time.'),
  JkSwitch('ocp2', 'Discharge OCP 2', 283, 0x10, 0, 0x33, only32: true),
  JkSwitch('float', 'Charging float mode', 283, 0x02, 0, 0x30, only32: true),
  JkSwitch('sleep', 'Smart sleep', 282, 0x40, 0, 0x2D, only32: true, help: 'Keep off for EV use.'),
  JkSwitch('display', 'Display always on', 282, 0x10, 0, 0x2B, only32: true),
  JkSwitch('alarmint', 'Intermittent alarm', 283, 0x08, 0, 0x32, only32: true),
  JkSwitch('heating', 'Heating', 282, 0x01, 0, 0x27, only32: true),
];

class JkSettings {
  final Map<String, double> values;
  final Map<String, bool> switches;
  final int cellCount;
  final DateTime t;
  JkSettings(this.values, this.switches, this.cellCount, this.t);

  static JkSettings parse(List<int> f, JkLayout layout) {
    final s32 = layout == JkLayout.s32;
    final v = <String, double>{};
    for (final p in kJkParams) {
      if (p.only32 && !s32) continue;
      final raw = p.size == 1 ? i8(f[p.offset]) : i32(f, p.offset);
      v[p.key] = raw / p.scale;
    }
    final sw = <String, bool>{};
    for (final s in kJkSwitches) {
      if (s.only32 && !s32) continue;
      sw[s.key] = s.bit == 0 ? f[s.offset] != 0 : (f[s.offset] & s.bit) != 0;
    }
    return JkSettings(v, sw, u32(f, 114), DateTime.now());
  }
}

/// Checks a new value against the related settings, the same way the BMS does.
/// Only pairs that involve the edited parameter are checked.
String? validateParam(JkParam p, double x, Map<String, double> cur) {
  if (x.isNaN) return 'Enter a number';
  if (x < p.min - 1e-9 || x > p.max + 1e-9) {
    return 'Allowed range ${p.min.toStringAsFixed(p.decimals)} to ${p.max.toStringAsFixed(p.decimals)} ${p.unit}';
  }
  final m = {...cur, p.key: x};
  String? pair(String a, String b, bool Function(double a, double b) ok, String msg) {
    if (a != p.key && b != p.key) return null;
    final va = m[a], vb = m[b];
    if (va == null || vb == null) return null;
    return ok(va, vb) ? null : msg;
  }

  return pair('ovpr', 'ovp', (a, b) => a < b, 'OVPR must be lower than OVP') ??
      pair('soc100', 'ovp', (a, b) => a <= b, 'SOC-100% must not be above OVP') ??
      pair('rcv', 'ovp', (a, b) => a <= b, 'RCV must not be above OVP') ??
      pair('uvp', 'uvpr', (a, b) => a < b, 'UVPR must be higher than UVP') ??
      pair('uvp', 'soc0', (a, b) => a < b, 'SOC-0% must be higher than UVP') ??
      pair('pwroff', 'uvp', (a, b) => a < b, 'Power-off voltage must be lower than UVP') ??
      pair('uvp', 'ovp', (a, b) => a < b, 'UVP must be lower than OVP') ??
      pair('chgotpr', 'chgotp', (a, b) => a < b, 'Charge OTPR must be lower than OTP') ??
      pair('dsgotpr', 'dsgotp', (a, b) => a < b, 'Discharge OTPR must be lower than OTP') ??
      pair('mosotpr', 'mosotp', (a, b) => a < b, 'MOSFET OTPR must be lower than OTP') ??
      pair('chgutp', 'chgutpr', (a, b) => a < b, 'Charge UTPR must be higher than UTP') ??
      pair('dsgutp', 'dsgutpr', (a, b) => a < b, 'Discharge UTPR must be higher than UTP');
}
