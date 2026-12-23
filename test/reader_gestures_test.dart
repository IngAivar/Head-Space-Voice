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

  testWidgets('Reader taps, swipe, bounds, progress preview and undo', (
    tester,
  ) async {
    final saves = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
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
    final left = rect.centerLeft + const Offset(48, 0);
    final right = rect.centerRight - const Offset(48, 0);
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
    final drag = await tester.startGesture(
      track.centerRight - const Offset(10, 0),
    );
    await drag.moveTo(track.center);
    await tester.pump();
    await drag.moveTo(track.centerLeft + const Offset(2, 0));
    await tester.pump();
    expect(find.text('Страница 1'), findsOneWidget);
    expect(saves.length, 4);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reading-preview')), findsNothing);
    expect(saves.last, '0:0');
    await tester.tap(find.byTooltip('Вернуться к месту чтения'));
    await tester.pumpAndSettle();
    expect(saves.last, '2:0');
  });
}
