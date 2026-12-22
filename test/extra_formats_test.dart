import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:headspace_voice/document_text.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/book_text.dart';

void main() {
  for (final version in [6, 8]) {
    test(
      'Kindle $version reads PalmDOC and rejects DRM and invalid records',
      () {
        const body = '<p>Book</p>';
        final bytes = Uint8List(400 + body.length);
        final data = ByteData.sublistView(bytes);
        bytes.setAll(60, ascii.encode('BOOKMOBI'));
        data.setUint16(76, 2);
        data.setUint32(78, 100);
        data.setUint32(86, 400);
        data.setUint16(100, 2);
        data.setUint32(104, body.length);
        data.setUint16(108, 1);
        data.setUint32(116, 0x4d4f4249);
        data.setUint32(120, 264);
        data.setUint32(128, 65001);
        data.setUint32(136, version);
        bytes.setAll(400, ascii.encode(body));
        expect(kindleMarkup(bytes), body);
        data.setUint16(112, 1);
        expect(() => kindleMarkup(bytes), throwsFormatException);
        data.setUint16(112, 0);
        data.setUint32(104, 0xffffffff);
        expect(() => kindleMarkup(bytes), throwsFormatException);
      },
    );
  }
  final dir = Directory.systemTemp.createTempSync();
  tearDownAll(() => dir.deleteSync(recursive: true));
  BookText parse(String ext, String value) =>
      parseBook((File('${dir.path}/a.$ext')..writeAsStringSync(value)).path);
  const html =
      '<html><body><h1>Глава</h1><p>Привет</p><script>hidden</script><img src="https://invalid.example"></body></html>';
  test('WordprocessingML extracts runs and headings', () {
    final book = parseWordXml(
      utf8.encode(
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>При</w:t></w:r><w:r><w:t>вет</w:t></w:r></w:p></w:body></w:document>',
      ),
    );
    expect(book.chapters[0], 'Привет');
  });
  test('RTF Unicode and ignored destinations', () {
    expect(
      parse('rtf', r'{\rtf1\ansi{\fonttbl hidden}\u1071?\par test}').paragraphs,
      ['Я', 'test'],
    );
  });
  for (final ext in ['html', 'htm', 'mhtml', 'mht']) {
    test(ext, () {
      final data = ext.startsWith('m')
          ? 'MIME-Version: 1.0\r\nContent-Type: multipart/related; boundary="xyz"\r\n\r\n--xyz\r\nContent-Type: text/html\r\nContent-Transfer-Encoding: base64\r\n\r\n${base64.encode(utf8.encode(html))}\r\n--xyz--\r\n'
          : html;
      expect(parse(ext, data).paragraphs, ['Глава', 'Привет']);
    });
  }
}
