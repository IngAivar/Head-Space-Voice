import 'dart:convert';

import 'book_text.dart';

import 'package:flutter/foundation.dart' show compute;

import 'cover.dart';
import 'reader.dart';
import 'reading_theme.dart';
import 'version_check.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

part 'book_details.dart';
part 'add_book.dart';
part 'statistics.dart';
part 'settings.dart';
part 'library_settings.dart';
part 'shelf_filters.dart';
part 'welcome.dart';

Color get clay => currentTheme.accent;
Color get ink => currentTheme.text;
Color get border => currentTheme.line;
Color get paper => currentTheme.page;
Color get sand => currentTheme.panel;
Color get muted => currentTheme.muted;
Color get orange => currentTheme.button;

const _unsorted = 'Неразобранное';

Set<String> _bookShelves(Map<String, String>? data) {
  final primary = data?['Полка'];
  final extra = data?['_extraShelves'];
  return {
    if (primary == null || primary.isEmpty) _unsorted else primary,
    if (extra != null) ...(jsonDecode(extra) as List).cast<String>(),
  };
}

void _setShelves(Map<String, String> data, Set<String> names) {
  data['Полка'] = names.firstOrNull ?? _unsorted;
  data.remove('_extraShelves');
  if (names.length > 1) {
    data['_extraShelves'] = jsonEncode(names.skip(1).toList());
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final saved = await const MethodChannel('books')
      .invokeMethod<String>('preferences');
  if (saved != null) {
    appTheme.value = ReadingTheme.from(jsonDecode(saved)['theme']);
  }
  final firstLaunch = await const MethodChannel('books')
      .invokeMethod<bool>('firstLaunch');
  runApp(HeadspaceApp(firstLaunch: firstLaunch == true));
}

/// Updates the Material palette without replacing the open navigation stack.
/// (Меняет палитру Material с сохранением открытых экранов.)
class HeadspaceApp extends StatelessWidget {
  const HeadspaceApp({super.key, this.firstLaunch = false});
  final bool firstLaunch;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ReadingTheme>(
    valueListenable: appTheme,
    builder: (_, choice, child) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: choice.material,
      themeAnimationDuration: Duration.zero,
      builder: (_, navigator) =>
          ColoredBox(color: choice.page, child: navigator!),
      home: firstLaunch ? const _Welcome() : const Library(),
    ),
  );
}

/// Shows the library and imports books through the Android picker.
/// (Экран библиотеки с импортом книг через системный диалог Android.)
class Library extends StatefulWidget {
  const Library({super.key});
  @override
  State<Library> createState() => _LibraryState();
}

/// Refreshes local entries and asks before copying or deleting a book.
/// (Обновляет список локальных записей и запрашивает подтверждение копирования и удаления.)
class _LibraryState extends State<Library> {
  final updates = UpdateCheck();
  static const channel = MethodChannel('books');
  List<String> books = [];
  String sortBy = 'added';
  bool deleteOriginal = false;
  void updateLibraryOptions(Map<String, dynamic> options) =>
      setState(() => applyLibraryOptions(options));

  void applyLibraryOptions(Map<String, dynamic> options) {
    sortBy = options['librarySort'] ?? 'added';
    deleteOriginal = options['deleteOriginal'] == true;
    sortBooks();
  }

  void sortBooks() => sortEntries(books, sortBy);

  void sortEntries(List<String> entries, String orderBy) {
    String key(String text) => text.trim().toLowerCase().replaceAll('ё', 'е');
    String author(String entry) {
      final value = key(field(entry, 'Автор'));
      return value.isEmpty ? '\uffff' : value;
    }

    int byTitle(String a, String b) => key(title(a)).compareTo(key(title(b)));
    entries.sort((a, b) {
      final order = switch (orderBy) {
        'progress' => stat(b, 3).compareTo(stat(a, 3)),
        'read' => stat(b, 2).compareTo(stat(a, 2)),
        'title' => byTitle(a, b),
        'author' => author(a).compareTo(author(b)),
        _ => stat(b, 1).compareTo(stat(a, 1)),
      };
      if (order != 0) return order;
      if (orderBy == 'read') {
        final added = stat(b, 1).compareTo(stat(a, 1));
        if (added != 0) return added;
      }
      final name = byTitle(a, b);
      return name != 0 ? name : a.compareTo(b);
    });
  }

