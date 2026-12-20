import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/book_text.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync());
  tearDown(() => dir.deleteSync(recursive: true));
  test('FB2 reads body with inline formatting', () {
    final file = File('${dir.path}/test.fb2')
      ..writeAsStringSync(
        '<FictionBook><body><section><p>Моя <emphasis>книга</emphasis></p></section></body></FictionBook>',
      );
    expect(readBook(file.path), ['Моя книга']);
  });
  test('FB2 section titles point to the first title paragraph', () {
    final file = File('${dir.path}/title.fb2')
      ..writeAsStringSync(
        '<FictionBook><body><section><title><p>Глава 1</p></title><p>Текст</p></section><section><title><p>Глава 2</p></title></section></body></FictionBook>',
      );
    expect(parseBook(file.path).chapters, {0: 'Глава 1', 2: 'Глава 2'});
  });
  test('EPUB follows spine order and skips scripts', () {
    final zip = Archive();
    void add(String path, String value) =>
        zip.addFile(ArchiveFile.bytes(path, utf8.encode(value)));
    add(
      'META-INF/container.xml',
      '<container><rootfile full-path="OPS/book.opf"/></container>',
    );
    add(
      'OPS/book.opf',
      '<package><manifest><item id="a" href="a.xhtml"/><item id="b" href="b.xhtml"/></manifest><spine><itemref idref="b"/><itemref idref="a"/></spine></package>',
    );
    add('OPS/a.xhtml', '<body><h2>Два</h2></body>');
    add(
      'OPS/b.xhtml',
      '<body><script>hidden</script><div><p>Один</p></div></body>',
    );
    final file = File('${dir.path}/test.epub')
      ..writeAsBytesSync(ZipEncoder().encode(zip));
    expect(readBook(file.path), ['Один', 'Два']);
    expect(parseBook(file.path).chapters, {1: 'Два'});
  });
  for (final ext in ['fb2', 'epub']) {
    test('Reject broken $ext', () {
      final file = File('${dir.path}/bad.$ext')..writeAsStringSync('broken');
      expect(() => readBook(file.path), throwsA(anything));
    });
  }
}
