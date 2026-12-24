import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/reader.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Preview changes exactly at chapter starts', () {
    const chapters = [(2, 'Начало'), (7, 'Конец')];
    expect(previewTitle(chapters, 1), 'Страница 2');
    expect(previewTitle(chapters, 2), 'Начало');
    expect(previewTitle(chapters, 6), 'Начало');
    expect(previewTitle(chapters, 7), 'Конец');
    expect(previewTitle([], 8), 'Страница 9');
  });

  testWidgets('Закладки сохраняются по книгам, открываются и удаляются', (
    tester,
  ) async {
    final stored = <String, List<String>>{};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        if (call.method == 'open') return 4;
        if (call.method == 'position') return '0:0';
        if (call.method == 'page') throw PlatformException(code: 'test');
        if (call.method == 'bookmarks') {
          final id = call.arguments['id'] as String;
          final points = call.arguments['points'] as List?;
          if (points != null) stored[id] = points.cast<String>();
          return stored[id];
        }
        return null;
      },
    );
    Future<void> open(String id) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Reader(key: ValueKey(id), id: id, title: 'Книга'),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(String tooltip) async {
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
    }

    Future<void> choose(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await open('a');
    await tap('Следующая страница');
    await tap('Добавить закладку');
    await choose('Сохранить');
    expect(stored['a'], ['1:0']);
    expect(find.byTooltip('Убрать закладку'), findsOneWidget);
    await open('b');
    await tap('Закладки');
    expect(find.text('Пока нет закладок'), findsOneWidget);
    Navigator.of(tester.element(find.text('Пока нет закладок'))).pop();
    await tester.pumpAndSettle();
    await open('a');
    await tap('Закладки');
    await tester.tap(find.text('Страница 2'));
    await tester.pumpAndSettle();
    expect(find.text('Стр. 2 из 4'), findsOneWidget);
    await tap('Закладки');
    await tap('Меню закладки');
    await choose('Переименовать');
    await tester.enterText(find.byType(TextFormField), '  Глава: начало  ');
    await choose('Сохранить');
    expect(find.text('Глава: начало'), findsOneWidget);
    Navigator.of(tester.element(find.text('Глава: начало'))).pop();
    await tester.pumpAndSettle();
    await open('b');
    await tap('Добавить закладку');
    await tester.enterText(find.byType(TextFormField), 'Введение');
    await choose('Сохранить');
    await tap('Закладки');
    expect(find.text('Введение'), findsOneWidget);
    await choose('Введение');
    await open('a');
    await tap('Закладки');
    expect(find.text('Глава: начало'), findsOneWidget);
    await tap('Меню закладки');
    await choose('Удалить');
    expect(stored['a'], isEmpty);
    expect(find.text('Пока нет закладок'), findsOneWidget);
  });

  testWidgets('Reader taps, swipe, bounds, progress preview and undo', (
    tester,
  ) async {
    final saves = <String>[];
    final brightness = <double?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        if (call.method == 'brightness') {
          brightness.add(call.arguments as double?);
          return call.arguments == null ? null : 0.65;
        }
        if (call.method == 'open') return 3;
        if (call.method == 'position') return '0:0';
        if (call.method == 'save') saves.add(call.arguments['point'] as String);
        if (call.method == 'page') throw PlatformException(code: 'test');
        return null;
      },
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Reader(id: 'test', title: 'Тест'),
      ),
    );
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byType(PageView));
    await tester.tap(find.text('Тест'));
    await tester.pumpAndSettle();
    expect(find.text('Полное название'), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      'Тест',
    );
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Полное название'), findsNothing);
    final left = rect.centerLeft + const Offset(48, 0);
    final right = rect.centerRight - const Offset(48, 0);
    await tester.dragFrom(rect.center, const Offset(0, -100));
    await tester.dragFrom(right, const Offset(0, 100));
    expect(brightness, isEmpty);
    final swipe = await tester.startGesture(left);
    await swipe.moveBy(const Offset(0, -100));
    expect(brightness, isNotEmpty);
    expect(brightness, everyElement(isPositive));
    await tester.pumpAndSettle();
    expect(find.text('65%'), findsOneWidget);
    final sun = tester.getCenter(find.byIcon(Icons.wb_sunny_rounded));
    final percent = tester.getCenter(find.text('65%'));
    expect(sun.dx, lessThan(rect.left + rect.width / 3));
    expect(sun.dx, closeTo(percent.dx, 1));
    expect(sun.dy, lessThan(percent.dy));
    await swipe.up();
    await tester.pumpAndSettle();
    expect(find.text('65%'), findsNothing);
    brightness.clear();
    await tester.dragFrom(left, const Offset(0, 100));
    expect(brightness, isNotEmpty);
    expect(brightness, everyElement(isNegative));
    brightness.clear();
    Future<void> tap(Offset at) async {
      await tester.tapAt(at);
      await tester.pumpAndSettle();
    }

    await tap(left);
    expect(find.text('Aa'), findsOneWidget);
    await tap(rect.center);
    expect(find.byKey(const ValueKey('reader-footer')), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byTooltip('Следующая страница'), findsNothing);
    await tap(rect.center);
    expect(find.byKey(const ValueKey('reader-footer')), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    await tester.longPressAt(right);
    await tester.pumpAndSettle();
    expect(saves, isEmpty);
    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    await tester.tapAt(right);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(controller.page, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    await tester.tapAt(left);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(controller.page, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    await tester.dragFrom(right, Offset(-rect.width * .65, 0));
    await tester.pumpAndSettle();
    expect(saves, ['1:0', '0:0', '1:0']);
    await tap(right);
    await tap(right);
    expect(saves.length, 4);
    final track = tester.getRect(find.bySemanticsLabel('Прогресс чтения'));
    final cancelled = await tester.startGesture(
      track.centerRight - const Offset(10, 0),
    );
    await cancelled.moveTo(track.center);
    await tester.pump();
    expect(controller.page, 1);
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(controller.page, 2);
    expect(saves.length, 4);
    final drag = await tester.startGesture(
      track.centerRight - const Offset(10, 0),
    );
    await drag.moveTo(track.center);
    await tester.pump();
    expect(controller.page, 1);
    await drag.moveTo(track.centerLeft + const Offset(2, 0));
    await tester.pump();
    expect(find.text('Страница 1'), findsOneWidget);
    expect(controller.page, 0);
    expect(saves.length, 4);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reading-preview')), findsNothing);
    expect(saves.last, '0:0');
    expect(saves.length, 5);
    await tester.tap(find.byTooltip('Вернуться к месту чтения'));
    await tester.pumpAndSettle();
    expect(saves.last, '2:0');
    expect(brightness, isEmpty);
    await tester.pumpWidget(const SizedBox());
    expect(brightness, [null]);
  });
}
