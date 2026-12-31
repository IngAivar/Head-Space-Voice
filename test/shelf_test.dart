import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:headspace_voice/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Фильтры главной учитывают все полки и последнее чтение', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        switch (call.method) {
          case 'list':
            return ['a/Зима.fb2', 'b/Лето.epub', 'c/Осень.txt'];
          case 'descriptions':
            return {
              'a': jsonEncode({
                'Автор': 'Анна',
                'Полка': 'Сказки',
                '_extraShelves': jsonEncode(['Избранное']),
              }),
              'b': '{"Автор":"Борис","Полка":"Избранное"}',
              'c': '{"Автор":"Вера"}',
            };
          case 'libraryInfo':
            return {
              'a': [1, 3, 7, 30],
              'b': [1, 2, 9, 100],
              'c': [1, 1, 0, -1],
            };
        }
        return null;
      },
    );
    Future<void> tap(Finder item) async {
      await t.tap(item);
      await t.pumpAndSettle();
    }

    Future<void> pick(int index, String value) async {
      await tap(find.byType(DropdownButtonFormField<String>).at(index));
      await tap(find.text(value).last);
    }

    Future<void> panel() => tap(find.byIcon(Icons.tune));
    await t.pumpWidget(const HeadspaceApp());
    await t.pumpAndSettle();
    await panel();
    expect(find.text('По последнему чтению'), findsOneWidget);
    await pick(1, 'Избранное');
    await tap(find.text('Применить'));
    expect(find.byTooltip('Фильтры активны'), findsOneWidget);
    expect(find.text('Осень'), findsNothing);
    expect(
      t.getTopLeft(find.text('Лето')).dy,
      lessThan(t.getTopLeft(find.text('Зима')).dy),
    );
    await panel();
    await pick(0, 'В процессе чтения');
    await pick(2, 'FB2');
    await pick(3, 'Анна');
    await tap(find.text('Применить'));
    expect(find.text('Зима'), findsOneWidget);
    expect(find.text('Лето'), findsNothing);
    await t.enterText(find.byType(TextField), 'Декабрь');
    await panel();
    await tap(find.text('Сбросить фильтры'));
    expect(find.byTooltip('Фильтры'), findsOneWidget);
    for (final name in ['Зима', 'Лето', 'Осень']) {
      expect(find.text(name), findsOneWidget);
    }
    await panel();
    await pick(1, 'Неразобранное');
    await tap(find.text('Применить'));
    expect(find.text('Осень'), findsOneWidget);
    expect(find.text('Зима'), findsNothing);
    await tap(find.byIcon(Icons.arrow_back_ios_new));
    expect(find.text('Мои полки'), findsOneWidget);
  });

  testWidgets('Фильтры полки, порядок книг и сброс поиска', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('books'),
      (call) async {
        switch (call.method) {
          case 'list':
            return ['a/Январь.fb2', 'b/Март.epub', 'c/Апрель.txt', 'd/Май.pdf'];
          case 'descriptions':
            return {
              'a': '{"Автор":"Анна"}',
              'b': '{"Автор":"Борис"}',
              'd': '{"Автор":"Вера","Полка":"Избранное"}',
            };
          case 'libraryInfo':
            return {
              'a': [1, 3, 0, -1],
              'b': [1, 2, 9, 0],
              'c': [1, 1, 7, 100],
            };
        }
        return null;
      },
    );
    Future<void> tap(Finder item) async {
      await t.tap(item);
      await t.pumpAndSettle();
    }

    Future<void> pick(int index, String value) async {
      await tap(find.byType(DropdownButtonFormField<String>).at(index));
      await tap(find.text(value).last);
    }

    Future<void> apply() => tap(find.text('Применить'));
    Future<void> panel() => tap(find.byIcon(Icons.tune));
    await t.pumpWidget(const HeadspaceApp());
    await t.pumpAndSettle();
    await tap(find.text('Неразобранное'));
    expect(
      t.getTopLeft(find.text('Январь')).dy,
      lessThan(t.getTopLeft(find.text('Март')).dy),
    );
    await panel();
    expect(find.text('Вера'), findsNothing);
    await pick(0, 'В процессе чтения');
    await pick(1, 'EPUB');
    await pick(2, 'Борис');
    await apply();
    expect(find.byTooltip('Фильтры активны'), findsOneWidget);
    expect(find.text('Март'), findsOneWidget);
    expect(find.text('Январь'), findsNothing);
    await panel();
    await pick(0, 'Прочитанные');
    await apply();
    expect(find.text('Ничего не найдено'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Март');
    await panel();
    await tap(find.text('Сбросить фильтры'));
    expect(find.byTooltip('Фильтры'), findsOneWidget);
    for (final (label, first) in [
      ('По последнему открытию', 'Март'),
      ('По прогрессу чтения', 'Апрель'),
      ('По названию (А–Я)', 'Апрель'),
      ('По дате добавления', 'Январь'),
    ]) {
      await panel();
      await pick(3, label);
      await apply();
      for (final name in ['Январь', 'Март', 'Апрель']) {
        expect(
          t.getTopLeft(find.text(first)).dy,
          lessThanOrEqualTo(t.getTopLeft(find.text(name)).dy),
        );
      }
    }
    await panel();
    await pick(0, 'Не начатые');
    await apply();
    expect(find.text('Январь'), findsOneWidget);
    expect(find.text('Март'), findsNothing);
  });

  testWidgets(
    'Добавление на полку сохраняет прежние полки и выбор при поиске',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final saved = {'a': '{"Полка":"Романы","Автор":"Автор","_cover":"yes"}'};
      var imports = 0;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('books'),
        (call) async {
          switch (call.method) {
            case 'list':
              return ['a/Первая.txt', 'b/Вторая.txt'];
            case 'descriptions':
              return saved;
            case 'saveShelves':
              saved.addAll(Map<String, String>.from(call.arguments as Map));
            case 'saveDescription':
              saved[call.arguments['id']] = call.arguments['json'];
            case 'add':
              imports++;
          }
          return null;
        },
      );
      Future<void> tap(String label) async {
        await t.tap(find.text(label).first);
        await t.pumpAndSettle();
      }

      Future<void> choose() async {
        await tap('Избранное');
        await tap('Добавить книгу');
        await tap('Добавить существующую книгу');
      }

      await t.pumpWidget(const HeadspaceApp());
      await t.pumpAndSettle();
      await choose();
      expect(find.textContaining('останутся'), findsOneWidget);
      await tap('Первая');
      await t.enterText(find.byType(TextField).last, 'Втор');
      await t.pumpAndSettle();
      await tap('Вторая');
      await tap('Добавить (2)');
      expect(jsonDecode(saved['a']!), {
        'Полка': 'Романы',
        'Автор': 'Автор',
        '_cover': 'yes',
        '_extraShelves': '["Избранное"]',
      });
      expect(jsonDecode(saved['b']!), {'Полка': 'Избранное'});
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(const HeadspaceApp());
      await t.pumpAndSettle();
      await choose();
      expect(find.text('Все книги уже на этой полке.'), findsOneWidget);
      await tap('Закрыть');
      await tap('Добавить книгу');
      await tap('Загрузить новую книгу');
      expect(imports, 1);
      await tap('Главная');
      await tap('Романы');
      expect(find.text('Первая'), findsOneWidget);
      await tap('Первая');
      expect(
        find.textContaining('Романы, Избранное', findRichText: true),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Изменить'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Романы'));
      await t.pumpAndSettle();
      await tap('Романы');
      await tap('Сохранить');
      expect(jsonDecode(saved['a']!)['Полка'], 'Избранное');
      expect(jsonDecode(saved['a']!).containsKey('_extraShelves'), isFalse);
    },
  );
}
