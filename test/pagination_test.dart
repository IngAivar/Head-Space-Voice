import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/book_text.dart';
import 'package:headspace_voice/pagination.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'FB2 preserves nested emphasis without changing size or nearby text',
    () {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/style.fb2')
        ..writeAsStringSync(
          '<FictionBook><stylesheet>.note {font-style: italic; font-size: 80px}</stylesheet>'
          '<body><cite><p>A <strong>B <emphasis>C</emphasis></strong> D '
          '<style name="note">E</style></p></cite></body></FictionBook>',
        );
      final book = parseBook(file.path);
      final painter = Layout(
        book,
        const Size(300, 450),
        TextScaler.noScaling,
        fontSize: 16,
      ).painter(0);
      addTearDown(painter.dispose);
      final span = painter.text! as TextSpan;
      expect(span.toPlainText(), 'A B C D E');
      expect(span.style!.fontSize, 16);
      final styles = span.children!.map((s) => s.style!).toList();
      expect(styles.map((s) => s.fontWeight), [
        null,
        FontWeight.bold,
        FontWeight.bold,
        null,
        null,
      ]);
      expect(styles.map((s) => s.fontStyle), [
        null,
        null,
        FontStyle.italic,
        null,
        FontStyle.italic,
      ]);
      expect(styles.every((s) => s.fontSize == null), isTrue);
    },
  );
  test('FB2 chapter number and title share centered bold styling and one page', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/chapter.fb2')
      ..writeAsStringSync(
        '<FictionBook><body><section><title><p>Глава 1</p><p>Начало</p></title>'
        '<p>Текст</p></section></body></FictionBook>',
      );
    final book = parseBook(file.path);
    expect(book.chapters, {0: 'Глава 1 Начало'});
    final layout = Layout(book, const Size(300, 450), TextScaler.noScaling);
    await layout.paginate();
    expect(layout.pages.single.length, 3);
    for (var i = 0; i < 3; i++) {
      final painter = layout.painter(i);
      addTearDown(painter.dispose);
      expect(painter.textAlign, i < 2 ? TextAlign.center : TextAlign.start);
      if (i < 2) {
        final line = painter.computeLineMetrics().single;
        expect(line.left + line.width / 2, closeTo(layout.size.width / 2, 1));
      }
      expect(
        painter.text!.style!.fontWeight,
        i < 2 ? FontWeight.bold : FontWeight.normal,
      );
    }
  });
  final text = List.generate(900, (i) => 'Слово$i').join(' ');
  final book = BookText(['Вступление', text, 'Конец'], {});
  test(
    'Full lines cover every character exactly once without chapters',
    () async {
      for (final size in [const Size(280, 416), const Size(459, 180)]) {
        final layout = Layout(book, size, TextScaler.noScaling);
        await layout.paginate();
        expect(layout.pages.length, greaterThan(3));
        final offsets = [0, 0, 0];
        final pieces = <String>[];
        for (final page in layout.pages) {
          expect(page, isNotEmpty);
          for (final fragment in page) {
            final index = fragment.paragraph;
            expect(fragment.start, offsets[index]);
            expect(fragment.end, greaterThan(fragment.start));
            expect(
              fragment.top + fragment.height,
              lessThanOrEqualTo(size.height),
            );
            final p = layout.painter(index);
            final metrics = p.computeLineMetrics();
            final boundaries = <double>{0};
            for (final line in metrics) {
              boundaries.add(boundaries.last + line.height);
            }
            expect(boundaries, contains(fragment.skip));
            expect(boundaries, contains(fragment.skip + fragment.height));
            p.dispose();
            offsets[index] = fragment.end;
            pieces.add(
              book.paragraphs[index].substring(fragment.start, fragment.end),
            );
          }
        }
        expect(pieces.join(), book.paragraphs.join());
      }
    },
  );

  test(
    'Reflow locates the saved paragraph offset at a new width and font scale',
    () async {
      final before = Layout(book, const Size(280, 416), TextScaler.noScaling);
      await before.paginate();
      final saved = before.place(3);
      expect(saved.$2, greaterThan(0));
      final after = Layout(
        book,
        const Size(390, 280),
        const TextScaler.linear(1.35),
      );
      await after.paginate();
      expect(
        after.pages[after.locate(saved)].any(
          (part) =>
              part.paragraph == saved.$1 &&
              part.start <= saved.$2 &&
              saved.$2 < part.end,
        ),
        isTrue,
      );
    },
  );

  test('Chapter begins on a new page', () async {
    final layout = Layout(
      BookText(['А', 'Б', 'В'], {1: 'Б'}),
      const Size(300, 450),
      TextScaler.noScaling,
    );
    await layout.paginate();
    expect(layout.locate((1, 0)), 1);
    expect(layout.place(1), (1, 0));
  });
  test(
    'Smaller type and fullscreen fit more text without losing the anchor',
    () async {
      final normal = Layout(book, const Size(280, 416), TextScaler.noScaling);
      await normal.paginate();
      final selected = normal.place(5);
      final small = Layout(book, normal.size, normal.scaler, fontSize: 14);
      final hidden = Layout(
        book,
        const Size(280, 600),
        normal.scaler,
        fontSize: 14,
      );
      await small.paginate();
      await hidden.paginate();
      expect(normal.fontSize, 18);
      expect(small.pages.length, lessThan(normal.pages.length));
      expect(hidden.pages.length, lessThan(small.pages.length));
      for (final l in [small, hidden, small, normal]) {
        expect(
          l.pages[l.locate(selected)].any(
            (part) =>
                part.paragraph == selected.$1 &&
                part.start <= selected.$2 &&
                selected.$2 < part.end,
          ),
          isTrue,
        );
      }
    },
  );
}
