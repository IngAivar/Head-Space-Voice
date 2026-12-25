part of 'main.dart';

/// Connects the settings screen to the current library and navigation.
/// (Связывает экран настроек с текущей библиотекой и навигацией.)
class _Settings extends StatefulWidget {
  const _Settings({
    required this.library,
    required this.navigation,
    required this.openShelves,
  });
  final _LibraryState library;
  final Widget navigation;
  final VoidCallback openShelves;
  @override
  State<_Settings> createState() => _SettingsState();
}

/// Persists reader preferences and shares goals with the statistics screen.
/// (Сохраняет параметры читалки и использует общие цели со статистикой.)
class _SettingsState extends State<_Settings> {
  static const channel = MethodChannel('books');

  Map<String, dynamic> prefs = {}, info = {};
  int font = 18;
  bool loaded = false, failed = false, requesting = false;
  _LibraryState get library => widget.library;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      info =
          await channel.invokeMapMethod<String, dynamic>('settingsInfo') ?? {};
      prefs = jsonDecode(
        await channel.invokeMethod<String>('preferences') ?? '{}',
      );
      font = await channel.invokeMethod<int>('fontSize') ?? 18;
      if (mounted) setState(() => loaded = true);
    } on PlatformException {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> save(Map<String, dynamic> changes) async {
    final next = {...prefs, ...changes};
    await channel.invokeMethod<String>('preferences', jsonEncode(next));
    if (mounted) setState(() => prefs = next);
  }

  Future<void> dialog(String title, Widget body) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: paper,
      scrollable: true,
      title: Text(title),
      content: body,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Закрыть'),
        ),
      ],
    ),
  );
  Future<void> configure(
    String title,
    Widget Function(StateSetter refresh) content,
    Future<void> Function() apply,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: paper,
        title: Text(title),
        scrollable: true,
        content: StatefulBuilder(builder: (_, refresh) => content(refresh)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (ok == true) await apply();
  }

  void fonts() {
    int size = font;
    String family = prefs['family'] ?? 'serif';
    double spacing = prefs['spacing'] ?? 1.45;
    configure(
      'Настройки шрифтов и текста',
      (refresh) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Вечер был тихим. На столе лежала раскрытая книга.',
            style: TextStyle(
              fontFamily: family,
              fontSize: size.toDouble(),
              height: spacing,
              color: ink,
            ),
          ),
          DropdownButton<String>(
            value: family,
            isExpanded: true,
            items: const [
              DropdownMenuItem(value: 'serif', child: Text('С засечками')),
              DropdownMenuItem(value: 'sans-serif', child: Text('Без засечек')),
              DropdownMenuItem(value: 'monospace', child: Text('Моноширинный')),
            ],
            onChanged: (v) => refresh(() => family = v!),
          ),
          Text('Размер шрифта: $size'),
          Slider(
            value: size.toDouble(),
            min: 12,
            max: 30,
            divisions: 18,
            onChanged: (v) => refresh(() => size = v.round()),
          ),
          Text('Высота строк: ${spacing.toStringAsFixed(2)}'),
          Slider(
            value: spacing,
            min: 1.15,
            max: 1.95,
            divisions: 16,
            onChanged: (v) => refresh(() => spacing = v),
          ),
        ],
      ),
      () async {
        await channel.invokeMethod<int>('fontSize', size);
        font = size;
        await save({'family': family, 'spacing': spacing});
      },
    );
  }

  Future<void> theme() async {
    final choice = await showDialog<ReadingTheme>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: paper,
        title: const Text('Тема приложения'),
        children: [
          for (final option in ReadingTheme.values)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
              child: Material(
                color: option.page,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: option == currentTheme ? option.accent : option.line,
                  ),
                ),
                child: ListTile(
                  leading: Text(
                    'Aa',
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 20,
                      color: option.text,
                    ),
                  ),
                  title: Text(
                    option.label,
                    style: TextStyle(color: option.text),
                  ),
                  trailing: option == currentTheme
                      ? Icon(Icons.check, color: option.accent)
                      : null,
                  onTap: () => Navigator.pop(ctx, option),
                ),
              ),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    try {
      await applyTheme(choice, prefs);
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось сохранить тему')),
      );
    }
    if (mounted) setState(() {});
  }

  void gestures() {
    bool taps = prefs['taps'] ?? true, swipe = prefs['swipe'] ?? true;
    configure(
      'Жесты и перелистывание',
      (refresh) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Касания по краям'),
            subtitle: const Text(
              'Центр страницы скрывает и показывает панели.',
            ),
            value: taps,
            onChanged: (v) => refresh(() {
              taps = v;
              if (!v) swipe = true;
            }),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Смахивание'),
            value: swipe,
            onChanged: (v) => refresh(() {
              swipe = v;
              if (!v) taps = true;
            }),
          ),
        ],
      ),
      () => save({'taps': taps, 'swipe': swipe}),
    );
  }

  Future<void> notes() async {
    final lines = <String>[];
    for (final book in library.books.toList()) {
      final args = {'id': library.idOf(book)};
      final marks =
          await channel.invokeListMethod<String>('bookmarks', args) ?? [];
      final quotes =
          await channel.invokeListMethod<String>('quotes', args) ?? [];
      if (marks.isEmpty && quotes.isEmpty) continue;
      lines.add(library.title(book));
      for (final m in marks) {
        final name = m.split(':').skip(2).join(':');
        lines.add('• ${name.isEmpty ? "Закладка" : name}');
      }
      for (final q in quotes) {
        lines.add('«$q»');
      }
      lines.add('');
    }
    if (!mounted) return;
    await dialog(
      'Закладки и заметки',
      SelectableText(
        lines.isEmpty
            ? 'В библиотеке пока нет закладок и цитат.'
            : lines.join('\n'),
      ),
    );
  }

  Future<void> reminder(bool enabled) async {
    if (requesting) return;
    setState(() => requesting = true);
    try {
      final actual =
          await channel.invokeMethod<bool>('reminder', enabled) ?? false;
      if (!mounted) return;
      setState(() => info['reminder'] = actual);
      if (enabled && !actual) {
        await dialog(
          'Уведомления отключены',
          const Text(
            'Разрешите уведомления для Headspace Voice в настройках Android.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => requesting = false);
    }
  }

  Future<void> goals() async {
    final values = await _StatisticsState.changeGoals(
      context,
      info['goal'] ?? 30,
      info['minutes'] ?? 30,
    );
    if (values == null || !mounted) return;
    setState(() {
      info['goal'] = values.$1;
      info['minutes'] = values.$2;
    });
  }

  Widget row(
    IconData icon,
    String name,
    VoidCallback tap, {
    String? subtitle,
    String? value,
    Widget? toggle,
  }) => InkWell(
    onTap: tap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 17, color: ink),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 13,
                    color: ink,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 10.5, color: muted),
                  ),
              ],
            ),
          ),
          if (value != null)
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ),
          toggle ??
              Icon(Icons.chevron_right, color: currentTheme.muted, size: 17),
        ],
      ),
    ),
  );
  Widget group(String title, List<Widget> rows) => Container(
    margin: const EdgeInsets.only(top: 14),
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: sand,
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 11),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 10.5,
              color: muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        for (final r in rows) ...[Divider(height: 1, color: border), r],
      ],
    ),
  );
  Widget toggle(bool value, ValueChanged<bool> change) => SizedBox(
    height: 25,
    width: 41,
    child: FittedBox(
      child: Switch(
        value: value,
        activeThumbColor: Colors.white,
        activeTrackColor: orange,
        onChanged: change,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final count = library.countLabel(library.books.length);
    final cache = PaintingBinding.instance.imageCache;
    final alerts = info['reminder'] == true,
        feedback = prefs['feedback'] == true;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              children: [
                Expanded(
                  child: !loaded
                      ? Center(
                          child: failed
                              ? TextButton(
                                  onPressed: load,
                                  child: const Text('Повторить загрузку'),
                                )
                              : const CircularProgressIndicator(),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(13, 20, 13, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Настройки',
                                          style: TextStyle(
                                            fontFamily: 'serif',
                                            fontSize: 22,
                                            fontWeight: FontWeight.bold,
                                            color: clay,
                                          ),
                                        ),
                                        Text(
                                          'Версия ${info["version"] ?? "0.4.10"} · Личная библиотека',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        library.wip('Выход из аккаунта'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: clay,
                                      side: BorderSide(color: border),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                    ),
                                    icon: const Icon(Icons.logout, size: 15),
                                    label: const Text(
                                      'Выйти',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Material(
                                color: sand,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: BorderSide(color: border),
                                ),
                                child: ListTile(
                                  onTap: () => library.wip('Профиль'),
                                  leading: Icon(
                                    Icons.account_circle_outlined,
                                    color: clay,
                                    size: 36,
                                  ),
                                  title: const Text(
                                    'Моя библиотека',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    count,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: muted,
                                    ),
                                  ),
                                  trailing: Text(
                                    'Локально',
                                    style: TextStyle(color: clay, fontSize: 11),
                                  ),
                                ),
                              ),
                              group('Оформление', [
                                row(
                                  Icons.contrast,
                                  'Тема приложения',
                                  theme,
                                  value: currentTheme.label,
                                ),
                              ]),
                              group('Библиотека и файлы', [
                                row(
                                  Icons.folder_outlined,
                                  'Папки и источники',
                                  () => dialog(
                                    'Папки и источники',
                                    SelectableText(
                                      'Книги хранятся во внутренней папке приложения. Файлы выбираются через системный диалог Android.\n\n${info["path"] ?? ""}',
                                    ),
                                  ),
                                  subtitle: 'Локальное хранение',
                                ),
                                row(
                                  Icons.library_books_outlined,
                                  'Управление полками',
                                  widget.openShelves,
                                ),
                                row(Icons.delete_outline, 'Очистить кэш', () {
                                  cache.clear();
                                  library.covers.clear();
                                  setState(() {});
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Кэш изображений очищен'),
                                    ),
                                  );
                                }, value: library.size(cache.currentSizeBytes)),
                              ]),
                              group('Чтение и ридер', [
                                row(
                                  Icons.text_fields,
                                  'Настройки шрифтов и текста',
                                  fonts,
                                  subtitle: 'Шрифт, размер $font, высота строк',
                                ),
                                row(
                                  Icons.touch_app_outlined,
                                  'Жесты и перелистывание',
                                  gestures,
                                  subtitle: 'Зоны тапа, перелистывание страниц',
                                ),
                                row(
                                  Icons.bookmark_border,
                                  'Закладки и заметки',
                                  notes,
                                ),
                              ]),
                              group('Уведомления и цели', [
                                row(
                                  Icons.notifications_none,
                                  'Напоминания о чтении',
                                  () => reminder(!alerts),
                                  subtitle: 'Ежедневно около 20:00',
                                  toggle: toggle(alerts, reminder),
                                ),
                                row(
                                  Icons.track_changes,
                                  'Цели и ударный режим',
                                  goals,
                                  subtitle:
                                      'Цель ежедневно ${info["minutes"] ?? 30} мин',
                                ),
                                row(
                                  Icons.volume_up_outlined,
                                  'Звуки и тактильный отклик',
                                  () => save({'feedback': !feedback}),
                                  toggle: toggle(
                                    feedback,
                                    (v) => save({'feedback': v}),
                                  ),
                                ),
                              ]),
                              group('О приложении', [
                                row(
                                  Icons.help_outline,
                                  'Справка и поддержка',
                                  () => dialog(
                                    'Справка и поддержка',
                                    const SelectableText(
                                      'Нажмите + для выбора книги. В читалке коснитесь центра для показа панелей, краёв — для смены страницы. Проведите пальцем вверх или вниз слева для изменения яркости.\n\nПроект и обратная связь:\nhttps://github.com/IngAivar/Head-Space-Voice',
                                    ),
                                  ),
                                ),
                                row(
                                  Icons.star_border,
                                  'Оценить приложение',
                                  () => library.wip('Оценить приложение'),
                                ),
                                row(
                                  Icons.lock_outline,
                                  'Политика конфиденциальности',
                                  () => dialog(
                                    'Политика конфиденциальности',
                                    const Text(
                                      'Книги, закладки, цитаты, настройки и история чтения хранятся на устройстве. При удалении приложения локальные данные удаляются. Когда вы делитесь текстом или статистикой, выбранное приложение получает переданные данные.',
                                    ),
                                  ),
                                ),
                              ]),
                            ],
                          ),
                        ),
                ),
                widget.navigation,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
