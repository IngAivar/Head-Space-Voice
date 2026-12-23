import 'package:flutter/foundation.dart' show compute;

import 'cover.dart';
import 'reader.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

const clay = Color(0xffaa5035);
const ink = Color(0xff492f24);
const border = Color(0xffe6d6c3);

void main() => runApp(
  MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      scaffoldBackgroundColor: const Color(0xfffff8ef),
      colorScheme: ColorScheme.fromSeed(seedColor: clay),
    ),
    home: const Library(),
  ),
);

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
  static const channel = MethodChannel('books');
  List<String> books = [];
  bool busy = true;

  Future<Uint8List?> coverFor(String id, String format) async {
    if (format != 'FB2' && format != 'EPUB') return null;
    final path = await channel.invokeMethod<String>('open', {'id': id});
    return path == null ? null : compute(readCover, path);
  }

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
      color: Color(0xfff3e7d8),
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

  void showInfo(Future<Uint8List?> cover, String title, String format) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xfffff8ef),
        scrollable: true,
        title: const Text('О книге'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 168, height: 240, child: coverImage(cover)),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'serif',
                fontSize: 20,
                color: ink,
              ),
            ),
            Text(format, style: const TextStyle(color: clay)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ],
      ),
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
            id: id,
            title: title,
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

  Future<void> load({bool add = false, String? deleteId}) async {
    setState(() => busy = true);
    try {
      if (deleteId != null) {
        await channel.invokeMethod<void>('delete', deleteId);
      }
      if (add) {
        final hash = await channel.invokeMethod<String>('add');
        if (hash != null && mounted) {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              backgroundColor: const Color(0xfffff8ef),
              insetPadding: const EdgeInsets.symmetric(horizontal: 20),
              content: const Text(
                'Эта книга уже есть в библиотеке. Добавить её как дубликат?',
                style: TextStyle(color: ink, fontSize: 16),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Отмена'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Добавить копию'),
                ),
              ],
            ),
          );
          if (confirmed == true) await channel.invokeMethod<void>('copy', hash);
        }
      }
      final names = await channel.invokeListMethod<String>('list');
      books = names ?? [];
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

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Ваша библиотека',
                  style: TextStyle(
                    fontFamily: 'serif',
                    color: ink,
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 24),
                Expanded(
                  child: books.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.menu_book_rounded,
                                size: 64,
                                color: clay,
                              ),
                              const SizedBox(height: 18),
                              Text(
                                failed
                                    ? 'Библиотека недоступна'
                                    : busy
                                    ? 'Загрузка…'
                                    : 'Добавьте первую книгу',
                                style: const TextStyle(
                                  fontFamily: 'serif',
                                  fontSize: 21,
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'EPUB · FB2 · PDF · DOC · DOCX\nTXT · RTF · HTML · MHTML\nMOBI · AZW3 · DjVu · CBZ · CBR',
                                style: TextStyle(color: Color(0xff876c59)),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          itemCount: books.length,
                          itemBuilder: (context, i) {
                            final entry = books[i];
                            final name = entry.substring(
                              entry.indexOf('/') + 1,
                            );
                            final dot = name.lastIndexOf('.');
                            final format = name
                                .substring(dot + 1)
                                .toUpperCase();
                            final cover = cachedCover(
                              entry.split('/').first,
                              format,
                            );
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Material(
                                color: const Color(0xfffffcf7),
                                shape: RoundedRectangleBorder(
                                  side: const BorderSide(color: border),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: ListTile(
                                  key: ValueKey(entry),
                                  onTap: busy
                                      ? null
                                      : () => Navigator.push(
                                          context,
                                          MaterialPageRoute<void>(
                                            builder: (_) => Reader(
                                              id: entry.split('/').first,
                                              title: name.substring(0, dot),
                                              format: format,
                                            ),
                                          ),
                                        ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  horizontalTitleGap: 4,
                                  title: Row(
                                    children: [
                                      Tooltip(
                                        message: 'О книге',
                                        child: InkWell(
                                          onTap: busy
                                              ? null
                                              : () => showInfo(
                                                  cover,
                                                  name.substring(0, dot),
                                                  format,
                                                ),
                                          child: SizedBox(
                                            width: 72,
                                            height: 108,
                                            child: Material(
                                              elevation: 3,
                                              shadowColor: const Color(
                                                0x66492f24,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              clipBehavior: Clip.antiAlias,
                                              child: coverImage(
                                                cover,
                                                small: true,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              name.substring(0, dot),
                                              style: const TextStyle(
                                                fontFamily: 'serif',
                                                fontSize: 19,
                                                color: ink,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              format,
                                              style: const TextStyle(
                                                color: clay,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  trailing: IconButton(
                                    tooltip: 'Удалить книгу',
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: clay,
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            final remove = await showDialog<bool>(
                                              context: context,
                                              builder: (context) => AlertDialog(
                                                backgroundColor: const Color(
                                                  0xfffff8ef,
                                                ),
                                                insetPadding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 20,
                                                    ),
                                                scrollable: true,
                                                content: Text(
                                                  'Удалить «${name.substring(0, dot)}» из библиотеки? Исходный файл останется на устройстве.',
                                                ),
                                                actions: [
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          context,
                                                          false,
                                                        ),
                                                    child: const Text('Отмена'),
                                                  ),
                                                  FilledButton(
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          context,
                                                          true,
                                                        ),
                                                    child: const Text(
                                                      'Удалить',
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                            if (remove == true && mounted) {
                                              await load(
                                                deleteId: entry
                                                    .split('/')
                                                    .first,
                                              );
                                            }
                                          },
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: clay,
                    minimumSize: const Size.fromHeight(56),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: busy ? null : () => load(add: !failed),
                  icon: Icon(failed ? Icons.refresh : Icons.add),
                  label: Text(
                    failed ? 'Повторить' : 'Добавить книгу',
                    style: const TextStyle(fontSize: 17),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
