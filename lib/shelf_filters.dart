part of 'main.dart';

/// Keeps book filters independent of the saved library settings.
/// (Хранит фильтры книг отдельно от сохранённых настроек библиотеки.)
class _ShelfFilters {
  const _ShelfFilters({
    this.status,
    this.shelf,
    this.format,
    this.author,
    this.sort,
  });

  final String? status, shelf, format, author, sort;

  bool get active =>
      status != null ||
      shelf != null ||
      format != null ||
      author != null ||
      sort != null;
}

typedef _ShelfResult = ({_ShelfFilters filters, bool reset});

Future<_ShelfResult?> _showShelfFilters(
  BuildContext context,
  _ShelfFilters current,
  String defaultSort,
  List<String> formats,
  List<String> authors, {
  Set<String>? shelves,
}) {
  var status = current.status;
  var shelf = current.shelf;
  var format = current.format;
  var author = current.author;
  var sort = current.sort ?? defaultSort;
  return showModalBottomSheet<_ShelfResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: paper,
    showDragHandle: true,
    builder: (ctx) {
      Widget picker(
        String label,
        String? initial,
        Map<String, String> options,
        ValueChanged<String?> change,
      ) {
        return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: DropdownButtonFormField<String>(
            initialValue: initial ?? '',
            isExpanded: true,
            menuMaxHeight: 340,
            dropdownColor: currentTheme.surface,
            style: TextStyle(color: ink, fontSize: 14),
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final item in options.entries)
                DropdownMenuItem(
                  value: item.key,
                  child: Text(item.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => change(v == '' ? null : v),
          ),
        );
      }

      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Фильтры и сортировка',
                style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 20,
                  color: clay,
                  fontWeight: FontWeight.bold,
                ),
              ),
              picker('Статус чтения', status, const {
                '': 'Все книги',
                'new': 'Не начатые',
                'reading': 'В процессе чтения',
                'done': 'Прочитанные',
              }, (v) => status = v),
              if (shelves != null)
                picker('Полка', shelf, {
                  '': 'Все полки',
                  for (final name in shelves) name: name,
                  if (shelf != null) shelf!: shelf!,
                }, (v) => shelf = v),
              picker('Формат файла', format, {
                '': 'Все форматы',
                for (final f in formats) f: f,
                if (format != null) format!: format!,
              }, (v) => format = v),
              picker('Автор', author, {
                '': 'Все авторы',
                for (final a in authors) a: a,
                if (author != null) author!: author!,
              }, (v) => author = v),
              picker('Сортировка', sort, {
                'added': 'По дате добавления',
                'read': shelves == null
                    ? 'По последнему открытию'
                    : 'По последнему чтению',
                'title': 'По названию (А–Я)',
                'progress': 'По прогрессу чтения',
                if (defaultSort == 'author') 'author': 'По автору',
              }, (v) => sort = v!),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: orange,
                  foregroundColor: currentTheme.onButton,
                ),
                onPressed: () => Navigator.pop(ctx, (
                  filters: _ShelfFilters(
                    status: status,
                    shelf: shelf,
                    format: format,
                    author: author,
                    sort: sort == defaultSort ? null : sort,
                  ),
                  reset: false,
                )),
                child: const Text('Применить'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, (
                  filters: const _ShelfFilters(),
                  reset: true,
                )),
                child: const Text('Сбросить фильтры'),
              ),
            ],
          ),
        ),
      );
    },
  );
}
