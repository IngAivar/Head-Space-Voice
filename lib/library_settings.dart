part of 'main.dart';

const _sortLabels = {
  'read': 'По последнему чтению',
  'added': 'По дате добавления',
  'title': 'По названию',
  'author': 'По автору',
};

/// Opens local data controls using the active settings and library state.
/// (Открывает управление локальными данными для текущих настроек и библиотеки.)
class _LibrarySettings extends StatefulWidget {
  const _LibrarySettings({required this.owner});
  final _SettingsState owner;

  @override
  State<_LibrarySettings> createState() => _LibrarySettingsState();
}

/// Coordinates Android document pickers, library refresh and cache accounting.
/// (Связывает выбор файлов Android с обновлением библиотеки и подсчётом кэша.)
class _LibrarySettingsState extends State<_LibrarySettings> {
  static const channel = MethodChannel('books');
  _SettingsState get owner => widget.owner;
  _LibraryState get library => owner.library;
  bool busy = false;
  int? bytes;

  @override
  void initState() {
    super.initState();
    measure();
  }

  Future<void> measure() async {
    try {
      final disk = await channel.invokeMethod<int>('libraryCache') ?? 0;
      final covers = await Future.wait(
        library.covers.values.map((f) => f.catchError((Object _) => null)),
      );
      final total =
          disk +
          PaintingBinding.instance.imageCache.currentSizeBytes +
          covers.fold<int>(0, (n, cover) => n + (cover?.length ?? 0));
      if (mounted) setState(() => bytes = total);
    } on PlatformException {
      if (mounted) setState(() => bytes = -1);
    }
  }

  void notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
    } on PlatformException catch (error) {
      notify(error.message ?? 'Не удалось выполнить действие');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> choose(
    String title,
    String key,
    Map<Object, String> options,
    Object current,
  ) async {
    final choice = await showDialog<Object>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: paper,
        title: Text(title),
        children: [
          for (final item in options.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, item.key),
              child: Row(
                children: [
                  Icon(
                    item.key == current
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: clay,
                    size: 19,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(item.value, style: TextStyle(color: ink)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    await run(() async {
      await owner.save({key: choice});
      if (mounted) library.updateLibraryOptions(owner.prefs);
    });
  }

  void clearImages() {
    library.covers.clear();
    PaintingBinding.instance.imageCache.clear();
  }

  Future<void> restore() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: paper,
        scrollable: true,
        title: const Text('Восстановить библиотеку?'),
        content: const Text(
          'Выберите свой ZIP-архив. Для совпадающих книг данные чтения, правки и обложки заменятся данными из копии. Остальные книги и полки сохранятся.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Выбрать архив'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await run(() async {
      final count = await channel.invokeMethod<int>('importLibrary');
      if (count == null || !mounted) return;
      clearImages();
      await library.load();
      if (!mounted) return;
      notify('Восстановлено книг: $count');
      await measure();
    });
  }

  @override
  Widget build(BuildContext context) {
    const deletion = {
      false: 'Только из библиотеки',
      true: 'Вместе с исходным файлом',
    };
    const order = 'Сортировка по умолчанию';
    const removal = 'При удалении книги';
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: paper,
        appBar: AppBar(
          backgroundColor: paper,
          foregroundColor: clay,
          title: const Text(
            'Моя библиотека',
            style: TextStyle(
              fontFamily: 'serif',
              fontSize: 21,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: AbsorbPointer(
                absorbing: busy,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(13, 0, 13, 22),
                  children: [
                    if (busy) LinearProgressIndicator(color: orange),
                    owner.group('Книги', [
                      owner.row(
                        Icons.delete_outline,
                        removal,
                        () => choose(
                          removal,
                          'deleteOriginal',
                          deletion,
                          library.deleteOriginal,
                        ),
                        subtitle: deletion[library.deleteOriginal],
                      ),
                      owner.row(
                        Icons.sort,
                        order,
                        () => choose(
                          order,
                          'librarySort',
                          _sortLabels,
                          library.sortBy,
                        ),
                        subtitle: _sortLabels[library.sortBy],
                      ),
                    ]),
                    owner.group('Локальная резервная копия', [
                      owner.row(
                        Icons.file_upload_outlined,
                        'Экспорт',
                        () => run(() async {
                          final count = await channel.invokeMethod<int>(
                            'exportLibrary',
                          );
                          if (count != null) {
                            notify('Копия сохранена. Книг: $count');
                          }
                        }),
                        subtitle: 'Книги, полки, прогресс, закладки, цитаты, обложки и правки',
                      ),
                      owner.row(
                        Icons.file_download_outlined,
                        'Импорт',
                        restore,
                        subtitle: 'Восстановить библиотеку из ZIP-архива',
                      ),
                    ]),
                    owner.group('Хранилище', [
                      owner.row(
                        Icons.cleaning_services_outlined,
                        'Очистить кэш',
                        () => run(() async {
                          await channel.invokeMethod<int>('clearLibraryCache');
                          clearImages();
                          await measure();
                          notify('Кэш очищен');
                        }),
                        subtitle: 'Временные файлы и кэш изображений',
                        value: bytes == null
                            ? '…'
                            : bytes! < 0
                            ? 'Нет данных'
                            : library.size(bytes!),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
