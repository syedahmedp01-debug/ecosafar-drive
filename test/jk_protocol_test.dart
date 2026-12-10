import 'dart:typed_data';

import 'package:ecosafar_drive/bms/jk_protocol.dart';
import 'package:ecosafar_drive/data/config.dart';
import 'package:flutter_test/flutter_test.dart';

import 'jk_frames.dart';

void main() {
  group('commands', () {
    test('cell info request has the known checksum', () {
      final f = jkCommand(kCmdCellInfo);
      expect(f.length, 20);
      expect(f.sublist(0, 6), [0xAA, 0x55, 0x90, 0xEB, 0x96, 0x00]);
      expect(f[19], 0x10);
    });
    test('negative int8 value is written as two\'s complement', () {
      final f = jkCommand(0x3A, value: -10 & 0xFFFFFFFF, length: 1);
      expect(f[6], 0xF6);
    });
  });

  group('device info', () {
    test('24S v10', () {
      final i = JkDeviceInfo.parse(DEVICE_INFO_JK02_24S_V10);
      expect(i.model, 'JK-B2A24S20P');
      expect(i.software, '10.07');
      expect(i.layout, JkLayout.s24);
    });
    test('32S v15', () {
      final i = JkDeviceInfo.parse(DEVICE_INFO_JK02_32S_V15);
      expect(i.hardware, '15A');
      expect(i.software, '15.38');
      expect(i.name, 'JK_PB2A16new');
      expect(i.powerOnCount, 29);
      expect(i.layout, JkLayout.s32);
    });
    test('32S v19', () {
      final i = JkDeviceInfo.parse(DEVICE_INFO_JK02_32S_V19);
      expect(i.software, '19.27');
      expect(i.layout, JkLayout.s32);
    });
  });

  group('cell info', () {
    test('24S v10 matches reference values', () {
      final d = decodeCellInfo(CELL_INFO_JK02_24S_V10, JkLayout.s24)!;
      expect(d.cells.length, 24);
      expect(d.cells[0], closeTo(3.284, 0.0005));
      expect(d.voltage, closeTo(78.735, 0.0005));
      expect(d.current, 0);
      expect(d.temps[0], closeTo(20.7, 0.05));
      expect(d.mosTemp, closeTo(23.4, 0.05));
      expect(d.soc, 85);
      expect(d.remainingAh, closeTo(42.804, 0.0005));
      expect(d.nominalAh, closeTo(50.0, 0.0005));
      expect(d.runtimeS, 269340);
      expect(d.chargeOn, isTrue);
      expect(d.dischargeOn, isFalse);
      // the wrong layout must not decode
      expect(decodeCellInfo(CELL_INFO_JK02_24S_V10, JkLayout.s32), isNull);
    });
    test('24S negative temperatures', () {
      final d = decodeCellInfo(CELL_INFO_JK02_24S_V10_NEG_TEMPS, JkLayout.s24)!;
      expect(d.temps[0], closeTo(-3.1, 0.05));
      expect(d.temps[1], closeTo(-2.9, 0.05));
    });
    test('32S v15 matches reference values', () {
      final d = decodeCellInfo(CELL_INFO_JK02_32S_V15, JkLayout.s32)!;
      expect(d.cells.length, 16);
      expect(d.cells[0], closeTo(3.333, 0.0005));
      expect(d.minCell, closeTo(3.320, 0.0005));
      expect(d.minIdx, 12);
      expect(d.maxIdx, 15);
      expect(d.voltage, closeTo(53.224, 0.0005));
      expect(d.current, closeTo(31.881, 0.0005));
      expect(d.temps[0], closeTo(13.4, 0.05));
      expect(d.temps[1], closeTo(12.8, 0.05));
      expect(d.mosTemp, closeTo(12.9, 0.05));
      expect(d.soc, 25);
      expect(d.remainingAh, closeTo(49.286, 0.0005));
      expect(d.nominalAh, closeTo(200, 0.0005));
      expect(d.cycles, 9);
      expect(d.runtimeS, 24530060);
      expect(d.chargeOn && d.dischargeOn, isTrue);
      expect(decodeCellInfo(CELL_INFO_JK02_32S_V15, JkLayout.s24), isNull);
    });
    test('32S v19 matches reference values', () {
      final d = decodeCellInfo(CELL_INFO_JK02_32S_V19, JkLayout.s32)!;
      expect(d.voltage, closeTo(54.028, 0.0005));
      expect(d.current, closeTo(-0.727, 0.0005));
      expect(d.soc, 100);
      expect(d.remainingAh, closeTo(312.898, 0.0005));
      expect(d.nominalAh, closeTo(314, 0.0005));
      expect(d.cycles, 5);
      expect(d.mosTemp, closeTo(12.8, 0.05));
    });
  });

  group('settings', () {
    test('32S v19 settings frame', () {
      final s = JkSettings.parse(SETTINGS_JK02_32S_V19, JkLayout.s32);
      expect(s.values['ovp'], closeTo(3.65, 1e-6));
      expect(s.values['ovpr'], closeTo(3.448, 1e-6));
      expect(s.values['uvp'], closeTo(2.6, 1e-6));
      expect(s.values['uvpr'], closeTo(3.05, 1e-6));
      expect(s.values['soc100'], closeTo(3.45, 1e-6));
      expect(s.values['soc0'], closeTo(3.0, 1e-6));
      expect(s.values['rcv'], closeTo(3.46, 1e-6));
      expect(s.values['pwroff'], closeTo(2.5, 1e-6));
      expect(s.values['maxchg'], closeTo(80, 1e-6));
      expect(s.values['dsgdly'], closeTo(300, 1e-6));
      expect(s.values['chgutp'], closeTo(2.0, 1e-6));
      expect(s.values['dsgutp'], closeTo(-10, 1e-6));
      expect(s.values['capacity'], closeTo(314, 1e-6));
      expect(s.values['balstart'], closeTo(3.45, 1e-6));
      expect(s.cellCount, 16);
      expect(s.switches['charge'], isTrue);
      expect(s.switches['balancer'], isTrue);
    });
    test('validation keeps protection pairs in order', () {
      final cur = {'ovp': 3.6, 'ovpr': 3.4, 'uvp': 2.9, 'uvpr': 3.1, 'soc0': 2.95, 'pwroff': 2.5};
      final uvp = kJkParams.firstWhere((p) => p.key == 'uvp');
      final ovp = kJkParams.firstWhere((p) => p.key == 'ovp');
      expect(validateParam(uvp, 2.90, cur), isNull);
      expect(validateParam(uvp, 3.00, cur), isNotNull); // above SOC-0%
      expect(validateParam(ovp, 3.39, cur), isNotNull); // out of range
      expect(validateParam(ovp, 3.40, cur), isNotNull); // not above OVPR
      expect(validateParam(ovp, 3.62, cur), isNull);
    });
  });

  group('assembler', () {
    test('rebuilds a frame split into 20-byte chunks with filler and an ack', () {
      final got = <Uint8List>[];
      final acks = <int>[];
      final asm = JkAssembler(onFrame: got.add, onAck: acks.add);
      asm.feed('AT\r\n'.codeUnits);
      asm.feed(jkCommand(kAckRegister, value: 1, length: 1)); // acknowledgements arrive as one notification
      final stream = <int>[...'AT\r\n'.codeUnits, ...CELL_INFO_JK02_32S_V15, ...'AT\r\n'.codeUnits];
      for (var i = 0; i < stream.length; i += 20) {
        asm.feed(stream.sublist(i, i + 20 > stream.length ? stream.length : i + 20));
      }
      expect(got.length, 1);
      expect(got.first[4], 0x02);
      expect(acks, [1]);
      expect(decodeCellInfo(got.first, JkLayout.s32)!.soc, 25);
    });
    test('drops a frame with a bad checksum', () {
      final got = <Uint8List>[];
      final asm = JkAssembler(onFrame: got.add);
      final bad = List<int>.from(CELL_INFO_JK02_24S_V10)..[100] ^= 0xFF;
      asm.feed(bad);
      expect(got, isEmpty);
      expect(asm.badCrc, 1);
    });
  });

  group('admin password', () {
    test('PBKDF2-HMAC-SHA256 matches RFC 7914 test vectors', () {
      expect(hexOf(pbkdf2('password'.codeUnits, 'salt'.codeUnits, 1, 32)),
          '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b');
      expect(hexOf(pbkdf2('password'.codeUnits, 'salt'.codeUnits, 2, 32)),
          'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43');
    });
  });
}
