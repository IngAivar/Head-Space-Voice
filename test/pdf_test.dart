import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/pdf_view.dart';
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
  var saved = '4:0';
  var detailed = 0;
  var scan = false;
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
    expect(find.text('Aa'), findsNothing);
    Future<void> press(String label) async {
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
    }

    await press('Режим чтения');
    expect(find.text('Aa'), findsOneWidget);
    await press('Следующая страница');
    final anchor = saved;
    expect(anchor, startsWith('4:'));
    expect(anchor, isNot('4:0'));
    await press('Размер текста');
    await tester.tap(find.text('14'));
    await tester.pumpAndSettle();
    final location = tester.widget<Text>(find.textContaining('Стр.')).data!;
    await press('Оригинал PDF');
    expect(find.text('Стр. 5 из 10'), findsOneWidget);
    await press('Режим чтения');
    expect(find.text(location), findsOneWidget);
    expect(saved, anchor);
  });

  testWidgets('Scan keeps the original open', (tester) async {
    scan = true;
    await start(tester);
    await tester.tap(find.byTooltip('Режим чтения'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('К оригиналу'));
    await tester.pumpAndSettle();
    expect(find.text('Стр. 5 из 10'), findsOneWidget);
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
