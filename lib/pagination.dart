import 'package:flutter/widgets.dart';

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'book_text.dart';

typedef Place = (int, int);

/// Represents part of a paragraph. Text offsets and pixel heights are stored separately.
/// (Часть абзаца на странице. Смещения в тексте и высота в пикселях хранятся отдельно.)
class Fragment {
  final int paragraph, start, end;
  final double top, height, skip;
  final Uint8List? image;
  const Fragment(
    this.paragraph,
    this.start,
    this.end,
    this.top,
    this.height,
    this.skip, [
    this.image,
  ]);
}

/// Fits complete lines on pages and locates saved text positions.
/// (Разбивает текст по целым строкам и находит страницу по сохранённой позиции.)
class Layout {
  final BookText book;
  final Size size;
  final TextScaler scaler;
  final List<List<Fragment>> pages = [];
  Future<double> imageHeight(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        return (size.width * descriptor.height / descriptor.width)
            .clamp(1.0, size.height)
            .toDouble();
      } finally {
        descriptor.dispose();
      }
    } catch (_) {
      return 40;
    } finally {
      buffer.dispose();
    }
  }

  final double fontSize;
  final String family;
  final double spacing;
  Layout(
    this.book,
    this.size,
    this.scaler, {
    this.fontSize = 18,
    this.family = 'serif',
    this.spacing = 1.45,
  });

  TextSpan _styledRun(Fb2Run run) {
    final style = run.style;
    final weight = style['font-weight'];
    final numeric = int.tryParse(weight ?? '');
    return TextSpan(
      text: run.text,
      style: TextStyle(
        fontWeight: switch (weight) {
          'bold' || 'bolder' => FontWeight.bold,
          'normal' => FontWeight.normal,
          'lighter' => FontWeight.w300,
          _ =>
            numeric == null
                ? null
                : FontWeight.values[(numeric ~/ 100 - 1).clamp(0, 8)],
        },
        fontStyle: switch (style['font-style']) {
          'italic' || 'oblique' => FontStyle.italic,
          'normal' => FontStyle.normal,
          _ => null,
        },
      ),
    );
  }

  TextPainter painter(int index, {Color color = const Color(0xff402d23)}) {
    final title = book.fb2TitleParagraphs.contains(index);
    final heading = title || book.chapters.containsKey(index);
    final runs = book.fb2Runs[index];
    return TextPainter(
      text: TextSpan(
        text: runs == null ? book.paragraphs[index] : null,
        children: runs?.map(_styledRun).toList(),
        style: TextStyle(
          fontFamily: family,
          fontSize: heading ? fontSize + 2 : fontSize,
          height: spacing,
          fontWeight: heading ? FontWeight.bold : FontWeight.normal,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: title ? TextAlign.center : TextAlign.start,
      textScaler: scaler,
    )..layout(minWidth: title ? size.width : 0, maxWidth: size.width);
  }

  Place place(int page) {
    final first = pages[page].first;
    if (first.image != null) return (first.paragraph, first.start);
    return (
      first.paragraph,
      first.start +
          (first.paragraph == 0 ? book.imagesBefore[0]?.length ?? 0 : 0),
    );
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
    for (var i = 0; i <= book.paragraphs.length; i++) {
      final images = book.imagesBefore[i];
      if (images != null) {
        // Keep existing paragraph numbers by indexing images beyond the preceding text.
        for (var j = 0; j < images.length; j++) {
          final position = i == 0
              ? (0, j)
              : (i - 1, book.paragraphs[i - 1].length + 1 + j);
          final height = await imageHeight(images[j]);
          if (cancelled?.call() == true) return;
          if (page.isNotEmpty && y + height > size.height) {
            pages.add(page);
            page = [];
            y = 0;
          }
          page.add(
            Fragment(
              position.$1,
              position.$2,
              position.$2,
              y,
              height,
              0,
              images[j],
            ),
          );
          y += height + 10;
        }
      }
      if (i == book.paragraphs.length) break;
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
  final (Place, Place)? highlight;
  final Color textColor, matchColor;
  SheetPainter(
    this.layout,
    this.page, {
    this.highlight,
    this.textColor = const Color(0xff402d23),
    this.matchColor = const Color(0xffffdf99),
  });
  @override
  void paint(Canvas canvas, Size size) {
    for (final part in layout.pages[page]) {
      if (part.image != null) continue;
      final text = layout.painter(part.paragraph, color: textColor);
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, part.top, size.width, part.height));
      if (highlight case ((final first, final start), (final last, final end))
          when part.paragraph >= first && part.paragraph <= last) {
        final from = part.paragraph == first
            ? start.clamp(part.start, part.end)
            : part.start;
        final to = part.paragraph == last
            ? end.clamp(part.start, part.end)
            : part.end;
        if (from < to) {
          final paint = Paint()..color = matchColor;
          for (final box in text.getBoxesForSelection(
            TextSelection(baseOffset: from, extentOffset: to),
          )) {
            canvas.drawRect(
              box.toRect().translate(0, part.top - part.skip),
              paint,
            );
          }
        }
      }
      text.paint(canvas, Offset(0, part.top - part.skip));
      canvas.restore();
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(SheetPainter old) =>
      layout != old.layout ||
      page != old.page ||
      highlight != old.highlight ||
      textColor != old.textColor ||
      matchColor != old.matchColor;
}
