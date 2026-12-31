import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/main.dart' as app;
import 'package:headspace_voice/reading_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Приветствие открывает библиотеку без возврата и не повторяется',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(() => appTheme.value = ReadingTheme.cream);
      var starts = 0;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('books'),
        (call) async {
          if (call.method == 'firstLaunch') return starts++ == 0;
          if (call.method == 'preferences') {
            return '{"theme":"${ReadingTheme.dark.label}"}';
          }
          return null;
        },
      );
      await app.main();
      await t.pumpAndSettle();
      expect(find.text('Добро пожаловать!'), findsOneWidget);
      expect(find.byType(app.Library), findsNothing);
      expect(
        t.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        ReadingTheme.dark.page,
      );
      await t.tap(find.text('Перейти в библиотеку'));
      await t.pumpAndSettle();
      expect(find.byType(app.Library), findsOneWidget);
      expect(Navigator.canPop(t.element(find.byType(app.Library))), isFalse);
      await t.pumpWidget(const SizedBox());
      await app.main();
      await t.pumpAndSettle();
      expect(find.byType(app.Library), findsOneWidget);
      expect(find.text('Добро пожаловать!'), findsNothing);
    },
  );
}
