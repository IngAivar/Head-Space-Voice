import 'package:flutter/widgets.dart';

import 'book_text.dart';

typedef Place = (int, int);

/// Represents part of a paragraph. Text offsets and pixel heights are stored separately.
/// (Часть абзаца на странице. Смещения в тексте и высота в пикселях хранятся отдельно.)
class Fragment {
  final int paragraph, start, end;
  final double top, height, skip;
  const Fragment(
    this.paragraph,
    this.start,
    this.end,
    this.top,
    this.height,
    this.skip,
  );
}

/// Fits complete lines on pages and locates saved text positions.
/// (Разбивает текст по целым строкам и находит страницу по сохранённой позиции.)
class Layout {
  final BookText book;
  final Size size;
  final TextScaler scaler;
  final List<List<Fragment>> pages = [];
  final double fontSize;
  Layout(this.book, this.size, this.scaler, {this.fontSize = 18});

  TextPainter painter(int index) {
    final heading = book.chapters.containsKey(index);
    return TextPainter(
      text: TextSpan(
        text: book.paragraphs[index],
        style: TextStyle(
          fontFamily: 'serif',
          fontSize: heading ? fontSize + 2 : fontSize,
          height: 1.45,
          fontWeight: heading ? FontWeight.bold : FontWeight.normal,
          color: const Color(0xff402d23),
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: size.width);
  }

  Place place(int page) {
    final first = pages[page].first;
    return (first.paragraph, first.start);
  }

  int locate(Place target) {
    int lo = 0, hi = pages.length;
    while (lo + 1 < hi) {
      final mid = (lo + hi) ~/ 2;
      final p = place(mid);
      if (p.$1 < target.$1 || (p.$1 == target.$1 && p.$2 <= target.$2)) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  Future<void> paginate({bool Function()? cancelled}) async {
    var y = 0.0;
    var page = <Fragment>[];
    final watch = Stopwatch()..start();
    for (var i = 0; i < book.paragraphs.length; i++) {
      if (watch.elapsedMilliseconds > 12) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        if (cancelled?.call() == true) return;
        watch.reset();
      }
      final text = painter(i);
      try {
        final lines = text.computeLineMetrics();
        if ((book.pdf || book.chapters.containsKey(i)) && page.isNotEmpty) {
          pages.add(page);
          page = [];
          y = 0;
        }
        var offset = 0;
        var skip = 0.0;
        for (var line = 0; line < lines.length;) {
          final first = line;
          var height = 0.0;
          while (line < lines.length &&
              y + height + lines[line].height <= size.height) {
            height += lines[line++].height;
          }
          if (first == line && page.isEmpty) {
            throw StateError('Недостаточно места для строки');
          }
          if (line > first) {
            // Measure and paint the very same paragraph, without reflowing substrings.
            final end = line == lines.length
                ? book.paragraphs[i].length
                : text
                      .getLineBoundary(
                        text.getPositionForOffset(
                          Offset(
                            lines[line].left + 1,
                            lines[line].baseline - 1,
                          ),
                        ),
                      )
                      .start;
            page.add(Fragment(i, offset, end, y, height, skip));
            skip += height;
            offset = end;
            y += height + 10;
          }
          if (line < lines.length) {
            pages.add(page);
            page = [];
            y = 0;
          }
        }
      } finally {
        text.dispose();
      }
    }
    if (page.isNotEmpty) pages.add(page);
  }
}

/// Paints fragments using line breaks calculated by [Layout].
/// (Рисует фрагменты с исходными переносами строк, рассчитанными в [Layout].)
class SheetPainter extends CustomPainter {
  final Layout layout;
  final int page;
  SheetPainter(this.layout, this.page);
  @override
  void paint(Canvas canvas, Size size) {
    for (final part in layout.pages[page]) {
      final text = layout.painter(part.paragraph);
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, part.top, size.width, part.height));
      text.paint(canvas, Offset(0, part.top - part.skip));
      canvas.restore();
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(SheetPainter old) =>
      layout != old.layout || page != old.page;
}
