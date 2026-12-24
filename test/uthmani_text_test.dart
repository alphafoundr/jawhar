import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jawhar/services/uthmani_text_service.dart';

void main() {
  test('the Uthmani text is the publisher\'s file, byte for byte', () {
    // SHA-256 of the Tanzil download (assets/data/uthmani/SOURCE.md). A
    // mismatch means the Quran text changed.
    final bytes = File(UthmaniTextService.textAsset).readAsBytesSync();
    expect(
      sha256.convert(bytes).toString(),
      '6933e133dd56db778c801bf738848454e43648105a151e8d84d86a7cae39ec5f',
    );
  });
}
