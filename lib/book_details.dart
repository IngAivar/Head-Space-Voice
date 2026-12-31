part of 'main.dart';

/// Shows editable metadata for one library copy before opening Reader.
/// (Показывает редактируемые сведения об одной копии книги перед запуском читалки.)
class BookDetails extends StatefulWidget {
  const BookDetails({
    super.key,
    required this.id,
    required this.title,
    required this.format,
    required this.cover,
    required this.saved,
    required this.shelves,
    required this.onSaved,
    required this.onDelete,
    this.onRead,
  });
  final Set<String> shelves;
  final VoidCallback? onRead;
  final Future<bool> Function() onDelete;
  final String id, title, format;
  final Future<Uint8List?> cover;
  final Map<String, String> saved;
  final void Function(Map<String, String>, Uint8List?) onSaved;
  @override
  State<BookDetails> createState() => _BookDetailsState();
}

/// Merges embedded metadata with local edits and keeps drafts separate.
/// (Объединяет метаданные файла с локальными правками и хранит черновик отдельно.)
class _BookDetailsState extends State<BookDetails> {
  static const channel = MethodChannel('books');
  static const titleKey = 'Полное название';
  late final fields = <String, String>{
    titleKey: widget.title,
    'Автор': '',
    'Полка': 'Неразобранное',
    'Серия': '',
    'Жанр': '',
    'Язык': '',
    'Формат': widget.format,
    'Издательство': '',
    if (widget.format == 'FB2') 'Год издания': '' else 'Дата издания': '',
    'ISBN': '',
    'Аннотация': '',
  };
  final draft = <String, String>{};
  Set<String> assigned = {};
  Set<String> pendingShelves = {};
  final form = GlobalKey<FormState>();
  bool loading = true, editing = false, busy = false, resume = false;
  Uint8List? replacement, selected;
  late bool custom = widget.saved['_cover'] == 'yes';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final args = {'id': widget.id};
    try {
      final point = await channel.invokeMethod<String>('position', args);
      resume = point != null && point != '0:0';
      if (widget.format == 'FB2' || widget.format == 'EPUB') {
        final path = await channel.invokeMethod<String>('open', args);
        if (path != null) {
          final info = await compute(readDetails, path);
          for (final entry in info.entries) {
            if (entry.value.trim().isNotEmpty) {
              fields[entry.key] = entry.value.trim();
            }
          }
        }
      }
    } catch (_) {
      // Keep the filename and local edits available even for a damaged file.
    }
    fields.addAll(widget.saved);
    assigned = _bookShelves(fields);
    fields.remove('_extraShelves');
    fields.remove('_cover');
    if (fields['Полка']!.trim().isEmpty) fields['Полка'] = 'Неразобранное';
    if (mounted) setState(() => loading = false);
  }

  Future<void> pick() async {
    setState(() => busy = true);
    try {
      final image = await channel.invokeMethod<Uint8List>('pickCover');
      if (image != null) selected = image;
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось открыть изображение')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    form.currentState!.save();
    final data = {...draft, if (custom || selected != null) '_cover': 'yes'};
    if (assigned.length > 1) _setShelves(data, pendingShelves);
    setState(() => busy = true);
    try {
      await channel.invokeMethod<void>('saveDescription', {
        'id': widget.id,
        'json': jsonEncode(data),
        'cover': selected,
      });
      if (!mounted) return;
      fields.addAll(draft);
      assigned = _bookShelves(data);
      fields['Полка'] = assigned.first;
      draft.clear();

      replacement = selected ?? replacement;
      custom = data.containsKey('_cover');
      widget.onSaved(data, selected);
      selected = null;
      editing = false;
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось сохранить изменения')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget shelfPicker() {
    if (assigned.length > 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Полки', style: TextStyle(color: clay)),
          for (final name in {
            ...assigned,
            ...widget.shelves,
          }..remove(_unsorted))
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(name),
              value: pendingShelves.contains(name),
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      if (v == true) {
                        pendingShelves.add(name);
                      } else {
                        pendingShelves.remove(name);
                      }
                    }),
            ),
          if (pendingShelves.isEmpty) const Text(_unsorted),
        ],
      );
    }
    final current = fields['Полка']!;
    return DropdownButtonFormField<String>(
      initialValue: current,
      isExpanded: true,
      dropdownColor: currentTheme.surface,
      style: TextStyle(fontSize: 16, color: ink),
      icon: Icon(Icons.expand_more, color: clay),
      decoration: InputDecoration(
        labelText: 'Полка',
        border: OutlineInputBorder(),
        prefixIcon: Icon(Icons.folder_outlined, color: clay),
      ),
      items: [
        for (final name in {...widget.shelves, current})
          DropdownMenuItem(
            value: name,
            child: Text(name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onSaved: (value) => draft['Полка'] = value ?? current,
      onChanged: busy ? null : (value) => draft['Полка'] = value ?? current,
    );
  }

  void openReader({bool narrate = false}) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Reader(
          onRead: widget.onRead,
          id: widget.id,
          title: fields[titleKey]!,
          format: widget.format,
          edits: fields,
          startNarration: narrate,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final image = selected ?? replacement;
    final heading = TextStyle(
      fontFamily: 'serif',
      color: ink,
      fontSize: 24,
      fontWeight: FontWeight.w600,
    );
    final fallback = Icon(Icons.book_outlined, size: 72, color: clay);
    final separateRow =
        !editing &&
        !loading &&
        (MediaQuery.sizeOf(context).width < 380 ||
            MediaQuery.textScalerOf(context).scale(14) > 16);
    final readingActions = <Widget>[
      if (!editing &&
          !const {
            'CBZ',
            'CBR',
            'DJVU',
            'DJV',
          }.contains(widget.format.toUpperCase()))
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: IconButton.filled(
            tooltip: 'Читать вслух',
            style: IconButton.styleFrom(
              backgroundColor: clay,
              foregroundColor: currentTheme.onButton,
            ),
            icon: const Icon(Icons.volume_up_rounded),
            onPressed: busy ? null : () => openReader(narrate: true),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: clay,
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          onPressed: busy
              ? null
              : editing
              ? save
              : () => openReader(),
          child: Text(
            editing
                ? 'Сохранить'
                : resume
                ? 'Продолжить'
                : 'Читать',
          ),
        ),
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: ink,
        leading: editing
            ? IconButton(
                tooltip: 'Отмена',
                onPressed: busy
                    ? null
                    : () => setState(() {
                        editing = false;
                        selected = null;
                        draft.clear();
                      }),
                icon: const Icon(Icons.close),
              )
            : null,
        leadingWidth: 40,
        titleSpacing: 0,
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'О книге',
            style: TextStyle(fontFamily: 'serif', fontSize: 21),
          ),
        ),
        actions: loading
            ? null
            : [
                if (!editing) ...[
                  IconButton(
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 48,
                    ),
                    tooltip: 'Изменить',
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            pendingShelves = {...assigned};
                            editing = true;
                          }),
                    icon: Icon(Icons.edit_outlined, color: clay),
                  ),
                  IconButton(
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 48,
                    ),
                    tooltip: 'Удалить книгу',
                    icon: Icon(Icons.delete_outline, color: clay),
                    onPressed: busy
                        ? null
                        : () async {
                            setState(() => busy = true);
                            final deleted = await widget.onDelete();
                            if (!context.mounted) return;
                            setState(() => busy = false);
                            if (deleted &&
                                ModalRoute.of(context)?.isCurrent == true) {
                              Navigator.pop(context);
                            }
                          },
                  ),
                ],
                if (!separateRow) ...readingActions,
              ],
        bottom: separateRow
            ? PreferredSize(
                preferredSize: const Size.fromHeight(52),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: readingActions,
                  ),
                ),
              )
            : null,
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: SingleChildScrollView(
                key: ValueKey(editing),
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 32),
                child: Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Material(
                          elevation: 4,
                          color: currentTheme.surface,
                          borderRadius: BorderRadius.circular(8),
                          clipBehavior: Clip.antiAlias,
                          child: SizedBox(
                            width: 156,
                            height: 222,
                            child: FutureBuilder<Uint8List?>(
                              future: widget.cover,
                              builder: (_, snapshot) {
                                final bytes = image ?? snapshot.data;
                                return bytes == null
                                    ? fallback
                                    : Image.memory(
                                        bytes,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, _, _) => fallback,
                                      );
                              },
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (editing) ...[
                        TextButton(
                          onPressed: busy ? null : pick,
                          child: const Text('Изменить обложку'),
                        ),
                        for (final e in fields.entries)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: e.key == 'Полка'
                                ? shelfPicker()
                                : TextFormField(
                                    initialValue: e.value,
                                    enabled: !busy,
                                    maxLines: e.key == 'Аннотация' ? null : 1,
                                    decoration: InputDecoration(
                                      labelText: e.key,
                                      border: const OutlineInputBorder(),
                                    ),
                                    validator: (v) =>
                                        e.key == titleKey &&
                                            (v ?? '').trim().isEmpty
                                        ? 'Введите название'
                                        : null,
                                    onSaved: (v) =>
                                        draft[e.key] = (v ?? '').trim(),
                                  ),
                          ),
                      ] else ...[
                        Text(
                          fields[titleKey]!,
                          textAlign: TextAlign.center,
                          style: heading,
                        ),
                        if (fields['Автор']!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              fields['Автор']!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: clay, fontSize: 18),
                            ),
                          ),
                        const SizedBox(height: 18),
                        for (final e in fields.entries.skip(2))
                          if (e.value.isNotEmpty) ...[
                            if (e.key == 'Аннотация')
                              Divider(color: border, height: 30),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Text.rich(
                                TextSpan(
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 16,
                                    height: 1.4,
                                  ),
                                  children: [
                                    TextSpan(
                                      text: e.key == 'Аннотация'
                                          ? 'Аннотация\n'
                                          : '${e.key}  ',
                                      style: TextStyle(
                                        color: clay,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    TextSpan(
                                      text: e.key == 'Полка'
                                          ? assigned.join(', ')
                                          : e.value,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        BookQuotes(id: widget.id),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
