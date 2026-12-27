import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/version_check.dart';
import 'package:headspace_voice/reading_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('compares numeric versions without release date or build', () {
    expect(newerVersion('0.5.9+19', '0.5.10_01.01.27'), '0.5.10');
    expect(newerVersion('0.5.1', '0.5.1_25.12.26'), isNull);
    expect(newerVersion('0.5.1', '0.4.99_25.12.26'), isNull);
    expect(() => newerVersion('0.5.1', 'invalid'), throwsFormatException);
  });

  for (final theme in ReadingTheme.values) {
    testWidgets('version dialog and retry in ${theme.name}', (tester) async {
      appTheme.value = theme;
      addTearDown(() => appTheme.value = ReadingTheme.cream);
      await tester.binding.setSurfaceSize(const Size(320, 570));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var calls = 0;
      final updates = UpdateCheck(
        fetch: () async => switch (++calls) {
          1 => 'invalid',
          2 => '0.5.0_25.12.26',
          _ => '0.5.2_26.12.26',
        },
      );
      String? opened;
      const channel = MethodChannel('books');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        opened = call.method;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VersionButton(installed: '0.5.1', updates: updates),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byType(VersionButton));
      await tap(find.text('Повторить'));
      expect(
        find.text('Установлена последняя версия приложения.'),
        findsOneWidget,
      );
      expect(
        find.image(const AssetImage('assets/working_cat.png')),
        findsOneWidget,
      );
      await tap(find.text('Закрыть'));
      await tap(find.textContaining('Обновлений нет'));
      expect(
        find.image(const AssetImage('assets/yarn_cat.png')),
        findsOneWidget,
      );
      await tap(find.text('Открыть GitHub Releases'));
      expect(opened, 'openReleases');
      await tap(find.text('Закрыть'));
      expect(find.textContaining('Доступна 0.5.2'), findsOneWidget);
    });
  }
}
