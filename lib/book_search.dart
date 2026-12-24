import 'dart:typed_data';

/// Maps whole-book search offsets back to the reader's paragraph coordinates.
/// (Преобразует смещения в общем тексте книги в координаты абзацев читалки.)
class BookSearch {
  final String text;
  final Uint32List starts;

  BookSearch(List<String> paragraphs)
    : text = paragraphs.join('\n'),
      starts = Uint32List(paragraphs.length) {
    for (var i = 1; i < starts.length; i++) {
      starts[i] = starts[i - 1] + paragraphs[i - 1].length + 1;
    }
  }

  (int, int) position(int offset) {
    var low = 0, high = starts.length;
    while (low + 1 < high) {
      final mid = (low + high) ~/ 2;
      if (starts[mid] <= offset) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return (low, offset - starts[low]);
  }

  // Store pairs of exclusive-end ranges without retaining Match objects.
  static Uint32List find((String, String) input) {
    final (text, query) = input;
    if (query.trim().isEmpty) return Uint32List(0);
    final pattern = query
        .trim()
        .split(RegExp(r'\s+'))
        .map(RegExp.escape)
        .join(r'\s+');
    final regex = RegExp(pattern, caseSensitive: false, unicode: true);
    var offsets = Uint32List(128);
    var used = 0;
    for (final match in regex.allMatches(text)) {
      if (used == offsets.length) {
        offsets = Uint32List(used * 2)..setAll(0, offsets);
      }
      offsets[used++] = match.start;
      offsets[used++] = match.end;
    }
    return Uint32List.sublistView(offsets, 0, used);
  }
}
