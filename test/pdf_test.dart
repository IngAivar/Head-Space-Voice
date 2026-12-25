import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/pdf_view.dart';
import 'package:headspace_voice/pagination.dart';
import 'package:headspace_voice/reader.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Normalize Russian prose and distinguish scans', () {
    expect(cleanPdfText('Тексто-\nвый\n  слой PDF'), 'Текстовый слой PDF');
    expect(hasReadableText('Кириллица'), isTrue);
    expect(hasReadableText(' \n\t'), isFalse);
  });
  const channel = MethodChannel('books');
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
  final quotes = <String>[];
  final actions = <MethodCall>[];
  var saved = '4:0';
  var detailed = 0;
  var scan = false;
  String preferences = '{}';
  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    saved = '4:0';
    detailed = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      switch (call.method) {
        case 'preferences':
          if (call.arguments != null) preferences = call.arguments as String;
          return preferences;
        case 'quotes':
          return quotes;
        case 'addQuote':
          expect(call.arguments['id'], 'a');
          quotes.add(call.arguments['text']);
          return null;
        case 'translate':
        case 'dictionary':
          actions.add(call);
          return null;
        case 'open':
          return 10;
        case 'position':
          return saved;
        case 'save':
          saved = call.arguments['point'] as String;
          return null;
        case 'fontSize':
          return 18;
        case 'pdfText':
          return List.generate(
            10,
            (i) => scan ? '' : 'Лист ${i + 1} ${'Книга ' * 120}',
          );
        case 'page':
          if (call.arguments['detailed'] == true) detailed++;
          return png;
      }
      return null;
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: Reader(id: 'a', title: 'PDF'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Fifth PDF page survives reflow, resize and switching back', (
    tester,
  ) async {
    scan = false;
    await start(tester);
    expect(find.text('Стр. 5 из 10'), findsOneWidget);
    final aa = tester.getCenter(find.text('Aa'));
    final mode = tester.getCenter(find.byTooltip('Вид документа'));
    expect(mode.dx, lessThan(aa.dx));
    expect(tester.widget<Text>(find.text('Aa')).style!.color, Colors.grey);
    await tester.tap(find.text('Aa'));
    await tester.pumpAndSettle();
    expect(find.text('Размер шрифта сейчас недоступен'), findsOneWidget);
    expect(
      find.text(
        'В оригинале PDF размер шрифта изменить нельзя. Переключитесь в режим чтения, чтобы настроить шрифт.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Понятно'));
    await tester.pumpAndSettle();
    Future<void> press(String label) async {
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
    }

    Future<void> choose(String from, String to) async {
      await press('Вид документа');
      final options = tester.widgetList<CheckedPopupMenuItem<String>>(
        find.byType(CheckedPopupMenuItem<String>),
      );
      expect(options.length, 3);
      expect(options.singleWhere((o) => o.checked).value, from);
      await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, to));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('Aa')), aa);
      expect(tester.getCenter(find.byTooltip('Вид документа')), mode);
    }

    await choose('PDF без полей', 'PDF с полями');
    await tester.tap(find.text('Aa'));
    await tester.pumpAndSettle();
    expect(find.text('Размер шрифта сейчас недоступен'), findsOneWidget);
    await tester.tap(find.text('Понятно'));
    await tester.pumpAndSettle();
    await choose('PDF с полями', 'Текст книги');
    expect(tester.getCenter(find.text('Aa')), aa);
    expect(tester.getCenter(find.byTooltip('Вид документа')), mode);
    await press('Следующая страница');
    final anchor = saved;
    expect(anchor, startsWith('4:'));
    expect(anchor, isNot('4:0'));
    final before = tester.widget<Text>(find.textContaining('Стр.')).data;
    await press('Размер текста');
    for (final theme in ['Сепия', 'Белая', 'Тёмная']) {
      await press(theme);
      expect(jsonDecode(preferences)['theme'], theme);
      expect(tester.widget<Text>(find.textContaining('Стр.')).data, before);
      expect(saved, anchor);
    }
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
      const Color(0xff202124),
    );
    expect(
      tester.widget<AppBar>(find.byType(AppBar)).backgroundColor,
      const Color(0xff292a2e),
    );
    final paints = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<SheetPainter>();
    expect(paints.first.textColor, const Color(0xffe6dfd3));
    await tester.tap(find.text('14'));
    await tester.pumpAndSettle();
    final location = tester.widget<Text>(find.textContaining('Стр.')).data!;
    await choose('Текст книги', 'PDF без полей');
    expect(find.text('Стр. 5 из 10'), findsOneWidget);
    await choose('PDF без полей', 'Текст книги');
    expect(find.text(location), findsOneWidget);
    expect(saved, anchor);
    await tester.pumpWidget(
      const MaterialApp(
        home: Reader(key: ValueKey('other'), id: 'b', title: 'Другая книга'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<AppBar>(find.byType(AppBar)).backgroundColor,
      const Color(0xff292a2e),
    );
    await press('Тема чтения');
    await press('Тёплая кремовая');
    expect(jsonDecode(preferences)['theme'], 'Тёплая кремовая');
  });

  testWidgets('Редактор недоступен во всех режимах PDF', (tester) async {
    scan = false;
    await start(tester);
    final editor = find.byTooltip('Редактировать текст');
    expect(editor, findsNothing);
    for (final mode in ['PDF с полями', 'Текст книги', 'PDF без полей']) {
      await tester.tap(find.byTooltip('Вид документа'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, mode));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Следующая страница'), findsOneWidget);
      expect(editor, findsNothing);
    }
  });

  testWidgets('Переходы по совпадениям на одной странице и возврат к списку', (
    tester,
  ) async {
    scan = false;
    await start(tester);
    Future<void> tap(String tooltip) async {
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
    }

    await tap('Вид документа');
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Текст книги'),
    );
    await tester.pumpAndSettle();
    await tap('Поиск по книге');
    await tester.enterText(find.byType(TextField), 'кНИга');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Совпадений: 1200'), findsOneWidget);
    await tester.tap(find.text('Страница 1').first);
    await tester.pumpAndSettle();
    expect(find.text('1 из 1200'), findsOneWidget);
    final sheet = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is SheetPainter,
    );
    (Place, Place)? highlight() =>
        (tester.widget<CustomPaint>(sheet.first).painter as SheetPainter)
            .highlight;
    expect(highlight(), ((0, 7), (0, 12)));
    await tap('Следующее совпадение');
    expect(highlight(), ((0, 13), (0, 18)));
    await tap('Предыдущее совпадение');
    expect(highlight(), ((0, 7), (0, 12)));
    await tap('Результаты поиска');
    expect(find.text('кНИга'), findsOneWidget);
    await tester.tap(find.text('Страница 1').first);
    await tester.pumpAndSettle();
    await tap('Закрыть поиск');
    expect(highlight(), isNull);
  });

  testWidgets('Выделение и действия над текстом PDF', (tester) async {
    scan = false;
    await start(tester);
    await tester.tap(find.byTooltip('Вид документа'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Текст книги'),
    );
    await tester.pumpAndSettle();
    final sheet = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is SheetPainter,
    );
    final painter =
        tester.widget<CustomPaint>(sheet.first).painter as SheetPainter;
    final fragment = painter.layout.pages[painter.page].first;
    final paragraph = painter.layout.painter(fragment.paragraph);
    final origin =
        tester.getTopLeft(sheet.first) +
        Offset(0, fragment.top - fragment.skip);
    Offset spot(int index) =>
        origin +
        paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: index, extentOffset: index + 1),
            )
            .first
            .toRect()
            .center;
    final first = spot(1);
    final last = spot(8);
    paragraph.dispose();
    Future<void> select(String label) async {
      final drag = await tester.startGesture(first);
      await tester.pump(const Duration(milliseconds: 650));
      await drag.moveTo(last);
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.text('Копировать'), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await select('Перевод');
    await select('Словарь');
    expect(actions.map((a) => a.method), ['translate', 'dictionary']);
    for (final a in actions) {
      expect(a.arguments['text'], 'Лист 5 Книга');
    }
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      },
    );
    await select('Копировать');
    expect(copied, 'Лист 5 Книга');
    await select('Цитата');
    expect(quotes, ['Лист 5 Книга']);
    await tester.tap(find.text('PDF'));
    await tester.pumpAndSettle();
    expect(find.text('Цитаты'), findsOneWidget);
    expect(find.text('Лист 5 Книга'), findsOneWidget);
  });

  testWidgets('Scan keeps the original open', (tester) async {
    scan = true;
    await start(tester);
    await tester.tap(find.byTooltip('Вид документа'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Текст книги'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('К оригиналу'));
    await tester.pumpAndSettle();
    expect(find.text('Стр. 5 из 10'), findsOneWidget);
    await tester.tap(find.text('Aa'));
    await tester.pumpAndSettle();
    expect(find.textContaining('нет доступного текста'), findsOneWidget);
    expect(find.textContaining('Переключитесь в режим чтения'), findsNothing);
    expect(saved, '4:0');
  });

  testWidgets('Pinch requests a sharper raster and keeps the original page', (
    tester,
  ) async {
    await start(tester);
    final a = await tester.startGesture(const Offset(125, 260), pointer: 1);
    final b = await tester.startGesture(const Offset(195, 260), pointer: 2);
    for (var i = 0; i < 6; i++) {
      await a.moveBy(const Offset(-9, -5));
      await b.moveBy(const Offset(9, 5));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(detailed, 1);
    expect(saved, '4:0');
    await tester.drag(
      find.byType(InteractiveViewer).first,
      const Offset(-180, 0),
    );
    await tester.pumpAndSettle();
    expect(saved, '4:0');
  });
}
