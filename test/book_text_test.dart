import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/book_text.dart';
import 'package:headspace_voice/cover.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync());
  tearDown(() => dir.deleteSync(recursive: true));
  test('FB2 uses only the referenced cover binary', () {
    final file = File('${dir.path}/cover.fb2');
    for (final id in ['cover', 'missing', 'bad']) {
      file.writeAsStringSync(
        '<FictionBook xmlns:l="http://www.w3.org/1999/xlink">'
        '<description><title-info><coverpage><image l:href="#$id"/>'
        '</coverpage></title-info></description>'
        '<body><image l:href="#other"/></body><binary id="other">BAUG</binary>'
        '<binary id="cover">AQID</binary><binary id="bad">!</binary></FictionBook>',
      );
      expect(readCover(file.path), id == 'cover' ? [1, 2, 3] : null);
    }
  });
  test('EPUB 2 and 3 resolve cover paths relative to the package', () {
    for (final legacy in [true, false]) {
      final zip = Archive();
      void add(String path, String value) =>
          zip.addFile(ArchiveFile.bytes(path, utf8.encode(value)));
      add(
        'META-INF/container.xml',
        '<container><rootfile full-path="OPS/book.opf"/></container>',
      );
      final meta = legacy ? '<meta name="cover" content="art"/>' : '';
      final properties = legacy ? '' : 'properties="cover-image"';
      add(
        'OPS/book.opf',
        '<package><metadata>$meta</metadata><manifest>'
            '<item id="art" $properties href="my%20cover.jpg"/></manifest></package>',
      );
      add('OPS/my cover.jpg', 'image');
      final file = File('${dir.path}/cover.epub')
        ..writeAsBytesSync(ZipEncoder().encode(zip));
      expect(readCover(file.path), utf8.encode('image'));
    }
  });
  test('FB2 reads body with inline formatting', () {
    final file = File('${dir.path}/test.fb2')
      ..writeAsStringSync(
        '<FictionBook><body><section><p>Моя <emphasis>книга</emphasis></p></section></body></FictionBook>',
      );
    expect(readBook(file.path), ['Моя книга']);
  });
  test('FB2 details include title, author, series and annotation', () {
    final file = File('${dir.path}/details.fb2')
      ..writeAsStringSync(
        '<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0"><description><title-info>'
        '<book-title>Full title</book-title><author><first-name>Jane</first-name>'
        '<last-name>Doe</last-name></author><sequence name="Books" number="2"/>'
        '<annotation><p>First</p><p>Second</p></annotation></title-info>'
        '</description><body><p>Text</p></body></FictionBook>',
      );
    expect(parseBook(file.path).details, {
      'Полное название': 'Full title',
      'Автор': 'Jane Doe',
      'Серия': 'Books · № 2',
      'Аннотация': 'First\n\nSecond',
    });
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
      '<package xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata>'
          '<dc:title>Book</dc:title><dc:creator>Author</dc:creator>'
          '<dc:identifier>urn:uuid:abc</dc:identifier>'
          '<dc:identifier>urn:isbn:9780306406157</dc:identifier>'
          '<meta name="calibre:series" content="Cycle"/>'
          '<dc:description>&lt;p&gt;Summary&lt;/p&gt;</dc:description></metadata>'
          '<manifest><item id="a" href="a.xhtml"/><item id="b" href="b.xhtml"/></manifest><spine><itemref idref="b"/><itemref idref="a"/></spine></package>',
    );
    add('OPS/a.xhtml', '<body><h2>Два</h2></body>');
    add(
      'OPS/b.xhtml',
      '<body><script>hidden</script><div><p>Один</p></div></body>',
    );
    final file = File('${dir.path}/test.epub')
      ..writeAsBytesSync(ZipEncoder().encode(zip));
    expect(readBook(file.path), ['Один', 'Два']);
    expect(parseBook(file.path).details, {
      'Полное название': 'Book',
      'Автор': 'Author',
      'ISBN': '9780306406157',
      'Серия': 'Cycle',
      'Аннотация': 'Summary',
    });
    expect(parseBook(file.path).chapters, {1: 'Два'});
  });
  for (final ext in ['fb2', 'epub']) {
    test('Reject broken $ext', () {
      final file = File('${dir.path}/bad.$ext')..writeAsStringSync('broken');
      expect(() => readBook(file.path), throwsA(anything));
    });
  }
}
