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
    books.add('id/Война / мир. Том 1.FB2');
    await tester.tap(find.text('Добавить книгу'));
    await tester.pumpAndSettle();
    expect(find.text('Война / мир. Том 1'), findsOneWidget);
    expect(find.text('FB2'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.book_outlined));
    await tester.pumpAndSettle();
    expect(find.text('О книге'), findsOneWidget);
    expect(find.byIcon(Icons.book_outlined), findsNWidgets(2));
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.book_outlined), findsOneWidget);
  });
  testWidgets('Копирование и удаление требуют подтверждения', (tester) async {
    final books = ['id/Детство.epub'];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        switch (call.method) {
          case 'list':
            return books;
          case 'add':
            return 'id';
          case 'copy':
            expect(call.arguments, 'id');
            books.add('id-1/Детство (1).epub');
          case 'delete':
            expect(call.arguments, 'id-1');
            books.removeLast();
        }
        return null;
      },
    );
    await tester.pumpWidget(const MaterialApp(home: Library()));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Добавить книгу'));
    await tap(find.text('Отмена'));
    expect(books, hasLength(1));
    await tap(find.text('Добавить книгу'));
    await tap(find.text('Добавить копию'));
    expect(find.text('Детство (1)'), findsOneWidget);
    await tap(find.byTooltip('Удалить книгу').last);
    await tap(find.text('Отмена'));
    expect(books, hasLength(2));
    await tap(find.byTooltip('Удалить книгу').last);
    await tap(find.text('Удалить'));
    expect(books, ['id/Детство.epub']);
    expect(find.text('Детство (1)'), findsNothing);
  });
  testWidgets('Ошибка чтения и возврат в библиотеку', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        if (call.method == 'incoming') return null;
        if (call.method == 'list') return ['id/Тест.pdf'];
        throw PlatformException(code: 'open');
      },
    );
    await tester.pumpWidget(const MaterialApp(home: Library()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Тест'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Не удалось открыть книгу'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Ваша библиотека'), findsOneWidget);
  });
}
