import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/book_text.dart';
import 'package:headspace_voice/pagination.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
}
