import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/document_text.dart';
import 'package:headspace_voice/book_text.dart';

void main() {
  test('TXT UTF-8 BOM, Windows-1251 and invalid files', () {
    expect(decodePlain(Uint8List.fromList([239, 187, 191, 208, 175])), 'Я');
    expect(
      decodePlain(Uint8List.fromList([207, 240, 232, 226, 229, 242])),
      'Привет',
    );
    expect(() => decodePlain(Uint8List(5)), throwsFormatException);
    expect(() => decodeWord(Uint8List(512)), throwsFormatException);
  });
  final sample = Platform.environment['HSV_DOC_SAMPLE'];
  test('Word 97 binary document main story', () {
    final lines = readBook(sample!);
    expect(lines.join(' '), contains('This is a simple file'));
  }, skip: sample == null);
}
