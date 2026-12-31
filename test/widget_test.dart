import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/main.dart';
import 'package:headspace_voice/reading_theme.dart';

void main() {
  testWidgets('Заглушки и поиск по библиотеке на узком экране', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        if (call.method == 'list') return ['id/Том.txt', 'other/Книга.pdf'];
        if (call.method == 'libraryInfo') {
          return {
            'id': [128, 1000, 123, 42],
          };
        }
        return null;
      },
    );
    addTearDown(() => appTheme.value = ReadingTheme.cream);
    await tester.pumpWidget(const HeadspaceApp());
    await tester.pumpAndSettle();
    expect(find.text('42% прочитано'), findsOneWidget);
    await tester.tap(find.text('Статистика'));
    await tester.pumpAndSettle();
    expect(find.text('Статистика чтения'), findsOneWidget);
    for (final item in ['Месяц', 'Год', 'Все время', 'Неделя']) {
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
      expect(find.text('0 стр.'), findsOneWidget);
    }
    await tester.tap(find.byTooltip('Цели чтения'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '12');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('0 из 12'), findsOneWidget);
    await tester.tap(find.text('Главная'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    expect(find.text('Синхронизация с облаком'), findsNothing);
    expect(find.text('Импорт и синхронизация'), findsNothing);
    await tester.ensureVisible(find.text('Тема приложения'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Тема приложения'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сепия'));
    await tester.pumpAndSettle();
    expect(find.text('Сепия'), findsOneWidget);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      ReadingTheme.sepia.page,
    );
    await tester.tap(find.text('Тема приложения'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Тёмная'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Тема приложения'))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.text('Главная'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      ReadingTheme.dark.page,
    );
    await tester.tap(find.text('Статистика'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      ReadingTheme.dark.page,
    );
    await tester.tap(find.text('Главная'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'кни');
    await tester.pumpAndSettle();
    expect(find.text('Книга'), findsOneWidget);
    expect(find.text('Том'), findsNothing);
  });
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
    final picker = find.text('Выбрать файл на устройстве');
    expect(picker, findsOneWidget);
    for (final item in [
      'Сканировать ISBN',
      'Облако (Drive/iCloud)',
      'По ссылке',
    ]) {
      expect(find.text(item), findsNothing);
    }
    books.add('id/Война / мир. Том 1.FB2');
    await tester.tap(find.text('Добавить книгу'));
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(find.text('Война / мир. Том 1'), findsOneWidget);
    expect(find.text('FB2'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.book_outlined));
    await tester.pumpAndSettle();
    expect(find.text('О книге'), findsOneWidget);
    expect(find.text('Читать'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.book_outlined), findsOneWidget);
  });
  testWidgets('Добавление из полки сохраняет книгу на открытой полке', (
    tester,
  ) async {
    final saved = <String, String>{};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        switch (call.method) {
          case 'list':
            return saved.isEmpty ? <String>[] : ['id/Роман.txt'];
          case 'descriptions':
            return saved;
          case 'add':
            return {
              'path': '/draft.txt',
              'name': 'Роман.txt',
              'duplicate': false,
            };
          case 'finishImport':
            saved['id'] = call.arguments['json'];
        }
        return null;
      },
    );
    await tester.pumpWidget(const MaterialApp(home: Library()));
    await tester.pumpAndSettle();
    for (final label in [
      'Избранное',
      'Добавить книгу',
      'Загрузить новую книгу',
      'Сохранить',
    ]) {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }
    expect(saved['id'], contains('Избранное'));
    expect(find.text('Роман'), findsOneWidget);
  });

  testWidgets('Импорт сохраняет правки только после подтверждения', (
    tester,
  ) async {
    final saved = <String, String>{};
    int discarded = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        switch (call.method) {
          case 'list':
            return saved.isEmpty ? <String>[] : ['id/Книга.txt'];
          case 'descriptions':
            return saved;
          case 'add':
            return {
              'path': '/draft.pdf',
              'name': 'Книга.pdf',
              'metadata': {
                'Полное название': 'Из файла',
                'Автор': 'Первый автор',
                'Аннотация': 'Описание книги',
              },
              'duplicate': false,
            };
          case 'discardImport':
            discarded++;
          case 'finishImport':
            saved['id'] = call.arguments['json'];
        }
        return null;
      },
    );
    await tester.pumpWidget(const MaterialApp(home: Library()));
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Добавить книгу'));
    expect(find.text('Из файла'), findsOneWidget);
    expect(find.text('Первый автор'), findsOneWidget);
    expect(find.text('Описание книги'), findsOneWidget);
    await tap(find.text('Настройки'));
    await tap(find.text('Выйти'));
    expect(find.text('В разработке'), findsOneWidget);
    await tap(find.text('Понятно'));
    await tap(find.text('Настройки').last);
    await tap(find.byTooltip('Отмена'));
    expect(discarded, 1);
    expect(saved, isEmpty);
    await tap(find.text('Добавить книгу'));
    await tester.enterText(find.byKey(const ValueKey('Автор')), 'Новый автор');
    await tester.enterText(find.byType(TextFormField).first, ' ');
    await tap(find.text('Сохранить'));
    expect(find.text('Введите название'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Новая книга');
    expect(find.text('Неразобранное'), findsOneWidget);
    expect(find.text('Художественная'), findsNothing);
    expect(find.text('Профессиональное'), findsNothing);
    await tap(find.text('Избранное'));
    expect(saved, isEmpty);
    await tap(find.text('Добавить в библиотеку'));
    expect(saved['id'], contains('Избранное'));
    expect(saved['id'], contains('Новый автор'));
    expect(saved['id'], contains('Описание книги'));
    expect(find.text('Новая книга'), findsOneWidget);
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
            return {
              'name': 'Детство (1).txt',
              'path': '/draft.txt',
              'duplicate': true,
            };
          case 'finishImport':
            expect(call.arguments['path'], '/draft.txt');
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
    await tap(find.text('Сохранить'));
    await tap(find.text('Отмена'));
    expect(books, hasLength(1));
    await tap(find.text('Сохранить'));
    await tap(find.text('Добавить копию'));
    expect(find.text('Детство (1)'), findsOneWidget);
    await tester.ensureVisible(find.text('Все файлы →'));
    await tap(find.text('Все файлы →'));
    await tap(find.byTooltip('Удалить книгу').last);
    await tap(find.text('Отмена'));
    expect(books, hasLength(2));
    await tap(find.text('Детство (1)'));
    await tap(find.byTooltip('Удалить книгу'));
    await tap(find.text('Отмена'));
    expect(find.text('О книге'), findsOneWidget);
    expect(books, hasLength(2));
    await tap(find.byTooltip('Удалить книгу'));
    await tap(find.text('Удалить'));
    expect(find.text('О книге'), findsNothing);
    expect(books, ['id/Детство.epub']);
    expect(find.text('Детство (1)'), findsNothing);
  });
  testWidgets('Правки сохраняются только для выбранной копии', (tester) async {
    final saved = <String, String>{};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        switch (call.method) {
          case 'list':
            return ['id/Том.txt', 'id-1/Том (1).txt'];
          case 'position':
            return '1:2';
          case 'descriptions':
            return saved;
          case 'saveDescription':
            saved[call.arguments['id']] = call.arguments['json'];
        }
        return null;
      },
    );
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const MaterialApp(home: Library()));
    await tester.pumpAndSettle();
    await tap(find.text('Том'));
    expect(find.text('Продолжить'), findsOneWidget);
    await tap(find.byTooltip('Изменить'));
    await tester.enterText(find.byType(TextFormField).first, 'Черновик');
    await tap(find.byTooltip('Отмена'));
    expect(saved, isEmpty);
    await tap(find.byTooltip('Изменить'));
    await tester.enterText(find.byType(TextFormField).first, 'Роман');
    await tester.enterText(find.byType(TextFormField).at(1), 'Автор книги');
    await tap(find.text('Сохранить'));
    expect(find.text('Автор книги'), findsOneWidget);
    expect(saved.keys, ['id']);
    saved['id-1'] = '{"Полка":"Фантастика"}';
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const MaterialApp(home: Library()));
    await tester.pumpAndSettle();
    expect(find.text('Том (1)'), findsOneWidget);
    await tester.ensureVisible(find.text('Роман'));
    await tester.pumpAndSettle();
    await tap(find.text('Роман'));
    expect(find.text('Автор книги'), findsOneWidget);
    final picker = find.byType(DropdownButtonFormField<String>);
    final shelf = find.textContaining('Неразобранное', findRichText: true);
    expect(picker, findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Изменить обложку'), findsNothing);
    await tester.ensureVisible(shelf);
    await tap(shelf);
    expect(picker, findsNothing);
    await tap(find.byTooltip('Изменить'));
    await tester.ensureVisible(picker);
    await tester.pumpAndSettle();
    await tap(picker);
    await tap(find.text('Фантастика').last);
    expect(saved['id'], isNot(contains('Фантастика')));
    await tap(find.text('Сохранить'));
    expect(picker, findsNothing);
    expect(
      find.textContaining('Фантастика', findRichText: true),
      findsOneWidget,
    );
    expect(saved['id'], contains('Фантастика'));
    expect(saved['id'], contains('Автор книги'));
    await tap(find.byTooltip('Изменить'));
    await tester.ensureVisible(picker);
    await tester.pumpAndSettle();
    await tap(picker);
    await tap(find.text('Избранное').last);
    await tap(find.byTooltip('Отмена'));
    expect(picker, findsNothing);
    expect(
      find.textContaining('Фантастика', findRichText: true),
      findsOneWidget,
    );
    expect(saved['id'], contains('Фантастика'));
  });
  testWidgets('Ошибка чтения и возврат в библиотеку', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        if ([
          'incoming',
          'preferences',
          'descriptions',
          'shelves',
          'libraryInfo',
        ].contains(call.method)) {
          return null;
        }
        if (call.method == 'list') return ['id/Тест.pdf'];
        throw PlatformException(code: 'open');
      },
    );
    await tester.pumpWidget(const MaterialApp(home: Library()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Тест'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Читать'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Не удалось открыть книгу'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Ваша Библиотека'), findsOneWidget);
  });
}
