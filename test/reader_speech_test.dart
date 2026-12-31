import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/main.dart' show BookDetails;
import 'package:headspace_voice/pagination.dart';
import 'package:headspace_voice/reader.dart';
import 'package:headspace_voice/reading_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in ReadingTheme.values) {
    testWidgets('Фон читалки до загрузки настроек — ${theme.label}', (t) async {
      final previous = currentTheme;
      addTearDown(() => appTheme.value = previous);
      appTheme.value = theme;
      final pending = Completer<String>();
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('books'),
        (call) async => call.method == 'preferences' ? pending.future : null,
      );
      await t.pumpWidget(
        MaterialApp(
          theme: theme.material,
          home: const Reader(id: 'test', title: 'Книга'),
        ),
      );
      for (final ms in [0, 100, 300]) {
        await t.pump(Duration(milliseconds: ms));
        expect(
          t.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          theme.page,
        );
      }
    });
  }

  test('Подсветка сохраняет контраст текста во всех темах', () {
    for (final theme in ReadingTheme.values) {
      final a = theme.text.computeLuminance() + 0.05;
      final b = theme.narration.computeLuminance() + 0.05;
      expect(a > b ? a / b : b / a, greaterThan(4.5), reason: theme.name);
      expect(theme.narration, isNot(theme.page));
    }
  });

  final spoken = <Map>[];
  final actions = <MethodCall>[];
  late Completer<int> response;
  var saved = '';
  var stopped = 0;
  Future<void> tap(WidgetTester t, String label) async {
    await t.tap(find.byTooltip(label));
    await t.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester t, {
    bool fail = false,
    String? fromDetails,
  }) async {
    spoken.clear();
    actions.clear();
    stopped = 0;
    saved = fromDetails ?? '1:0';
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(() => appTheme.value = ReadingTheme.cream);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('books'), (
      call,
    ) async {
      switch (call.method) {
        case 'preferences':
          return jsonEncode({'theme': currentTheme.label});
        case 'open':
          return 4;
        case 'position':
          return saved;
        case 'page':
          return base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          );
        case 'save':
          saved = call.arguments['point'];
          return null;
        case 'pdfText':
          return [
            'Начало книги.',
            'Солнце светит. Птицы поют!',
            '',
            'Последний абзац.',
          ];
      }
      return null;
    });
    messenger.setMockMethodCallHandler(const MethodChannel('speech'), (
      call,
    ) async {
      actions.add(call);
      if (call.method == 'voices') {
        return [
          for (final installed in [true, false])
            {
              'name': installed ? 'Анна' : 'Иван',
              'installed':
                  installed || actions.any((a) => a.method == 'install'),
              'group': installed ? 'Русский' : 'Итальянский',
              'gender': '',
              'chosen': false,
            },
        ];
      }
      if (call.method == 'speak') {
        if (fail) {
          throw PlatformException(code: 'speech', message: 'Нет голоса');
        }
        spoken.add(call.arguments);
        response = Completer<int>();
        return response.future;
      }
      if (call.method == 'stop') stopped++;
      return 7;
    });
    if (fromDetails != null) {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: BookDetails(
            id: 'test',
            title: 'Книга',
            format: 'PDF',
            cover: Future.value(null),
            saved: const {},
            shelves: const {},
            onSaved: (_, _) {},
            onDelete: () async => false,
          ),
        ),
      );
      await t.pumpAndSettle();
      final read = find.text(saved == '0:0' ? 'Читать' : 'Продолжить');
      expect(
        t.getCenter(find.byTooltip('Читать вслух')).dx,
        lessThan(t.getCenter(read).dx),
      );
      await tap(t, 'Читать вслух');
      return;
    }
    await t.pumpWidget(
      const MaterialApp(
        home: Reader(id: 'test', title: 'Книга'),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byTooltip('Читать вслух'), findsNothing);
    await tap(t, 'Вид документа');
    await t.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Текст книги'),
    );
    await t.pumpAndSettle();
    await tap(t, 'Читать вслух');
  }

  for (final point in ['0:0', '1:0']) {
    testWidgets('О книге запускает плеер с позиции $point в PDF', (t) async {
      await open(t, fromDetails: point);
      expect(
        spoken.single['text'],
        point == '0:0' ? 'Начало книги.' : 'Солнце светит.',
      );
      expect(find.byTooltip('Пауза'), findsOneWidget);
      await tap(t, 'Остановить озвучку');
      expect(spoken, hasLength(1));
    });
  }

  testWidgets('Проба и выбор голоса сохраняют позицию диктора', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await open(t);
    await tap(t, 'Голос диктора');
    expect(find.text('Русский'), findsOneWidget);
    await tap(t, 'Прослушать пример');
    expect(actions.last.method, 'preview');
    expect(actions.last.arguments['text'], 'Солнце светит.');
    await t.tap(find.text('Анна'));
    await t.pumpAndSettle();
    expect(actions.last.method, 'choose');
    expect(actions.last.arguments['name'], 'Анна');
    await tap(t, 'Готово');
    expect(spoken.last['text'], 'светит.');
  });

  testWidgets('Загрузка голоса не снимает паузу', (t) async {
    await open(t);
    await tap(t, 'Пауза');
    await tap(t, 'Голос диктора');
    expect(find.text('Иван'), findsNothing);
    expect(find.text('Итальянский'), findsNothing);
    await t.tap(find.text('Установить язык'));
    await t.pumpAndSettle();
    expect(actions.last.method, 'install');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('Итальянский'), findsOneWidget);
    expect(find.text('Иван'), findsOneWidget);
    await tap(t, 'Готово');
    expect(spoken, hasLength(1));
    expect(find.byTooltip('Продолжить озвучку'), findsOneWidget);
  });

  testWidgets(
    'Начало на открытой странице, подсветка, пропуск скана, завершение',
    (t) async {
      appTheme.value = ReadingTheme.dark;
      await open(t);
      expect(spoken.single['text'], 'Солнце светит.');
      expect(spoken.first['language'], 'ru-RU');
      final painter = t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<SheetPainter>()
          .first;
      expect(painter.highlight, ((1, 0), (1, 14)));
      expect(painter.matchColor, ReadingTheme.dark.narration);
      response.complete(-1);
      await t.pumpAndSettle();
      expect(spoken.last['text'], 'Птицы поют!');
      response.complete(-1);
      await t.pumpAndSettle();
      expect(spoken.last['text'], 'Последний абзац.');
      expect(saved, '3:0');
      expect(find.text('Стр. 4 из 4'), findsOneWidget);
      response.complete(-1);
      await t.pumpAndSettle();
      expect(stopped, 1);
      expect(find.byTooltip('Пауза'), findsNothing);
    },
  );

  testWidgets('Пауза, скорость, переходы и устаревшие ответы', (t) async {
    await open(t);
    final first = response;
    await tap(t, 'Пауза');
    first.complete(-1);
    await t.pumpAndSettle();
    expect(spoken.length, 1);
    await tap(t, 'Скорость речи');
    await t.tap(find.widgetWithText(CheckedPopupMenuItem<double>, '1.5×'));
    await t.pumpAndSettle();
    await tap(t, 'Продолжить озвучку');
    expect(spoken.last['text'], 'светит.');
    expect(spoken.last['speed'], 1.5);
    await tap(t, 'Следующий абзац');
    expect(spoken.last['text'], 'Последний абзац.');
    await tap(t, 'Предыдущий абзац');
    expect(spoken.last['text'], 'Солнце светит.');
    await tap(t, 'Остановить озвучку');
    response.complete(-1);
    await t.pumpAndSettle();
    expect(stopped, 1);
    expect(spoken.length, 4);
  });

  Future<void> browse(WidgetTester t, {bool back = false}) async {
    if (back) {
      await t.drag(find.byType(PageView), const Offset(260, 0));
    } else {
      await t.tapAt(const Offset(290, 260));
    }
    await t.pumpAndSettle();
  }

  Future<void> choose(WidgetTester t, String label) async {
    await t.tap(find.text(label));
    await t.pumpAndSettle();
  }

  testWidgets('Свайп не прерывает речь, плашка следует за диктором', (t) async {
    await open(t);
    await browse(t, back: true);
    expect(find.text('Диктор: 1 стр. →'), findsOneWidget);
    expect(stopped, 0);
    response.complete(-1);
    await t.pumpAndSettle();
    expect(spoken.last['text'], 'Птицы поют!');
    response.complete(-1);
    await t.pumpAndSettle();
    expect(saved, '0:0');
    expect(find.text('Стр. 1 из 4'), findsOneWidget);
    await choose(t, 'Диктор: 3 стр. →');
    expect(saved, '3:0');
    expect(find.textContaining('Диктор:'), findsNothing);
    expect(spoken.length, 3);
    expect(stopped, 0);
  });

  testWidgets('Тапы вперёд и перенос озвучки на текущую страницу', (t) async {
    await open(t);
    await browse(t);
    await browse(t);
    expect(find.text('← Диктор: 2 стр.'), findsOneWidget);
    expect(spoken.length, 1);
    await tap(t, 'Предыдущий абзац');
    await choose(t, 'Читать с текущей страницы');
    expect(spoken.last['text'], 'Последний абзац.');
    expect(find.textContaining('Диктор:'), findsNothing);
    expect(saved, '3:0');
  });

  testWidgets('Возврат к диктору продолжает фразу без перемотки', (t) async {
    await open(t);
    await browse(t);
    await tap(t, 'Следующий абзац');
    await choose(t, 'Вернуться к диктору');
    expect(saved, '1:0');
    expect(spoken.last['text'], 'светит.');
    expect(find.textContaining('Диктор:'), findsNothing);
  });

  for (final paused in [true, false]) {
    testWidgets('Отмена сохраняет страницу и состояние паузы $paused', (
      t,
    ) async {
      await open(t);
      if (paused) await tap(t, 'Пауза');
      await browse(t);
      await tap(t, 'Следующий абзац');
      await choose(t, 'Отмена');
      expect(saved, '2:0');
      expect(find.text('← Диктор: 1 стр.'), findsOneWidget);
      expect(
        find.byTooltip(paused ? 'Продолжить озвучку' : 'Пауза'),
        findsOneWidget,
      );
      expect(spoken.length, paused ? 1 : 2);
      if (!paused) expect(spoken.last['text'], 'светит.');
    });
  }

  testWidgets('Нет системного голоса', (t) async {
    await open(t, fail: true);
    expect(find.text('Нет голоса'), findsOneWidget);
    expect(find.byTooltip('Пауза'), findsNothing);
  });
}
