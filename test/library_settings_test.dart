import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const channel = MethodChannel('books');
  late Map<String, dynamic> prefs;
  late List<String> calls;

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    calls = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      switch (call.method) {
        case 'preferences':
          if (call.arguments != null) prefs = jsonDecode(call.arguments);
          return jsonEncode(prefs);
        case 'list':
          return ['a/Я.txt', 'b/А.txt', 'c/Б.txt'];
        case 'descriptions':
          return {'a': '{"Автор":"Анна"}', 'b': '{"Автор":"Ян"}'};
        case 'libraryInfo':
          return {
            'a': [1, 1, 1, 1],
            'b': [1, 2, 3, 1],
            'c': [1, 3, 2, 1],
          };
        case 'libraryCache':
          return calls.contains('clearLibraryCache') ? 0 : 2048;
        case 'pickSource':
          return 'file.txt';
        case 'deleteSource':
          throw PlatformException(code: 'mismatch', message: 'Файл отличается');
      }
      return null;
    });
    await tester.pumpWidget(const HeadspaceApp());
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  for (final option in {
    'added': 'БАЯ',
    'read': 'АБЯ',
    'title': 'АБЯ',
    'author': 'ЯАБ',
  }.entries) {
    testWidgets('Порядок книг на полке и главной: ${option.key}', (
      tester,
    ) async {
      prefs = {'librarySort': option.key};
      await start(tester);
      for (final axis in [Axis.horizontal, Axis.vertical]) {
        if (axis == Axis.vertical) await tap(tester, 'Неразобранное');
        final positions = [
          for (final letter in option.value.split(''))
            tester.getTopLeft(find.text(letter).last),
        ];
        final values = positions
            .map((p) => axis == Axis.horizontal ? p.dx : p.dy)
            .toList();
        expect(values[0], lessThan(values[1]));
        expect(values[1], lessThan(values[2]));
      }
    });
  }

  testWidgets('Сохранение параметров, очистка и отмена импорта', (
    tester,
  ) async {
    prefs = {'family': 'serif'};
    await start(tester);
    for (final label in [
      'Настройки',
      'Моя библиотека',
      'При удалении книги',
      'Вместе с исходным файлом',
      'Сортировка по умолчанию',
      'По автору',
    ]) {
      await tap(tester, label);
    }
    expect(prefs, {
      'family': 'serif',
      'deleteOriginal': true,
      'librarySort': 'author',
    });
    expect(find.text('2 КБ'), findsOneWidget);
    await tap(tester, 'Очистить кэш');
    expect(find.text('0 КБ'), findsOneWidget);
    await tap(tester, 'Импорт');
    await tap(tester, 'Отмена');
    expect(calls, isNot(contains('importLibrary')));
    await tap(tester, 'Экспорт');
    expect(calls, contains('exportLibrary'));
  });

  testWidgets('Отказ Android не удаляет локальную копию', (tester) async {
    prefs = {'deleteOriginal': true};
    await start(tester);
    await tap(tester, 'Неразобранное');
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    await tap(tester, 'Выбрать файл');
    expect(find.textContaining('file.txt'), findsOneWidget);
    await tap(tester, 'Удалить');
    expect(calls, contains('deleteSource'));
    expect(calls, isNot(contains('delete')));
    expect(find.text('Файл отличается'), findsOneWidget);
  });
}
