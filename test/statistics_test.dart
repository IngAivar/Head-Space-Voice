import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/main.dart';

void main() {
  const data = {
    '2025-12-27': '{"a":{"seconds":600,"pages":9}}',
    '2025-12-31': '{"a":{"seconds":120,"pages":2,"finished":true}}',
    '2026-01-01': '{"a":{"seconds":60,"pages":1,"finished":true}}',
    '2026-01-02': '{"b":{"seconds":90,"pages":3,"finished":true}}',
  };
  final now = DateTime(2026, 1, 3);
  test('Неделя через Новый год, серия и однократное завершение копии', () {
    final s = ReadingSummary(data, {'a': 'Романы'}, 0, now);
    expect(s.seconds, 270);
    expect(s.previous, 600);
    expect(s.pages, 6);
    expect(s.streak, 3);
    expect(s.annual, {'b'});
    expect(s.finished, {'a', 'b'});
    expect(s.bars['Ср'], 120);
    expect(s.shelves, {'Романы': 180, 'Другие': 90});
    expect(s.elapsedDays, 6);
  });
  test('Месяц, год и вся история', () {
    for (final period in [1, 2]) {
      final s = ReadingSummary(data, {}, period, now);
      expect(s.seconds, 150);
      expect(s.previous, 720);
      expect(s.finished, {'b'});
    }
    final all = ReadingSummary(data, {}, 3, DateTime(2026, 1, 4));
    expect(all.bars, {'2025': 720, '2026': 150});
    expect(all.streak, 0);
    expect(all.record, 3);
  });
}