  bool busy = true;
  final createdShelves = <String>{};
  Map<String, List<int>> info = {};
  Future<void> refreshInfo() async {
    final data = await channel.invokeMapMethod<String, dynamic>('libraryInfo');
    if (!mounted) return;
    setState(() {
      info = {
        for (final e in data?.entries ?? <MapEntry<String, dynamic>>[])
          e.key: List<int>.from(e.value),
      };
      sortBooks();
    });
  }

  Future<Uint8List?> coverFor(String id, String format) async {
    if (descriptions[id]?['_cover'] == 'yes') {
      return channel.invokeMethod<Uint8List>('customCover', id);
    }
    if (format != 'FB2' && format != 'EPUB') return null;
    final path = await channel.invokeMethod<String>('open', {'id': id});
    return path == null ? null : compute(readCover, path);
  }

  final descriptions = <String, Map<String, String>>{};
  Set<String> get shelves => {
    'Неразобранное',
    'Избранное',
    ...createdShelves,
    for (final data in descriptions.values) ..._bookShelves(data),
  };

  final covers = <String, Future<Uint8List?>>{};
  Future<void> coverQueue = Future.value();

  Future<Uint8List?> cachedCover(String id, String format) {
    final cached = covers[id];
    if (cached != null) return cached;
    if (covers.length >= 12) covers.remove(covers.keys.first);
    final future = coverQueue.then<Uint8List?>(
      (_) => mounted && covers.containsKey(id) ? coverFor(id, format) : null,
    );
    coverQueue = future.then<void>((_) {}, onError: (Object _) {});
    return covers[id] = future;
  }

  Widget coverImage(Future<Uint8List?> cover, {bool small = false}) {
    final placeholder = ColoredBox(
      color: currentTheme.panel,
      child: Center(
        child: Icon(
          Icons.book_outlined,
          size: small ? 26 : 64,
          color: clay,
          semanticLabel: 'Нет обложки',
        ),
      ),
    );
    return FutureBuilder<Uint8List?>(
      future: cover,
      builder: (_, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return small
              ? placeholder
              : const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data;
        if (data == null || data.isEmpty) return placeholder;
        return Image.memory(
          data,
          fit: small ? BoxFit.cover : BoxFit.contain,
          cacheWidth: small ? 216 : 504,
          semanticLabel: 'Обложка книги',
          errorBuilder: (_, _, _) => placeholder,
        );
      },
    );
  }

  bool failed = false;

  @override
  void initState() {
    super.initState();
    channel.setMethodCallHandler((call) async {
      if (call.method == 'incoming') await openIncoming();
    });
    load().then((_) => openIncoming());
  }

