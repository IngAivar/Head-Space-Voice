part of 'main.dart';

/// Edits a staged Android file before it becomes a library entry.
/// (Позволяет изменить сведения о временном файле Android до записи в библиотеку.)
class AddBook extends StatefulWidget {
  const AddBook({
    super.key,
    required this.file,
    required this.shelves,
    this.initialShelf,
  });
  final String? initialShelf;
  final Map<String, dynamic> file;
  final Set<String> shelves;
  @override
  State<AddBook> createState() => _AddBookState();
}

/// Keeps the import form, shelf choice and cover in a single draft.
/// (Хранит поля формы, выбранную полку и обложку в одном черновике.)
class _AddBookState extends State<AddBook> {
  static const channel = MethodChannel('books');
  static const orange = Color(0xffda7946),
      paper = Color(0xfffaf5eb),
      sand = Color(0xfff2ecdf),
      line = Color(0xffd1c5b4),
      brown = Color(0xff9f805e);
  static const title = 'Полное название';
  late Map<String, dynamic> file = widget.file;
  late final shelves = {...widget.shelves};
  late String shelf = widget.initialShelf ?? 'Неразобранное';
  final fields = <String, String>{};
  Uint8List? embedded, custom;
  bool busy = false, loading = true;
  final form = GlobalKey<FormState>();
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    loadFile();
  }

  @override
  void dispose() {
    scroll.dispose();
    if (file != widget.file) {
      channel.invokeMethod<void>('discardImport', file['path']);
    }
    super.dispose();
  }

  Future<void> loadFile() async {
    final path = file['path'] as String;
    final name = file['name'] as String;
    final dot = name.lastIndexOf('.');
    final format = name.substring(dot + 1).toUpperCase();
    fields
      ..clear()
      ..addAll({
        title: name.substring(0, dot),
        'Автор': '',
        'Аннотация': '',
        'Серия': '',
        'Жанр': '',
        'Язык': '',
        'Формат': format,
        'Издательство': '',
        if (format == 'FB2') 'Год издания': '' else 'Дата издания': '',
        'ISBN': '',
      });
    embedded = custom = null;
    if (format == 'FB2' || format == 'EPUB') {
      try {
        final info = await compute(readDetails, path);
        for (final e in info.entries) {
          if (e.value.trim().isNotEmpty) fields[e.key] = e.value.trim();
        }
        if (file['duplicate'] == true &&
            fields[title] != name.substring(0, dot)) {
          final suffix = RegExp(r' \(\d+\)$')
              .firstMatch(name.substring(0, dot));
          if (suffix != null) fields[title] = fields[title]! + suffix[0]!;
        }
      } catch (_) {
        // A missing metadata section still permits manual entry.
      }
      embedded = await compute(readCover, path);
    }
    if (mounted) setState(() => loading = false);
  }

  void error(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> choose({bool cover = false}) async {
    setState(() => busy = true);
    try {
      if (cover) {
        final bytes = await channel.invokeMethod<Uint8List>('pickCover');
        if (bytes != null) custom = bytes;
      } else {
        final next = await channel.invokeMapMethod<String, dynamic>('add');
        if (next != null) {
          if (!mounted) {
            await channel.invokeMethod<void>('discardImport', next['path']);
            return;
          }
          setState(() {
            file = next;
            loading = true;
          });
          await loadFile();
        }
      }
    } on PlatformException catch (e) {
      error(e.message ?? 'Не удалось открыть файл');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (busy || loading) return;
    if (!form.currentState!.validate()) {
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
      return;
    }
    FocusScope.of(context).unfocus();
    if (file['duplicate'] == true) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: paper,
          content: const Text(
            'Эта книга уже есть в библиотеке. Добавить её как дубликат?',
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
      if (!mounted || confirmed != true) return;
    }
    setState(() => busy = true);
    try {
      final data = {
        for (final e in fields.entries) e.key: e.value.trim(),
        'Полка': shelf,
        if (custom != null) '_cover': 'yes',
      };
      await channel.invokeMethod<void>('finishImport', {
        'path': file['path'],
        'json': jsonEncode(data),
        'cover': custom,
      });
      if (mounted) Navigator.pop(context);
    } on PlatformException catch (e) {
      error(e.message ?? 'Не удалось добавить книгу');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> newShelf() async {
    var name = '';
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: paper,
        title: const Text('Новая полка'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Название полки'),
          onChanged: (v) => name = v.trim(),
          onSubmitted: (v) => Navigator.pop(context, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, name),
            child: const Text('Создать'),
          ),
        ],
      ),
    );
    if (value != null && value.isNotEmpty && mounted) {
      setState(() {
        shelves.add(value);
        shelf = value;
      });
    }
  }

  Widget field(String key, {String? label, String? hint, int lines = 1}) {
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(7),
      borderSide: const BorderSide(color: line),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label ?? key,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 5),
        TextFormField(
          key: ValueKey(key),
          initialValue: fields[key],
          onChanged: (v) => fields[key] = v,
          validator: (v) => key == title && (v ?? '').trim().isEmpty
              ? 'Введите название'
              : null,
          minLines: lines,
          maxLines: lines == 1 ? 1 : 6,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            filled: true,
            fillColor: const Color(0xfffffbf4),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 9,
            ),
            enabledBorder: outline,
            border: outline,
          ),
        ),
      ],
    );
  }

  Widget button(
    String text,
    VoidCallback action, {
    IconData? icon,
    bool large = false,
  }) => FilledButton(
    onPressed: busy || loading ? null : action,
    style: FilledButton.styleFrom(
      backgroundColor: orange,
      foregroundColor: Colors.white,
      minimumSize: Size(0, large ? 41 : 30),
      padding: EdgeInsets.symmetric(horizontal: large ? 14 : 10),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: large ? 18 : 14),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: large ? 15 : 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    ),
  );

  Widget dashed(Widget child, {double radius = 10}) =>
      CustomPaint(foregroundPainter: _DashedFrame(radius), child: child);

  Widget cover() {
    final bytes = custom ?? embedded;
    const prompt = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.image_outlined, color: brown, size: 25),
        SizedBox(height: 6),
        Text(
          '+ Загрузить\nобложку',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: ink),
        ),
      ],
    );
    return Tooltip(
      message: 'Изменить обложку',
      child: InkWell(
        onTap: () => choose(cover: true),
        child: dashed(
          SizedBox(
            width: 84,
            height: 128,
            child: bytes == null
                ? prompt
                : ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => prompt,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget shelfChip(String name, {bool add = false}) {
    final active = !add && name == shelf;
    final icon = add
        ? Icons.add
        : switch (name) {
            'Избранное' => Icons.star,
            'Художественная' => Icons.menu_book,
            'Профессиональное' => Icons.work,
            _ => Icons.folder,
          };
    final chip = InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: add ? newShelf : () => setState(() => shelf = name),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xfffae7d6) : null,
          borderRadius: BorderRadius.circular(24),
          border: add ? null : Border.all(color: active ? orange : line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? orange : brown),
            const SizedBox(width: 5),
            Flexible(child: Text(name, style: const TextStyle(fontSize: 12))),
          ],
        ),
      ),
    );
    return add ? dashed(chip, radius: 24) : chip;
  }

  Widget navigation() => SafeArea(
    top: false,
    child: Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: line)),
      ),
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          for (final (label, icon) in [
            ('Главная', Icons.home),
            ('Полки', Icons.library_books_outlined),
            ('Добавить', Icons.add),
            ('Статистика', Icons.bar_chart),
            ('Настройки', Icons.settings_outlined),
          ])
            Expanded(
              child: InkWell(
                onTap: label == 'Главная' && !busy
                    ? () => Navigator.pop(context)
                    : null,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon == Icons.add)
                      Transform.translate(
                        offset: const Offset(0, -9),
                        child: const CircleAvatar(
                          radius: 20,
                          backgroundColor: orange,
                          child: Icon(Icons.add, color: Colors.white),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 5),
                        child: Icon(
                          icon,
                          color: icon == Icons.home ? orange : Colors.black45,
                          size: 25,
                        ),
                      ),
                    FittedBox(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 10,
                          color: icon == Icons.home ? orange : Colors.black54,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 360;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: paper,
        appBar: AppBar(
          backgroundColor: paper,
          scrolledUnderElevation: 0,
          foregroundColor: ink,
          leadingWidth: 40,
          leading: IconButton(
            tooltip: 'Отмена',
            onPressed: busy ? null : () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          ),
          centerTitle: true,
          titleSpacing: 12,
          title: Text(
            'Добавить книгу',
            style: TextStyle(
              fontFamily: 'serif',
              color: const Color(0xff864c31),
              fontSize: compact ? 16 : 19,
              fontWeight: FontWeight.w600,
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: button('Сохранить', save),
            ),
          ],
        ),
        bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
            ? null
            : navigation(),
        body: loading
            ? const Center(child: CircularProgressIndicator(color: orange))
            : SafeArea(
                bottom: false,
                child: AbsorbPointer(
                  absorbing: busy,
                  child: SingleChildScrollView(
                    controller: scroll,
                    padding: EdgeInsets.fromLTRB(
                      compact ? 11 : 15,
                      10,
                      compact ? 11 : 15,
                      24,
                    ),
                    child: Form(
                      key: form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          dashed(
                            Container(
                              decoration: BoxDecoration(
                                color: sand,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(
                                vertical: 15,
                                horizontal: 8,
                              ),
                              child: Column(
                                children: [
                                  const Icon(
                                    Icons.upload_file_outlined,
                                    color: brown,
                                    size: 41,
                                  ),
                                  const SizedBox(height: 7),
                                  const Text(
                                    'Загрузить другой файл книги',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const Text(
                                    'EPUB, PDF, FB2 и другие форматы',
                                    style: TextStyle(fontSize: 12, color: ink),
                                  ),
                                  const SizedBox(height: 11),
                                  button(
                                    'Выбрать файл на устройстве',
                                    choose,
                                    icon: Icons.folder_open,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    file['name'] as String,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: EdgeInsets.all(compact ? 10 : 14),
                            decoration: BoxDecoration(
                              color: sand,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: line),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    cover(),
                                    const SizedBox(width: 13),
                                    Expanded(
                                      child: Column(
                                        children: [
                                          field(
                                            title,
                                            label: 'Название книги',
                                            hint: 'Введите название книги...',
                                          ),
                                          const SizedBox(height: 11),
                                          field('Автор', hint: 'Имя автора...'),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                field(
                                  'Аннотация',
                                  label: 'Описание / Заметки',
                                  hint:
                                      'Краткое описание или личные заметки...',
                                  lines: 2,
                                ),
                                ExpansionTile(
                                  maintainState: true,
                                  tilePadding: EdgeInsets.zero,
                                  shape: const Border(),
                                  collapsedShape: const Border(),
                                  dense: true,
                                  title: const Text(
                                    'Подробные сведения',
                                    style: TextStyle(fontSize: 13, color: ink),
                                  ),
                                  children: [
                                    for (final key in fields.keys.skip(3))
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 10,
                                        ),
                                        child: field(key),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Выберите полку',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 9),
                          Wrap(
                            spacing: 7,
                            runSpacing: 8,
                            children: [
                              for (final name in shelves) shelfChip(name),
                              shelfChip('Новая полка', add: true),
                            ],
                          ),
                          const SizedBox(height: 20),
                          button(
                            'Добавить в библиотеку',
                            save,
                            icon: Icons.add_circle_outline,
                            large: true,
                          ),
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

/// Paints the dashed outlines of the file, cover and new shelf controls.
/// (Рисует пунктирные рамки выбора файла, обложки и новой полки.)
class _DashedFrame extends CustomPainter {
  const _DashedFrame(this.radius);
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    final paint = Paint()
      ..color = const Color(0xffc7b9a6)
      ..style = PaintingStyle.stroke;
    for (final metric in path.computeMetrics()) {
      for (double i = 0; i < metric.length; i += 6) {
        canvas.drawPath(metric.extractPath(i, i + 3.5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedFrame oldDelegate) => oldDelegate.radius != radius;
}
