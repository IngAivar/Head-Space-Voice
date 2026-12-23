import 'package:flutter/widgets.dart' show TextScaler, debugPrint;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/book_text.dart';
import 'package:headspace_voice/pagination.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('FB2 reads only the book annotation and preserves paragraph order', () {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/annotation.fb2')
      ..writeAsStringSync(
        '<FictionBook><description><title-info><annotation><p>First <emphasis>line</emphasis></p>'
        '<p>Second</p></annotation></title-info></description><body><p>Body</p></body></FictionBook>',
      );
    final book = parseBook(file.path);
    expect(book.paragraphs, ['Аннотация', 'First line', 'Second', 'Body']);
    expect(book.introLength, 3);
    expect(book.chapters[0], 'Аннотация');
  });
  test('FB2 images preserve surrounding text and saved positions', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/test.fb2')
      ..writeAsStringSync(
        '<FictionBook xmlns:x="urn:x"><body><p>Before<image x:href="#a"/>After</p>'
        '<image href="#missing"/><image href="#bad"/><image href="#a"/></body>'
        '<binary id="a">AQI\nD</binary><binary id="bad">!</binary></FictionBook>',
      );
    final book = parseBook(file.path);
    expect(book.paragraphs, ['Before', 'After']);
    final layout = Layout(book, const ui.Size(300, 500), TextScaler.noScaling);
    await layout.paginate();
    expect(layout.pages.single.map((p) => p.image != null), [
      false,
      true,
      false,
      true,
    ]);
    expect(layout.pages.single[1].image, [1, 2, 3]);
    expect(layout.locate((1, 0)), 0);
  });
  const path = String.fromEnvironment('FB2_FILE');
  if (path.isNotEmpty) {
    test('Sample FB2 displays the cover and the D-1 illustration', () async {
      final book = parseBook(path);
      expect(book.paragraphs.first, 'Аннотация');
      expect(book.paragraphs[book.introLength - 1], 'Ну-ну...');
      expect(book.imagesBefore.keys.first, 0);
      final i = book.imagesBefore.keys.skip(1).single;
      expect(book.paragraphs[i - 1], endsWith('D-1.'));
      expect(book.paragraphs[i], startsWith('Нажимаю'));
      final layout = Layout(
        book,
        const ui.Size(360, 640),
        TextScaler.noScaling,
      );
      await layout.paginate();
      expect(layout.pages.first.first.image, isNotNull);
      final page = layout.pages.indexWhere(
        (parts) => parts.any((p) => p.image == book.imagesBefore[i]!.single),
      );
      expect(layout.pages[page].any((p) => p.image == null), isTrue);
      final parts = layout.pages[page];
      for (var k = 1; k < parts.length; k++) {
        expect(
          parts[k].top,
          greaterThanOrEqualTo(parts[k - 1].top + parts[k - 1].height),
        );
      }
      expect(layout.locate(layout.place(page)), page);
      final codec = await ui.instantiateImageCodec(
        book.imagesBefore[i]!.single,
      );
      final frame = await codec.getNextFrame();
      debugPrint(
        'PNG ${frame.image.width}x${frame.image.height}, page ${page + 1}',
      );
      frame.image.dispose();
      codec.dispose();
    });
  }
}
