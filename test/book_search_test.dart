import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/book_search.dart';

void main() {
  test('Каждое совпадение учитывается отдельно, знаки запроса буквальные', () {
    final book = BookSearch(['Лес. лес. лес!']);
    expect(BookSearch.find((book.text, ' ЛЕС. ')), [0, 4, 5, 9]);
    expect(BookSearch.find((book.text, '   ')), isEmpty);
    expect(BookSearch.find((book.text, 'поле')), isEmpty);
  });

  test('Фраза через границу абзацев сохраняет исходные смещения', () {
    final book = BookSearch(['🌙 Вот  она', '  Луна за окном']);
    final offsets = BookSearch.find((book.text, 'вот она луна'));
    expect(book.position(offsets.first), (0, 3));
    expect(book.position(offsets.last), (1, 6));
  });

  test('Частый запрос сохраняет все вхождения', () {
    final hits = BookSearch.find(('лес ' * 1000, 'лес'));
    expect(hits.length, 2000);
    expect(hits.last, 3999);
  });
}
