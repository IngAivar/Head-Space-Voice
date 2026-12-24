part of 'reader.dart';

/// Shares compact match offsets between the results list and the reader.
/// (Хранит смещения совпадений для списка результатов и читалки.)
class _Results {
  final BookSearch book;
  final String query;
  final Uint32List offsets;
  _Results(this.book, this.query, this.offsets);
  int get length => offsets.length ~/ 2;
  Place start(int i) => book.position(offsets[2 * i]);
  (Place, Place) range(int i) => (start(i), book.position(offsets[2 * i + 1]));
}

/// Displays the reader's search field and a list of individual occurrences.
/// (Показывает строку поиска и список отдельных совпадений в книге.)
class _SearchScreen extends StatefulWidget {
  final Layout layout;
  final _Results? previous;
  final int active;
  const _SearchScreen({
    required this.layout,
    required this.previous,
    required this.active,
  });

  @override
  State<_SearchScreen> createState() => _SearchScreenState();
}

/// Debounces changes and discards results from superseded queries.
/// (Откладывает поиск при наборе и отбрасывает результаты устаревших запросов.)
class _SearchScreenState extends State<_SearchScreen> {
  late final book =
      widget.previous?.book ?? BookSearch(widget.layout.book.paragraphs);
  late final input = TextEditingController(text: widget.previous?.query);
  late _Results? matches = widget.previous;
  late final scroll = ScrollController(
    initialScrollOffset: widget.active * 104.0,
  );
  Timer? timer;
  int revision = 0;

  @override
  void dispose() {
    timer?.cancel();
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  void update(String value) {
    timer?.cancel();
    final request = ++revision;
    final query = value.trim();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() => matches = null);
    if (query.isEmpty) return;
    timer = Timer(const Duration(milliseconds: 220), () async {
      final args = (book.text, query);
      final offsets = book.text.length < 50000
          ? BookSearch.find(args)
          : await compute(BookSearch.find, args);
      if (mounted && request == revision) {
        setState(() => matches = _Results(book, query, offsets));
      }
    });
  }

  Widget row(_Results results, int i) {
    final (p, o) = results.start(i);
    final page = widget.layout.locate((
      p,
      o + (p == 0 ? widget.layout.book.imagesBefore[0]?.length ?? 0 : 0),
    ));
    final from = results.offsets[2 * i], to = results.offsets[2 * i + 1];
    final text = book.text;
    final left = (from - 22).clamp(0, from);
    final right = (to + 54).clamp(to, text.length);
    String clean(int a, int b) =>
        text.substring(a, b).replaceAll(RegExp(r'\s+'), ' ');
    return InkWell(
      onTap: () => Navigator.pop(context, (results, i)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Страница ${page + 1}',
              style: const TextStyle(color: _clay, fontSize: 13),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${left > 0 ? '…' : ''}${clean(left, from)}',
                    ),
                    TextSpan(
                      text: clean(from, to),
                      style: const TextStyle(
                        backgroundColor: Color(0xffffdf99),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    TextSpan(
                      text:
                          '${clean(to, right)}${right < text.length ? '…' : ''}',
                    ),
                  ],
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _ink,
                  fontFamily: 'serif',
                  fontSize: 16,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final results = matches;
    return Scaffold(
      backgroundColor: const Color(0xfffff8ef),
      appBar: AppBar(
        backgroundColor: _panelColor,
        foregroundColor: _ink,
        shape: const Border(bottom: _panelLine),
        titleSpacing: 0,
        title: TextField(
          controller: input,
          autofocus: widget.previous == null,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration.collapsed(
            hintText: 'Поиск по книге',
          ),
          onChanged: update,
        ),
        actions: [
          if (input.text.isNotEmpty)
            IconButton(
              tooltip: 'Очистить запрос',
              icon: const Icon(Icons.close),
              onPressed: () {
                input.clear();
                update('');
              },
            ),
        ],
      ),
      body: SafeArea(
        child: results == null
            ? Center(
                child: input.text.trim().isEmpty
                    ? const Text('Введите слово или фразу')
                    : const CircularProgressIndicator(),
              )
            : results.length == 0
            ? const Center(child: Text('Ничего не найдено'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                    child: Text(
                      'Совпадений: ${results.length}',
                      style: const TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      controller: scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemExtent: 104,
                      itemCount: results.length,
                      itemBuilder: (_, i) => row(results, i),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
