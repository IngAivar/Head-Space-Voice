part of 'reader.dart';

/// Displays the current copy's saved quotes in both book information views.
/// (Показывает цитаты текущей копии в обоих окнах сведений о книге.)
class BookQuotes extends StatefulWidget {
  const BookQuotes({super.key, required this.id});
  final String id;
  @override
  State<BookQuotes> createState() => _BookQuotesState();
}

/// Loads the quote list once when the book information is opened.
/// (Загружает список цитат один раз при открытии сведений о книге.)
class _BookQuotesState extends State<BookQuotes> {
  late final quotes = _books.invokeListMethod<String>('quotes', {
    'id': widget.id,
  });
  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>?>(
    future: quotes,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('Не удалось загрузить цитаты');
      final entries = snapshot.data;
      if (entries == null || entries.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 30, color: Color(0xffe6d6c3)),
          const Text(
            'Цитаты',
            style: TextStyle(
              color: _clay,
              fontWeight: FontWeight.w600,
              fontSize: 16,
            ),
          ),
          for (final text in entries)
            Container(
              margin: const EdgeInsets.only(top: 14),
              padding: const EdgeInsets.only(left: 12),
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: _clay, width: 2)),
              ),
              child: SelectableText(
                text,
                style: const TextStyle(
                  fontFamily: 'serif',
                  color: _ink,
                  fontSize: 17,
                  height: 1.4,
                ),
              ),
            ),
        ],
      );
    },
  );
}

typedef _Word = ({int paragraph, int start, int end});

/// Maps a visible range to the paragraph offsets used by SheetPainter.
/// (Связывает видимое выделение со смещениями абзацев в SheetPainter.)
class _PageSelection {
  _PageSelection(this.layout, this.page, this.left);
  final Layout layout;
  final int page;
  final double left;
  late _Word anchor, focus;
  final boxes = <Rect>[];
  String text = '';
  bool get forward =>
      anchor.paragraph < focus.paragraph ||
      anchor.paragraph == focus.paragraph && anchor.start <= focus.start;
  _Word get first => forward ? anchor : focus;
  _Word get last => forward ? focus : anchor;
  Offset origin(Fragment f) => Offset(left, f.top - f.skip);

  _Word? wordAt(Offset position) {
    for (final f in layout.pages[page]) {
      if (f.image != null ||
          position.dy < f.top ||
          position.dy >= f.top + f.height) {
        continue;
      }
      final painter = layout.painter(f.paragraph);
      try {
        final local = position - origin(f);
        final hit = painter.getPositionForOffset(local);
        final range = painter.getWordBoundary(hit);
        if (!range.isValid) return null;
        final start = range.start.clamp(f.start, f.end);
        final end = range.end.clamp(f.start, f.end);
        if (end <= start ||
            layout.book.paragraphs[f.paragraph]
                .substring(start, end)
                .trim()
                .isEmpty) {
          return null;
        }
        final bounds = painter.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: end),
        );
        if (!bounds.any((b) => b.toRect().inflate(6).contains(local))) {
          return null;
        }
        return (paragraph: f.paragraph, start: start, end: end);
      } finally {
        painter.dispose();
      }
    }
    return null;
  }

  void extend(_Word word) {
    focus = word;
    boxes.clear();
    final parts = <String>[];
    for (final f in layout.pages[page]) {
      if (f.image != null ||
          f.paragraph < first.paragraph ||
          f.paragraph > last.paragraph) {
        continue;
      }
      final start = f.paragraph == first.paragraph ? first.start : f.start;
      final end = f.paragraph == last.paragraph ? last.end : f.end;
      final painter = layout.painter(f.paragraph);
      try {
        final selection = TextSelection(baseOffset: start, extentOffset: end);
        for (final box in painter.getBoxesForSelection(selection)) {
          boxes.add(box.toRect().shift(origin(f)));
        }
        parts.add(layout.book.paragraphs[f.paragraph].substring(start, end));
      } finally {
        painter.dispose();
      }
    }
    text = parts.join('\n');
  }

  Place get point => (
    first.paragraph,
    first.start +
        (first.paragraph == 0 ? layout.book.imagesBefore[0]?.length ?? 0 : 0),
  );
}