  @override
  void dispose() {
    updates.dispose();
    search.dispose();
    scroll.dispose();
    channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> openIncoming() async {
    if (!mounted) return;
    try {
      final id = await channel.invokeMethod<String>('incoming');
      if (id == null || !mounted) return;
      await load();
      if (!mounted) return;
      final entry = books.firstWhere((book) => book.startsWith('$id/'));
      final title = entry.substring(id.length + 1, entry.lastIndexOf('.'));
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => Reader(
            onRead: refreshInfo,
            id: id,
            title: descriptions[id]?['Полное название'] ?? title,
            edits: {...?descriptions[id]}..remove('_cover'),
            format: entry.split('.').last.toUpperCase(),
          ),
        ),
        (route) => route.isFirst,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is PlatformException && error.message != null
                ? error.message!
                : 'Не удалось открыть книгу',
          ),
        ),
      );
    }
  }

  Future<void> load({
    bool add = false,
    String? deleteId,
    bool source = false,
  }) async {
    setState(() => busy = true);
    try {
      if (deleteId != null) {
        if (source) await channel.invokeMethod<void>('deleteSource', deleteId);
        await channel.invokeMethod<void>('delete', deleteId);
      }
      if (add) {
        final initialShelf = shelf;
        final file = await channel.invokeMapMethod<String, dynamic>('add');
        if (file != null && mounted) {
          try {
            await Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => AddBook(
                  file: file,
                  shelves: shelves,
                  initialShelf: initialShelf,
                  navigation: (pick) => bottom(pick: pick),
                ),
              ),
            );
          } finally {
            await channel.invokeMethod<void>('discardImport', file['path']);
          }
        }
      }
      final names = await channel.invokeListMethod<String>('list');
      final saved = await channel.invokeMapMethod<String, String>(
        'descriptions',
      );
      descriptions.clear();
      saved?.forEach((id, json) {
        descriptions[id] = Map<String, String>.from(jsonDecode(json) as Map);
      });
      if (deleteId != null) covers.remove(deleteId);
      books = [...?names];
      applyLibraryOptions(
        jsonDecode(await channel.invokeMethod<String>('preferences') ?? '{}'),
      );
      createdShelves
        ..clear()
        ..addAll(await channel.invokeListMethod<String>('shelves') ?? []);
      await refreshInfo();
      failed = false;
    } catch (error) {
      failed = !add && deleteId == null;
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                error is PlatformException
                    ? error.message ?? 'Ошибка импорта'
                    : 'Не удалось загрузить библиотеку',
              ),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  final search = TextEditingController();
  final scroll = ScrollController();
  bool shelvesPage = false, allFiles = false;
  bool libraryResults = false;
  bool get onHome => !allFiles && !shelvesPage;
  String get defaultFilterSort => onHome ? 'read' : sortBy;
  String? shelf;
  _ShelfFilters filters = const _ShelfFilters();

  String bookAuthor(String entry) => field(entry, 'Автор').trim();

  String readingStatus(String e) {
    final percent = stat(e, 3);
    if (percent >= 100) return 'done';
    return percent > 0 || stat(e, 2) > 0 ? 'reading' : 'new';
  }

  Future<void> filterBooks() async {
    FocusScope.of(context).unfocus();
    final target = shelf;
    final entries = target == null
        ? books
        : books.where((e) => shelvesOf(e).contains(target)).toList();
    final result = await _showShelfFilters(
      context,
      filters,
      defaultFilterSort,
      entries.map(format).toSet().toList()..sort(),
      entries.map(bookAuthor).where((v) => v.isNotEmpty).toSet().toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      shelves: target == null ? shelves : null,
    );
    if (!mounted || result == null || shelf != target) return;
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      filters = result.filters;
      libraryResults = target == null;
      if (result.reset) search.clear();
    });
  }

  String get query => search.text.trim().toLowerCase();
  String idOf(String entry) => entry.split('/').first;
  String filename(String entry) => entry.substring(entry.indexOf('/') + 1);
  String format(String entry) => entry.split('.').last.toUpperCase();
  String field(String entry, String key) =>
      descriptions[idOf(entry)]?[key] ?? '';
  String title(String entry) => field(entry, 'Полное название').isEmpty
      ? filename(entry).substring(0, filename(entry).lastIndexOf('.'))
      : field(entry, 'Полное название');
  Set<String> shelvesOf(String entry) =>
      _bookShelves(descriptions[idOf(entry)]);
  int stat(String e, int i) => info[idOf(e)]?[i] ?? 0;
  String size(int bytes) => bytes < 1048576
      ? '${(bytes / 1024).ceil()} КБ'
      : '${(bytes / 1048576).toStringAsFixed(1)} МБ';
  String countLabel(int n) {
    final suffix = n % 100 >= 11 && n % 100 <= 14
        ? 'книг'
        : switch (n % 10) {
            1 => 'книга',
            2 || 3 || 4 => 'книги',
            _ => 'книг',
          };
    return '$n $suffix';
  }

  void navigate({
    bool files = false,
    bool showShelves = false,
    String? category,
  }) {
    FocusScope.of(context).unfocus();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      search.clear();
      shelf = category;
      filters = const _ShelfFilters();
      libraryResults = false;
      shelvesPage = showShelves;
      allFiles = files;
    });
  }

  Future<void> wip(String label) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: paper,
      scrollable: true,
      insetPadding: const EdgeInsets.all(22),
      title: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'serif',
          color: ink,
          fontWeight: FontWeight.bold,
          fontSize: 21,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            'assets/working_cat.png',
            height: 148,
            fit: BoxFit.contain,
            semanticLabel: 'Кот работает за ноутбуком',
          ),
          const SizedBox(height: 14),
          Text(
            'В разработке',
            style: TextStyle(
              color: clay,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Кот уже работает над этой функцией.',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted),
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: orange),
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Понятно'),
        ),
      ],
    ),
  );

  Future<void> createShelf() async {
    var name = '';
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: paper,
        title: const Text('Новая полка'),
        scrollable: true,
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Название полки'),
          onChanged: (v) => name = v.trim(),
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () {
              if (name.isNotEmpty) Navigator.pop(ctx, name);
            },
            child: const Text('Создать'),
          ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    if (shelves.contains(value)) {
      navigate(files: true, category: value);
      return;
    }
    await channel.invokeListMethod<String>('shelves', value);
    if (mounted) setState(() => createdShelves.add(value));
  }

  void add() {
    if (!busy) load(add: true);
  }

  Future<void> chooseBooks(String target) async {
    final available = books
        .where((e) => !shelvesOf(e).contains(target))
        .toList();
    final selected = <String>{};
    var filter = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final visible = available
              .where(
                (e) => [
                  title(e),
                  filename(e),
                  field(e, 'Автор'),
                  ...shelvesOf(e),
                ].any((v) => v.toLowerCase().contains(filter)),
              )
              .toList();
          return AlertDialog(
            backgroundColor: paper,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 16,
            ),
            titlePadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            title: Text(
              'На полку «$target»',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: clay, fontFamily: 'serif', fontSize: 19),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            content: available.isEmpty
                ? Text(
                    books.isEmpty
                        ? 'В библиотеке пока нет книг.'
                        : 'Все книги уже на этой полке.',
                  )
                : SizedBox(
                    width: 420,
                    height: 410,
                    child: Column(
                      children: [
                        Text(
                          'Книги останутся на прежних полках и появятся на этой. Из «Неразобранного» они исчезнут.',
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                        TextField(
                          decoration: const InputDecoration(
                            hintText: 'Книга, автор или полка',
                            prefixIcon: Icon(Icons.search),
                          ),
                          onChanged: (v) =>
                              update(() => filter = v.trim().toLowerCase()),
                        ),
                        Expanded(
                          child: visible.isEmpty
                              ? const Center(child: Text('Ничего не найдено'))
                              : ListView.builder(
                                  itemCount: visible.length,
                                  itemBuilder: (_, i) {
                                    final entry = visible[i];
                                    return CheckboxListTile(
                                      contentPadding: EdgeInsets.zero,
                                      dense: true,
                                      title: Text(
                                        title(entry),
                                        style: TextStyle(
                                          color: ink,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      subtitle: Text(
                                        [
                                          if (field(entry, 'Автор').isNotEmpty)
                                            field(entry, 'Автор'),
                                          format(entry),
                                          shelvesOf(entry).join(', '),
                                        ].join(' · '),
                                      ),
                                      value: selected.contains(entry),
                                      onChanged: (v) => update(() {
                                        if (v == true) {
                                          selected.add(entry);
                                        } else {
                                          selected.remove(entry);
                                        }
                                      }),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(available.isEmpty ? 'Закрыть' : 'Отмена'),
              ),
              if (available.isNotEmpty)
                FilledButton(
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.pop(ctx, true),
                  child: Text('Добавить (${selected.length})'),
                ),
            ],
          );
        },
      ),
    );
    if (!mounted || confirmed != true) return;
    final changes = <String, Map<String, String>>{};
    for (final entry in selected) {
      final id = idOf(entry);
      final data = {...?descriptions[id]};
      _setShelves(
        data,
        shelvesOf(entry)
          ..remove(_unsorted)
          ..add(target),
      );
      changes[id] = data;
    }
    setState(() => busy = true);
    try {
      await channel.invokeMethod<void>(
        'saveShelves',
        changes.map((id, data) => MapEntry(id, jsonEncode(data))),
      );
      if (!mounted) return;
      descriptions.addAll(changes);
      search.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'На полку «$target» добавлено: ${countLabel(selected.length)}',
          ),
        ),
      );
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось сохранить полки')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> shelfMenu(BuildContext anchor, String target) async {
    final box = anchor.findRenderObject()! as RenderBox;
    final overlay = Overlay.of(anchor).context.findRenderObject()! as RenderBox;
    final bottom = box.localToGlobal(
      Offset(0, box.size.height),
      ancestor: overlay,
    );
    final existing = await showMenu<bool>(
      context: context,
      color: currentTheme.surface,
      position: RelativeRect.fromRect(
        bottom & Size(box.size.width, 0),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final (value, icon, label) in [
          (false, Icons.file_upload_outlined, 'Загрузить новую книгу'),
          (true, Icons.library_books_outlined, 'Добавить существующую книгу'),
        ])
          PopupMenuItem(
            value: value,
            child: Row(
              children: [
                Icon(icon, size: 19, color: clay),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(color: ink, fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (!mounted || existing == null || busy || shelf != target) return;
    if (existing) {
      await chooseBooks(target);
    } else {
      add();
    }
  }

  void open(String entry, {bool read = false}) {
    if (busy) return;
    final id = idOf(entry), ext = format(entry);
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => read
            ? Reader(
                id: id,
                title: title(entry),
                format: ext,
                edits: descriptions[id] ?? const {},
                onRead: refreshInfo,
              )
            : BookDetails(
                id: id,
                title: filename(entry)
                    .substring(0, filename(entry).lastIndexOf('.')),
                format: ext,
                cover: cachedCover(id, ext),
                shelves: shelves,
                saved: descriptions[id] ?? const {},
                onDelete: () => removeBook(entry),
                onRead: refreshInfo,
                onSaved: (fields, bytes) {
                  if (!mounted) return;
                  setState(() {
                    descriptions[id] = fields;
                    sortBooks();
                    if (bytes != null) covers[id] = Future.value(bytes);
                  });
                },
              ),
      ),
    );
  }

  Future<bool> removeBook(String entry) async {
    String? selected;
    if (deleteOriginal) {
      final pick = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: paper,
          scrollable: true,
          title: const Text('Выберите исходный файл'),
          content: Text(
            'Для удаления «${title(entry)}» с устройства выберите оригинал. Приложение сверит его содержимое с копией.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Выбрать файл'),
            ),
          ],
        ),
      );
      if (pick != true || !mounted) return false;
      try {
        selected = await channel.invokeMethod<String>('pickSource');
      } on PlatformException catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(error.message ?? 'Ошибка выбора файла')),
          );
        }
      }
      if (selected == null || !mounted) return false;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: paper,
        scrollable: true,
        content: Text(
          selected == null
              ? 'Удалить «${title(entry)}» из библиотеки? Исходный файл останется на устройстве.'
              : 'Удалить «${title(entry)}» из библиотеки и файл «$selected» с устройства? Это действие нельзя отменить.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    await load(deleteId: idOf(entry), source: selected != null);
    return !books.contains(entry);
  }

  Widget card(
    Widget child,
    VoidCallback tap, {
    Color? color,
    double radius = 9,
  }) => Material(
    color: color ?? currentTheme.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: border),
    ),
    child: InkWell(onTap: tap, child: child),
  );

  Widget line(
    String value, {
    double font = 12,
    Color? color,
    bool bold = false,
    int lines = 1,
  }) => Text(
    value,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: font,
      color: color ?? ink,
      height: 1.24,
      fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
    ),
  );

  Widget heading(String name, {String? action, VoidCallback? tap}) => Padding(
    padding: const EdgeInsets.only(top: 13, bottom: 7),
    child: Row(
      children: [
        Expanded(child: line(name, font: 14, bold: true)),
        if (action != null)
          InkWell(
            onTap: tap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: line(action, font: 12, color: clay, bold: true),
            ),
          ),
      ],
    ),
  );

  Widget cover(String e, double width) => SizedBox(
    width: width,
    height: width * 1.48,
    child: Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(4),
      clipBehavior: Clip.antiAlias,
      child: coverImage(cachedCover(idOf(e), format(e)), small: true),
    ),
  );

  Widget badge(String e) {
    final ext = field(e, 'Формат').isEmpty ? format(e) : field(e, 'Формат');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: format(e) == 'PDF'
            ? const Color(0xffba4840)
            : const Color(0xff96775f),
        borderRadius: BorderRadius.circular(10),
      ),
      child: line(
        stat(e, 0) > 0 ? '$ext · ${size(stat(e, 0))}' : ext,
        font: 9,
        color: Colors.white,
        bold: true,
      ),
    );
  }

  Widget upload() {
    return CustomPaint(
      foregroundPainter: const _DashedFrame(10),
      child: Container(
        decoration: BoxDecoration(
          color: currentTheme.panel,
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 9),
        child: Column(
          children: [
            InkWell(
              onTap: add,
              child: Column(
                children: [
                  FittedBox(
                    child: line(
                      'Загрузите книгу в формате EPUB, PDF, FB2',
                      font: 12,
                      bold: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        Icons.description_outlined,
                        size: 36,
                        color: currentTheme.muted,
                      ),
                      Positioned(
                        right: -4,
                        bottom: 0,
                        child: Icon(
                          Icons.arrow_circle_up_rounded,
                          size: 19,
                          color: currentTheme.muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            card(
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.folder_open, size: 15, color: ink),
                      SizedBox(width: 5),
                      Text(
                        'Выбрать файл на устройстве',
                        style: TextStyle(
                          fontSize: 11,
                          color: ink,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              add,
              radius: 5,
            ),
          ],
        ),
      ),
    );
  }

  Widget currentBook(String e) {
    final percent = stat(e, 3);
    return card(
      Padding(
        padding: const EdgeInsets.all(9),
        child: Row(
          children: [
            cover(e, 51),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  badge(e),
                  const SizedBox(height: 3),
                  line(title(e), bold: true, font: 13),
                  if (field(e, 'Автор').isNotEmpty)
                    line(field(e, 'Автор'), font: 11, color: muted),
                  line(filename(e), font: 10, color: muted),
                  const SizedBox(height: 5),
                  if (percent >= 0)
                    LinearProgressIndicator(
                      value: percent / 100,
                      color: orange,
                      backgroundColor: border,
                      minHeight: 3,
                    ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (percent >= 0)
                        Expanded(
                          child: line(
                            '$percent% прочитано',
                            font: 10,
                            color: muted,
                          ),
                        )
                      else
                        const Spacer(),
                      line(
                        'Продолжить чтение',
                        font: 11,
                        color: clay,
                        bold: true,
                      ),
                      Icon(Icons.chevron_right, size: 14, color: clay),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      () => open(e, read: true),
    );
  }

  Widget shelfCard(String name, int index, int count) => card(
    Padding(
      padding: const EdgeInsets.all(7),
      child: Row(
        children: [
          Container(
            width: 27,
            height: 27,
            decoration: BoxDecoration(
              color: index == 0 ? currentTheme.selected : currentTheme.selected,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(
              name == 'Избранное'
                  ? Icons.star_rounded
                  : name == 'Неразобранное'
                  ? Icons.folder_rounded
                  : Icons.menu_book_rounded,
              size: 18,
              color: index == 0 ? orange : currentTheme.accent,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(name, font: 11, bold: true),
                line(countLabel(count), font: 10, color: muted),
              ],
            ),
          ),
        ],
      ),
    ),
    () => navigate(files: true, category: name),
    color: sand,
  );

  Widget categories([List<String>? matches]) {
    final names = matches ?? shelves.toList();
    final counts = <String, int>{};
    for (final e in books) {
      for (final name in shelvesOf(e)) {
        counts.update(name, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return LayoutBuilder(
      builder: (_, box) => Wrap(
        spacing: 7,
        runSpacing: 7,
        children: [
          for (int i = 0; i < names.length; i++)
            SizedBox(
              width: (box.maxWidth - 7) / 2,
              child: shelfCard(names[i], i, counts[names[i]] ?? 0),
            ),
        ],
      ),
    );
  }

  String added(String e) {
    if (stat(e, 1) == 0) return '';
    final date = DateTime.fromMillisecondsSinceEpoch(stat(e, 1));
    final now = DateTime.now();
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
    return days == 0
        ? 'Добавлено сегодня'
        : days == 1
        ? 'Добавлено вчера'
        : '${date.day}.${date.month}.${date.year}';
  }

  Widget recent() => SizedBox(
    height: 165,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: books.length,
      separatorBuilder: (_, i) => const SizedBox(width: 8),
      itemBuilder: (_, i) {
        final e = books[i];
        return SizedBox(
          width: 101,
          child: card(
            Padding(
              padding: const EdgeInsets.all(7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 4, top: 4),
                        child: cover(e, 49),
                      ),
                      badge(e),
                    ],
                  ),
                  const SizedBox(height: 5),
                  line(title(e), font: 11, lines: 2, bold: true),
                  if (field(e, 'Автор').isNotEmpty)
                    line(field(e, 'Автор'), font: 10, color: muted),
                  const Spacer(),
                  line(added(e), font: 9, color: muted),
                ],
              ),
            ),
            () => open(e),
          ),
        );
      },
    ),
  );

  Widget fileRow(String e) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: card(
      Padding(
        padding: const EdgeInsets.all(9),
        child: Row(
          children: [
            cover(e, 44),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  line(title(e), font: 14, lines: 2, bold: true),
                  if (field(e, 'Автор').isNotEmpty)
                    line(field(e, 'Автор'), color: muted),
                  const SizedBox(height: 4),
                  badge(e),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Удалить книгу',
              onPressed: busy ? null : () => removeBook(e),
              icon: Icon(Icons.delete_outline, color: clay),
            ),
          ],
        ),
      ),
      () => open(e),
    ),
  );

  Widget header() {
    final total = books.fold<int>(0, (n, e) => n + stat(e, 0));
    return Row(
      children: [
        if (allFiles || libraryResults)
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, size: 16),
            onPressed: () => navigate(),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  allFiles
                      ? shelf ?? 'Все файлы'
                      : shelvesPage
                      ? 'Мои полки'
                      : 'Ваша Библиотека',
                  style: TextStyle(
                    fontFamily: 'serif',
                    color: clay,
                    fontWeight: FontWeight.bold,
                    fontSize: 21,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              InkWell(
                onTap: () => wip('Синхронизация'),
                child: Row(
                  children: [
                    Icon(Icons.cloud_outlined, size: 12, color: muted),
                    const SizedBox(width: 3),
                    Expanded(
                      child: line(
                        'Локально · ${countLabel(books.length)}${total > 0 ? ' (${size(total)})' : ''}',
                        font: 10,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Builder(
          builder: (anchor) => FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: orange,
              foregroundColor: currentTheme.onButton,
              minimumSize: const Size(0, 26),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            onPressed: busy
                ? null
                : shelvesPage
                ? createShelf
                : shelf != null && shelf != _unsorted
                ? () => shelfMenu(anchor, shelf!)
                : add,
            icon: const Icon(Icons.add, size: 14),
            label: Text(
              shelvesPage ? 'Создать полку' : 'Добавить книгу',
              style: const TextStyle(fontSize: 11),
            ),
          ),
        ),
      ],
    );
  }

  Widget searchBox() => Row(
    children: [
      Expanded(
        child: SizedBox(
          height: 30,
          child: TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              filled: true,
              fillColor: currentTheme.surface,
              hintText: 'Поиск по вашим файлам и полкам…',
              hintStyle: TextStyle(fontSize: 11, color: muted),
              prefixIcon: Icon(Icons.search, color: muted, size: 17),
              prefixIconConstraints: const BoxConstraints(minWidth: 30),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.clear, size: 15),
                      onPressed: () => setState(search.clear),
                    ),
              contentPadding: const EdgeInsets.symmetric(vertical: 6),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide(color: border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide(color: orange),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 7),
      Tooltip(
        message: filters.active ? 'Фильтры активны' : 'Фильтры',
        child: card(
          Padding(
            padding: const EdgeInsets.all(7),
            child: Badge(
              isLabelVisible: filters.active,
              backgroundColor: orange,
              child: Icon(
                Icons.tune,
                size: 18,
                color: filters.active ? clay : ink,
              ),
            ),
          ),
          filterBooks,
          radius: 6,
        ),
      ),
    ],
  );

  void showStatistics(VoidCallback? pick) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (ctx) => _Statistics(
          shelves: {for (final e in books) idOf(e): shelvesOf(e).first},
          formats: books.map(format).toList(),
          navigation: bottom(pick: pick, stats: true),
        ),
      ),
    );
  }

  void showSettings(VoidCallback? pick) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _Settings(
          library: this,
          navigation: bottom(pick: pick, settings: true),
          openShelves: () {
            Navigator.pop(context);
            if (pick != null) Navigator.pop(context);
            navigate(showShelves: true);
          },
        ),
      ),
    );
  }

  Widget bottom({
    VoidCallback? pick,
    bool stats = false,
    bool settings = false,
  }) {
    final extra = stats || settings;
    void openLibrary({bool showShelves = false}) {
      if (extra) Navigator.pop(context);
      if (pick != null) Navigator.pop(context);
      navigate(showShelves: showShelves);
    }

    Widget item(
      String label,
      IconData icon,
      VoidCallback tap, {
      bool active = false,
      bool plus = false,
    }) => Expanded(
      child: InkWell(
        onTap: tap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (plus)
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: orange,
                  boxShadow: [
                    BoxShadow(color: Color(0x33a55332), blurRadius: 5),
                  ],
                ),
                child: Icon(Icons.add, color: currentTheme.onButton),
              )
            else
              Icon(icon, size: 23, color: active ? orange : muted),
            const SizedBox(height: 3),
            FittedBox(
              child: line(
                label,
                font: 10,
                color: active ? clay : muted,
                bold: active,
              ),
            ),
            const SizedBox(height: 9),
          ],
        ),
      ),
    );
    return ValueListenableBuilder<ReadingTheme>(
      valueListenable: appTheme,
      builder: (_, choice, child) => Material(
        color: choice.page,
        child: Container(
          height: 66,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: border)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              item(
                'Главная',
                Icons.home_rounded,
                () => openLibrary(),
                active: !extra && pick == null && !shelvesPage && !allFiles,
              ),
              item(
                'Полки',
                Icons.library_books_outlined,
                () => openLibrary(showShelves: true),
                active: !extra && pick == null && shelvesPage,
              ),
              item('Добавить', Icons.add, () {
                if (extra) Navigator.pop(context);
                (pick ?? add)();
              }, plus: true),
              item('Статистика', Icons.bar_chart_rounded, () {
                if (extra) Navigator.pop(context);
                if (!stats) showStatistics(pick);
              }, active: stats),
              item('Настройки', Icons.settings_outlined, () {
                if (extra) Navigator.pop(context);
                if (!settings) showSettings(pick);
              }, active: settings),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showingFiles = allFiles || libraryResults || query.isNotEmpty;
    final selectedShelf = shelf ?? filters.shelf;
    final matchingShelves = query.isNotEmpty && shelf == null && !libraryResults
        ? shelves.where((name) => name.toLowerCase().contains(query)).toList()
        : <String>[];
    final filtered = showingFiles
        ? books
              .where(
                (e) =>
                    (selectedShelf == null ||
                        shelvesOf(e).contains(selectedShelf)) &&
                    (filters.status == null ||
                        readingStatus(e) == filters.status) &&
                    (filters.format == null || format(e) == filters.format) &&
                    (filters.author == null ||
                        bookAuthor(e) == filters.author) &&
                    [
                      filename(e),
                      title(e),
                      field(e, 'Автор'),
                      ...shelvesOf(e),
                    ].any((v) => v.toLowerCase().contains(query)),
              )
              .toList()
        : <String>[];
    if (showingFiles && (filters.sort != null || onHome)) {
      sortEntries(filtered, filters.sort ?? defaultFilterSort);
    }
    String? last;
    for (final e in books) {
      if (stat(e, 2) > (last == null ? 0 : stat(last, 2))) last = e;
    }
    return PopScope(
      canPop: onHome && !libraryResults && query.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) navigate();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                children: [
                  Expanded(
                    child: CustomScrollView(
                      controller: scroll,
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                header(),
                                const SizedBox(height: 10),
                                searchBox(),
                                const SizedBox(height: 12),
                                if (failed)
                                  TextButton(
                                    onPressed: load,
                                    child: const Text('Повторить'),
                                  )
                                else if (busy)
                                  LinearProgressIndicator(color: orange)
                                else if (showingFiles) ...[
                                  if (matchingShelves.isNotEmpty) ...[
                                    categories(matchingShelves),
                                    const SizedBox(height: 10),
                                  ],
                                  if (filtered.isEmpty &&
                                      matchingShelves.isEmpty)
                                    Center(
                                      child: Text(
                                        query.isEmpty &&
                                                !filters.active &&
                                                shelf != null
                                            ? 'На полке пока нет книг'
                                            : 'Ничего не найдено',
                                      ),
                                    ),
                                ] else if (shelvesPage) ...[
                                  categories(),
                                  heading(
                                    'Все файлы',
                                    action: 'Открыть →',
                                    tap: () => navigate(files: true),
                                  ),
                                  if (books.isNotEmpty) recent(),
                                ] else ...[
                                  if (books.isEmpty) upload(),
                                  if (books.isEmpty)
                                    heading('Добавьте первую книгу'),
                                  if (last != null) ...[
                                    heading('Сейчас читаю'),
                                    currentBook(last),
                                  ],
                                  heading(
                                    'Мои полки',
                                    action: '＋ Создать',
                                    tap: createShelf,
                                  ),
                                  categories(),
                                  const SizedBox(height: 7),
                                  Center(
                                    child: line(
                                      'Всего полок: ${shelves.length} · ${countLabel(books.length)}',
                                      font: 10,
                                      color: muted,
                                    ),
                                  ),
                                  heading(
                                    sortBy == 'added'
                                        ? 'Недавно добавленные'
                                        : _sortLabels[sortBy] ?? 'Книги',
                                    action: 'Все файлы →',
                                    tap: () => navigate(files: true),
                                  ),
                                  if (books.isNotEmpty) recent(),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (showingFiles && !busy && !failed)
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            sliver: SliverList.builder(
                              itemCount: filtered.length,
                              itemBuilder: (_, i) => fileRow(filtered[i]),
                            ),
                          ),
                        const SliverToBoxAdapter(child: SizedBox(height: 12)),
                      ],
                    ),
                  ),
                  if (MediaQuery.viewInsetsOf(context).bottom == 0) bottom(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
