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

class Library extends StatefulWidget {
  const Library({super.key});
  @override
  State<Library> createState() => _LibraryState();
}

class _LibraryState extends State<Library> {
  static const channel = MethodChannel('books');
  List<String> books = [];
  bool busy = true;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool add = false}) async {
    setState(() => busy = true);
    try {
      if (add) await channel.invokeMethod<void>('add');
      final names = await channel.invokeListMethod<String>('list');
      books = names ?? [];
      failed = false;
    } catch (error) {
      failed = !add;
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
                                'EPUB  ·  FB2  ·  PDF',
                                style: TextStyle(color: Color(0xff876c59)),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          itemCount: books.length,
                          itemBuilder: (context, i) {
                            final name = books[i];
                            final dot = name.lastIndexOf('.');
                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              decoration: BoxDecoration(
                                color: const Color(0xfffffcf7),
                                border: Border.all(color: border),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.all(12),
                                leading: const Icon(
                                  Icons.book_outlined,
                                  color: clay,
                                  size: 32,
                                ),
                                title: Text(
                                  name.substring(0, dot),
                                  style: const TextStyle(
                                    fontFamily: 'serif',
                                    fontSize: 19,
                                    color: ink,
                                  ),
                                ),
                                subtitle: Text(
                                  name.substring(dot + 1).toUpperCase(),
                                  style: const TextStyle(color: clay),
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

