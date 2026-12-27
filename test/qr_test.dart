// The app's QR codes are the same, square by square, as those of the website, which are read back by an
// independent decoder in tool/ci (test/fixtures/qr.json comes from web/assets/qr.js).
import 'dart:convert';
import 'dart:io';

import 'package:ecosafar_drive/core/qr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final x in (jsonDecode(File('test/fixtures/qr.json').readAsStringSync()) as List).cast<List>()) {
    test('${'${x[0]}'.length} characters', () {
      expect(qrCode('${x[0]}').map((r) => r.map((b) => b ? 1 : 0).join()).join('/'), x[1]);
    });
  }
  test('too long is refused', () => expect(() => qrCode('x' * 214), throwsArgumentError));
}
