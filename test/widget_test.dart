import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/main.dart';

void main() {
  testWidgets('Загрузка, отмена и добавление книги', (tester) async {
    final books = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async => call.method == 'list' ? books : null,
    );
    await tester.pumpWidget(const MaterialApp(home: Library()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить книгу'));
    await tester.pumpAndSettle();
    expect(find.text('Добавьте первую книгу'), findsOneWidget);
    books.add('Война и мир.fb2');
    await tester.tap(find.text('Добавить книгу'));
    await tester.pumpAndSettle();
    expect(find.text('Война и мир'), findsOneWidget);
    expect(find.text('FB2'), findsOneWidget);
  });
}

