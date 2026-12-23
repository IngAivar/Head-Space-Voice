import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'book_text.dart';
import 'pagination.dart';
import 'pdf_view.dart';

part 'reader_selection.dart';

const _books = MethodChannel('books');

/// Opens a library entry by its unique copy ID.
/// (Открывает запись библиотеки по её идентификатору, отдельному для каждой копии.)
class Reader extends StatefulWidget {
  final String id;
  final String title;
  final String? format;
  final Map<String, String> edits;
  const Reader({
    this.edits = const {},
    super.key,
    required this.id,
    required this.title,
    this.format,
  });
  @override
  State<Reader> createState() => _ReaderState();
}

/// Preserves reading position across font, toolbar and PDF mode changes.
/// (Хранит место чтения при смене шрифта, панелей и режима PDF.)
class _ReaderState extends State<Reader> {
  late final content = open();
  Place point = (0, 0);
  Place? previous;
  final toolbar = ValueNotifier<({_PagesState pages, int index, Place? mark})?>(
    null,
  );
  final bookmarks = <Place>{};

  Future<void> changeBookmark(Place place) async {
    final adding = !bookmarks.contains(place);
    void update(bool add) {
      if (add) {
        bookmarks.add(place);
      } else {
        bookmarks.remove(place);
      }
    }

    setState(() => update(adding));
    try {
      await _books.invokeListMethod<String>('bookmarks', {
        'id': widget.id,
        'points': [for (final (p, offset) in bookmarks) '$p:$offset'],
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() => update(!adding));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось сохранить закладки')),
      );
    }
  }

  bool hidden = false;
  bool brightnessChanged = false;
  bool imageBook = false;
  bool reflow = false, extracting = false, crop = true;
  BookText? pdfBook;
  bool scan = false;

  Future<void> explainPdfFont() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xfffff8ef),
      scrollable: true,
      title: const Text('Размер шрифта сейчас недоступен'),
      content: Text(
        scan
            ? 'В этом PDF нет доступного текста. Изменить размер шрифта нельзя. Увеличьте лист двумя пальцами.'
            : 'В оригинале PDF размер шрифта изменить нельзя. Переключитесь в режим чтения, чтобы настроить шрифт.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Понятно'),
        ),
      ],
    ),
  );

  static const fullPdf = 'PDF с полями';
  static const croppedPdf = 'PDF без полей';
  static const bookView = 'Текст книги';
  String get currentView => reflow ? bookView : (crop ? croppedPdf : fullPdf);

  Future<void> selectPdfView(String view) async {
    if (extracting || view == currentView) return;
    if (view != bookView) {
      setState(() {
        crop = view == croppedPdf;
        reflow = false;
      });
      return;
    }
    if (pdfBook != null) {
      setState(() => reflow = true);
      return;
    }
    setState(() => extracting = true);
    try {
      final pages = await _books.invokeListMethod<String>('pdfText', {
        'id': widget.id,
      });
      if (!mounted) return;
      final text = pages!.map(cleanPdfText).toList();
      scan = !text.any(hasReadableText);
      if (scan) {
        setState(() => extracting = false);
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xfffff8ef),
            content: const Text(
              'В PDF нет доступного текста. Возможно, это скан. Откройте оригинал для просмотра страниц.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('К оригиналу'),
              ),
            ],
          ),
        );
        return;
      }
      fontSize = await _books.invokeMethod<int>('fontSize') ?? 18;
      if (!mounted) return;
      for (var i = 0; i < text.length; i++) {
        if (!hasReadableText(text[i])) {
          text[i] = 'На листе ${i + 1} нет текста. Переключитесь на оригинал.';
        }
      }
      pdfBook = BookText(text, {}, pdf: true);
      reflow = true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось извлечь текст. Доступен оригинал PDF.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => extracting = false);
    }
  }

  int fontSize = 18;
  // Retain one layout per display mode only while this book is open.
  final layouts = <bool, Layout>{};
  static const sizes = [12, 14, 16, 18, 20, 22, 24, 26, 28];

  void toggleBars() {
    setState(() => hidden = !hidden);
    SystemChrome.setEnabledSystemUIMode(
      hidden ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  @override
  void dispose() {
    toolbar.dispose();
    if (brightnessChanged) _books.invokeMethod<void>('brightness');
    if (hidden) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<Object> open() async {
    final result = await _books.invokeMethod<Object>('open', {'id': widget.id});
    final marks = await _books.invokeListMethod<String>('bookmarks', {
      'id': widget.id,
    });
    for (final mark in marks ?? const <String>[]) {
      final parts = mark.split(':');
      if (parts.length != 2) continue;
      final paragraph = int.tryParse(parts.first);
      final offset = int.tryParse(parts.last);
      if (paragraph != null && offset != null && offset >= 0) {
        bookmarks.add((paragraph, offset));
      }
    }
    final saved = await _books.invokeMethod<String>('position', {
      'id': widget.id,
    });
    final parts = saved?.split(':');
    if (parts != null && parts.length == 2) {
      point = (int.tryParse(parts.first) ?? 0, int.tryParse(parts.last) ?? 0);
    }
    if (result is Map && result['pages'] is int) {
      imageBook = true;
      return result['pages'] as int;
    }
    if (result is int) return result;
    fontSize = await _books.invokeMethod<int>('fontSize') ?? 18;
    if (result is Map) {
      return compute(parseWordXml, result['docx'] as Uint8List);
    }
    return compute(parseBook, result as String);
  }

  void showDetails(Object? data) {
    final metadata = data is BookText ? data.details : const <String, String>{};
    final fields = {
      'Полное название': widget.title,
      ...metadata,
      if (widget.format != null) 'Формат': widget.format!,
      ...widget.edits,
    };
    fields.removeWhere((_, v) => v.isEmpty);
    final annotation = fields.remove('Аннотация');
    if (annotation != null) fields['Аннотация'] = annotation;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xfffff8ef),
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(
                child: Text(
                  'О книге',
                  style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: 22,
                    color: _ink,
                  ),
                ),
              ),
              for (final field in fields.entries) ...[
                const SizedBox(height: 16),
                Text(
                  field.key,
                  style: const TextStyle(
                    color: _clay,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                SelectableText(
                  field.value,
                  style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: field.key == 'Полное название' ? 21 : 17,
                    height: 1.35,
                    color: _ink,
                  ),
                ),
              ],
              BookQuotes(id: widget.id),
            ],
          ),
        ),
      ),
    );
  }

  void remember(Place p) {
    point = p;
    _books.invokeMethod<void>('save', {
      'id': widget.id,
      'point': '${p.$1}:${p.$2}',
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Object>(
    future: content,
    builder: (context, snapshot) => Scaffold(
      appBar: hidden
          ? null
          : AppBar(
              actions: [
                if (!imageBook && snapshot.data is int)
                  PopupMenuButton<String>(
                    tooltip: 'Вид документа',
                    position: PopupMenuPosition.under,
                    color: const Color(0xfffff8ef),
                    enabled: !extracting,
                    icon: extracting
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.fit_screen_outlined),
                    onSelected: selectPdfView,
                    itemBuilder: (_) => [
                      for (final view in [fullPdf, croppedPdf, bookView])
                        CheckedPopupMenuItem<String>(
                          value: view,
                          checked: view == currentView,
                          child: Text(view),
                        ),
                    ],
                  ),
                if (!imageBook && snapshot.data is int && !reflow)
                  Tooltip(
                    message: 'Размер текста недоступен',
                    child: InkWell(
                      onTap: explainPdfFont,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 9),
                        child: Center(
                          child: Text(
                            'Aa',
                            style: TextStyle(fontSize: 19, color: Colors.grey),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (snapshot.data is BookText || reflow)
                  PopupMenuButton<int>(
                    tooltip: 'Размер текста',
                    color: const Color(0xfffff8ef),
                    position: PopupMenuPosition.under,
                    onSelected: (value) {
                      setState(() => fontSize = value);
                      _books.invokeMethod<int>('fontSize', value);
                    },
                    itemBuilder: (_) => [
                      for (final size in sizes)
                        PopupMenuItem(
                          value: size,
                          child: Row(
                            children: [
                              SizedBox(
                                width: 32,
                                child: size == fontSize
                                    ? const Icon(Icons.check, color: _clay)
                                    : null,
                              ),
                              Text(
                                '$size',
                                style: TextStyle(
                                  fontFamily: 'serif',
                                  color: _ink,
                                  fontSize: size.toDouble(),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 9),
                      child: Center(
                        child: Text(
                          'Aa',
                          style: TextStyle(fontSize: 19, color: _ink),
                        ),
                      ),
                    ),
                  ),
                if (snapshot.hasData)
                  ValueListenableBuilder(
                    valueListenable: toolbar,
                    builder: (context, state, _) {
                      final pages = state?.pages;
                      final ready =
                          pages != null &&
                          pages.mounted &&
                          pages.preview == null;
                      final mark = state?.mark;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 38,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: mark == null
                                  ? 'Добавить закладку'
                                  : 'Убрать закладку',
                              icon: Icon(
                                mark == null
                                    ? Icons.bookmark_border
                                    : Icons.bookmark,
                                color: mark == null ? _ink : _clay,
                              ),
                              onPressed: ready
                                  ? () => changeBookmark(
                                      mark ?? pages.at(pages.current),
                                    )
                                  : null,
                            ),
                          ),
                          SizedBox(
                            width: 38,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: 'Поиск по книге',
                              icon: const Icon(Icons.search),
                              onPressed: ready && pages.layout != null
                                  ? pages.search
                                  : null,
                            ),
                          ),
                          SizedBox(
                            width: 38,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: 'Закладки',
                              icon: const Icon(Icons.more_vert),
                              onPressed: ready ? pages.showBookmarks : null,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
              ],
              leadingWidth: 42,
              titleSpacing: 0,
              backgroundColor: _panelColor,
              shape: const Border(bottom: _panelLine),
              foregroundColor: const Color(0xff492f24),
              leading: BackButton(onPressed: () => Navigator.pop(context)),
              title: InkWell(
                onTap: () => showDetails(snapshot.data),
                child: SizedBox(
                  height: 48,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ),
            ),
      body: SafeArea(
        child: Builder(
          builder: (context) {
            if (snapshot.hasError) {
              final error = snapshot.error;
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Text(
                    error is FormatException &&
                            error.message.startsWith('Сжатие книги')
                        ? error.message
                        : 'Не удалось открыть книгу. Возможно, файл повреждён, защищён или слишком велик.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = reflow ? pdfBook! : snapshot.data!;
            final scaler = MediaQuery.textScalerOf(context);
            return Stack(
              fit: StackFit.expand,
              children: [
                if (!hidden)
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 96,
                    child: DecoratedBox(
                      key: ValueKey('reader-footer'),
                      decoration: BoxDecoration(
                        color: _panelColor,
                        border: Border(top: _panelLine),
                      ),
                    ),
                  ),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final size = Size(
                          box.maxWidth - (data is int ? 0 : 40),
                          box.maxHeight - (hidden ? 16 : 112),
                        );
                        if (size.width < 40 || size.height < 40) {
                          return const Center(child: Text('Увеличьте окно'));
                        }
                        return _Pages(
                          key: ValueKey((
                            size,
                            scaler,
                            fontSize,
                            hidden,
                            reflow,
                            crop,
                          )),
                          owner: this,
                          data: data,
                          size: size,
                          scaler: scaler,
                        );
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

const _panelColor = Color(0xfffbefdf);
const _panelLine = BorderSide(color: Color(0xffcba98c), width: 1);
const _clay = Color(0xffa64c32);
const _ink = Color(0xff492f24);

/// Pairs book data with the available reading area.
/// (Связывает данные книги с доступным размером области чтения.)
class _Pages extends StatefulWidget {
  final _ReaderState owner;
  final Object data;
  final Size size;
  final TextScaler scaler;
  const _Pages({
    super.key,
    required this.owner,
    required this.data,
    required this.size,
    required this.scaler,
  });
  @override
  State<_Pages> createState() => _PagesState();
}

/// Handles navigation, return after a jump and position saving.
/// (Управляет навигацией, возвратом после скачка и сохранением позиции в книге.)
class _PagesState extends State<_Pages> {
  final images = <int, Future<Uint8List?>>{};
  Layout? layout;
  late int count, current;
  PageController? controller;
  int? preview;
  bool failed = false;
  bool zoomed = false;
  final fingers = <int>{};
  Offset? brightnessStart;
  bool adjusting = false;
  final brightness = ValueNotifier<double?>(null);

  void finishSwipe(PointerEvent event) {
    fingers.remove(event.pointer);
    adjusting = false;
    brightnessStart = null;
    brightness.value = null;
  }

  Future<void> changeBrightness(double delta) async {
    widget.owner.brightnessChanged = true;
    final value = await _books.invokeMethod<double>('brightness', delta);
    if (!mounted || !adjusting || value == null) return;
    brightness.value = value;
  }

  Widget brightnessIndicator() => Positioned(
    top: 0,
    bottom: 0,
    left: 8,
    child: IgnorePointer(
      child: ValueListenableBuilder<double?>(
        valueListenable: brightness,
        builder: (_, value, _) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 230),
          reverseDuration: const Duration(milliseconds: 120),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(-1.25, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
          child: value == null
              ? const SizedBox.shrink()
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Container(
                    width: 52,
                    height: 210,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xf5492f24),
                      borderRadius: BorderRadius.circular(26),
                    ),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.wb_sunny_rounded,
                          color: Color(0xffffce85),
                          size: 21,
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: RotatedBox(
                            quarterTurns: 3,
                            child: LinearProgressIndicator(
                              value: value,
                              minHeight: 6,
                              borderRadius: BorderRadius.circular(6),
                              color: const Color(0xffffce85),
                              backgroundColor: const Color(0x55ffffff),
                              semanticsLabel: 'Яркость',
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${(value * 100).round()}%',
                            style: const TextStyle(
                              color: Color(0xfffff8ef),
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    ),
  );

  Widget brightnessArea(Widget child) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (event) {
      fingers.add(event.pointer);
      adjusting = false;
      brightness.value = null;
      brightnessStart =
          fingers.length == 1 &&
              !zoomed &&
              event.position.dx < MediaQuery.sizeOf(context).width / 3
          ? event.position
          : null;
    },
    onPointerUp: finishSwipe,
    onPointerCancel: finishSwipe,
    onPointerMove: (event) {
      final start = brightnessStart;
      if (start == null || zoomed || selection != null) return;
      final offset = event.position - start;
      if (!adjusting) {
        if (offset.distance < 18) return;
        if (offset.dy.abs() <= offset.dx.abs()) {
          brightnessStart = null;
          return;
        }
        adjusting = true;
      }
      brightnessStart = event.position;
      changeBrightness(-offset.dy / widget.size.height);
    },
    child: child,
  );
  final chapters = <(int, String)>[];

  @override
  void initState() {
    super.initState();
    prepare();
  }

  Future<void> prepare() async {
    try {
      final data = widget.data;
      if (data is BookText) {
        final owner = widget.owner;
        final mode = owner.hidden;
        var l = owner.layouts[mode];
        if (l == null ||
            l.size != widget.size ||
            l.scaler != widget.scaler ||
            l.fontSize != owner.fontSize) {
          l = Layout(
            data,
            widget.size,
            widget.scaler,
            fontSize: owner.fontSize.toDouble(),
          );
          await l.paginate(cancelled: () => !mounted);
          if (!mounted) return;
          owner.layouts[mode] = l;
        }
        layout = l;
        count = l.pages.length;
        for (final e in data.chapters.entries) {
          final offset = e.key == 0 ? data.imagesBefore[0]?.length ?? 0 : 0;
          chapters.add((l.locate((e.key, offset)), e.value));
        }
        chapters.sort((a, b) => a.$1.compareTo(b.$1));
      } else {
        count = data as int;
      }
      current = locate(widget.owner.point);
      controller = PageController(initialPage: current, keepPage: false);
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() {});
  }

  // Keep body bookmarks stable when FB2 metadata adds introductory paragraphs.
  int locate(Place p) {
    final l = layout;
    if (l == null) return p.$1.clamp(0, count - 1);
    if (p == (0, 0)) return 0;
    final intro = l.book.introLength;
    return l.locate((p.$1 < 0 ? -p.$1 - 1 : p.$1 + intro, p.$2));
  }

  Place at(int index) {
    final l = layout;
    if (l == null) return (index, 0);
    final (paragraph, offset) = l.place(index);
    return textPlace(l, paragraph, offset);
  }

  Place textPlace(Layout l, int paragraph, int offset) {
    final intro = l.book.introLength;
    if (intro == 0) return (paragraph, offset);
    if (paragraph < intro) return (-paragraph - 1, offset);
    if (paragraph == intro && offset == 0) return (-intro - 1, 0);
    return (paragraph - intro, offset);
  }

  @override
  void dispose() {
    brightness.dispose();
    controller?.dispose();
    super.dispose();
  }

  void previewPage(int index) {
    selection = null;
    if (preview == index) return;
    // Keep current and the saved position unchanged until the drag ends.
    setState(() {
      preview = index;
      zoomed = false;
    });
    controller!.jumpToPage(index);
  }

  void cancelPreview() {
    if (preview == null) return;
    controller!.jumpToPage(current);
    setState(() => preview = null);
  }

  void go(
    int index, {
    bool jump = false,
    bool undo = false,
    Place? destination,
  }) {
    selection = null;
    if (index == current && !undo && destination == null) return;
    if (!jump && !undo) {
      controller!.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    if (jump) widget.owner.previous = widget.owner.point;
    final target = undo ? widget.owner.previous! : destination ?? at(index);
    if (undo) widget.owner.previous = null;
    setState(() {
      current = index;
      zoomed = false;
    });
    widget.owner.remember(target);
    controller!.jumpToPage(index);
  }

  Widget sheet(BuildContext context, int index) {
    final l = layout;
    if (l == null) {
      images.removeWhere((key, _) => (key - (preview ?? current)).abs() > 1);
      final image = images.putIfAbsent(
        index,
        () => _books.invokeMethod<Uint8List>('page', {
          'id': widget.owner.widget.id,
          'page': index,
          'crop': widget.owner.crop,
        }),
      );
      return _Page(
        image: image,
        index: index,
        render: () => _books.invokeMethod<Uint8List>('page', {
          'id': widget.owner.widget.id,
          'page': index,
          'crop': widget.owner.crop,
          'detailed': true,
        }),
        onZoom: (active) {
          if (mounted && index == current) setState(() => zoomed = active);
        },
      );
    }
    return Center(
      child: Semantics(
        label: l.pages[index]
            .map(
              (p) => p.image != null
                  ? "Иллюстрация"
                  : l.book.paragraphs[p.paragraph].substring(p.start, p.end),
            )
            .join(' '),
        child: Stack(
          children: [
            CustomPaint(size: widget.size, painter: SheetPainter(l, index)),
            for (final part in l.pages[index])
              if (part.image != null)
                Positioned(
                  top: part.top,
                  left: 0,
                  right: 0,
                  height: part.height,
                  child: Image.memory(
                    part.image!,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        const Text('Не удалось показать иллюстрацию'),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  _PageSelection? selection;
  Offset dragOffset = Offset.zero;

  void selectWord(LongPressStartDetails details, double width) {
    final l = layout;
    if (l == null || preview != null) return;
    final range = _PageSelection(l, current, (width - widget.size.width) / 2);
    final word = range.wordAt(details.localPosition);
    if (word == null) return;
    brightnessStart = null;
    range.anchor = word;
    range.extend(word);
    setState(() => selection = range);
  }

  void extendSelection(Offset position) {
    final range = selection;
    if (range == null) return;
    final word = range.wordAt(position);
    if (word != null && word != range.focus) setState(() => range.extend(word));
  }

  Future<void> performAction(String action) async {
    final selected = selection;
    if (selected == null) return;
    final text = selected.text;
    final (paragraph, offset) = selected.point;
    final point = textPlace(selected.layout, paragraph, offset);
    setState(() => selection = null);
    try {
      switch (action) {
        case 'bookmark':
          await widget.owner.changeBookmark(point);
        case 'copy':
          await Clipboard.setData(ClipboardData(text: text));
        default:
          await _books.invokeMethod<void>(action, {
            'id': widget.owner.widget.id,
            'text': text,
          });
      }
      if (mounted && action == 'addQuote') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Цитата сохранена'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message ?? 'Не удалось выполнить действие')),
        );
      }
    }
  }

  Widget handle(_PageSelection range, bool start) {
    final rect = start ? range.boxes.first : range.boxes.last;
    final x = start ? rect.left : rect.right;
    return Positioned(
      left: x - 16,
      top: rect.bottom - 8,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) {
          final moving = start ? range.first : range.last;
          range.anchor = start ? range.last : range.first;
          range.focus = moving;
          dragOffset = Offset(x, rect.center.dy);
        },
        onPanUpdate: (d) {
          dragOffset += d.delta;
          extendSelection(dragOffset);
        },
        child: const SizedBox.square(
          dimension: 32,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: _clay),
              child: SizedBox.square(dimension: 13),
            ),
          ),
        ),
      ),
    );
  }

  Widget selectionMenu(_PageSelection range, double height) {
    final top = range.boxes.first.top;
    final bottom = range.boxes.last.bottom;
    final (p, o) = range.point;
    final marked = widget.owner.bookmarks.contains(
      textPlace(range.layout, p, o),
    );
    return Positioned(
      left: 5,
      right: 5,
      top: (top >= 50 ? top - 49 : bottom + 21).clamp(
        0.0,
        (height - 44).clamp(0.0, height),
      ),
      child: Center(
        child: Material(
          color: const Color(0xfffffbf3),
          elevation: 5,
          borderRadius: BorderRadius.circular(10),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: IntrinsicHeight(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (action, label) in [
                    ('copy', 'Копировать'),
                    ('translate', 'Перевод'),
                    ('dictionary', 'Словарь'),
                    ('addQuote', 'Цитата'),
                  ]) ...[
                    InkWell(
                      onTap: () => performAction(action),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 13,
                        ),
                        child: Text(
                          label,
                          style: const TextStyle(fontSize: 14, color: _ink),
                        ),
                      ),
                    ),
                    const VerticalDivider(width: 1, indent: 10, endIndent: 10),
                  ],
                  IconButton(
                    tooltip: marked ? 'Убрать закладку' : 'Добавить закладку',
                    icon: Icon(
                      marked ? Icons.bookmark : Icons.bookmark_border,
                      color: _clay,
                      size: 19,
                    ),
                    onPressed: () => performAction('bookmark'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> search() async {
    final l = layout;
    if (l == null) return;
    String query = '';
    final target = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xfffff8ef),
        title: const Text('Поиск по книге'),
        content: StatefulBuilder(
          builder: (context, refresh) {
            final hits = <int>[];
            if (query.isNotEmpty) {
              for (int i = 0; i < l.pages.length; i++) {
                if (l.pages[i].any(
                  (p) =>
                      p.image == null &&
                      l.book.paragraphs[p.paragraph]
                          .substring(p.start, p.end)
                          .toLowerCase()
                          .contains(query),
                )) {
                  hits.add(i);
                }
              }
            }
            return SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Введите текст',
                    ),
                    onChanged: (v) =>
                        refresh(() => query = v.trim().toLowerCase()),
                  ),
                  if (query.isNotEmpty && hits.isEmpty)
                    const Text('Ничего не найдено'),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: hits.length,
                      itemBuilder: (context, i) {
                        final page = hits[i];
                        return ListTile(
                          title: Text('Страница ${page + 1}'),
                          onTap: () => Navigator.pop(context, page),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (mounted && target != null) go(target, jump: true);
  }

  String excerpt(int page, Place place) {
    final l = layout;
    if (l != null) {
      final paragraph = place.$1 < 0
          ? -place.$1 - 1
          : place.$1 + l.book.introLength;
      final start =
          place.$2 - (paragraph == 0 ? l.book.imagesBefore[0]?.length ?? 0 : 0);
      if (paragraph < l.book.paragraphs.length &&
          start >= 0 &&
          start < l.book.paragraphs[paragraph].length) {
        return l.book.paragraphs[paragraph].substring(start).trim();
      }
      for (final fragment in l.pages[page]) {
        if (fragment.image != null) continue;
        final paragraph = l.book.paragraphs[fragment.paragraph];
        final text = paragraph.substring(fragment.start, fragment.end).trim();
        if (text.isNotEmpty) return text;
      }
    }
    return '';
  }

  Future<void> showBookmarks() async {
    final owner = widget.owner;
    final destination = await showModalBottomSheet<Place>(
      context: context,
      backgroundColor: const Color(0xfffff8ef),
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: StatefulBuilder(
          builder: (context, refresh) {
            final entries = [
              for (final place in owner.bookmarks) (locate(place), place),
            ]..sort((a, b) => a.$1.compareTo(b.$1));
            return Column(
              children: [
                const Text(
                  'Закладки',
                  style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: 22,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: entries.isEmpty
                      ? const Center(
                          child: Text(
                            'Пока нет закладок',
                            style: TextStyle(color: _ink),
                          ),
                        )
                      : ListView.builder(
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final (page, place) = entries[index];
                            final text = excerpt(page, place);
                            return ListTile(
                              leading: const Icon(Icons.bookmark, color: _clay),
                              title: Text(
                                'Страница ${page + 1}',
                                style: const TextStyle(
                                  fontFamily: 'serif',
                                  fontSize: 17,
                                  color: _ink,
                                ),
                              ),
                              subtitle: text.isEmpty
                                  ? null
                                  : Text(
                                      text,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              trailing: IconButton(
                                tooltip: 'Удалить закладку',
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: _clay,
                                ),
                                onPressed: () async {
                                  await owner.changeBookmark(place);
                                  if (context.mounted) refresh(() {});
                                },
                              ),
                              onTap: () => Navigator.pop(context, place),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (mounted && destination != null) {
      go(locate(destination), jump: true, destination: destination);
    }
  }

  Future<void> contents() async {
    final index = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: const Color(0xfffff8ef),
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          children: [
            const Text(
              'Оглавление',
              style: TextStyle(fontFamily: 'serif', fontSize: 22, color: _ink),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: chapters.length,
                itemBuilder: (context, i) {
                  final (page, title) = chapters[i];
                  return ListTile(
                    title: Text(
                      title,
                      style: const TextStyle(fontFamily: 'serif', fontSize: 16),
                    ),
                    trailing: Text(
                      '${page + 1}',
                      style: const TextStyle(color: _clay),
                    ),
                    onTap: () => Navigator.pop(context, page),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (mounted && index != null) go(index, jump: true);
  }

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return Center(
        child: TextButton(
          onPressed: widget.owner.toggleBars,
          child: const Text('Текст не помещается. Сменить режим чтения'),
        ),
      );
    }
    if (controller == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final shown = preview ?? current;
    final mark = widget.owner.bookmarks
        .where((p) => locate(p) == shown)
        .firstOrNull;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.owner.toolbar.value = (pages: this, index: shown, mark: mark);
      }
    });
    final last = count - 1;
    final previous = widget.owner.previous;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: brightnessArea(
            SizedBox(
              height: widget.size.height,
              child: LayoutBuilder(
                builder: (context, bounds) => Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onLongPressMoveUpdate: (d) =>
                          extendSelection(d.localPosition),
                      onLongPressStart: (d) => selectWord(d, bounds.maxWidth),
                      onTapUp: (tap) {
                        if (selection != null) {
                          setState(() => selection = null);
                          return;
                        }
                        final fraction = tap.localPosition.dx / bounds.maxWidth;
                        if (fraction >= 1 / 3 && fraction <= 2 / 3) {
                          widget.owner.toggleBars();
                        } else if (fraction < 1 / 3 && current > 0) {
                          go(current - 1);
                        } else if (fraction > 2 / 3 && current < last) {
                          go(current + 1);
                        }
                      },
                      child: PageView.builder(
                        controller: controller,
                        physics: zoomed
                            ? const NeverScrollableScrollPhysics()
                            : null,
                        itemCount: count,
                        onPageChanged: (index) {
                          if (preview == null && index != current) {
                            setState(() {
                              selection = null;
                              current = index;
                              zoomed = false;
                            });
                            widget.owner.remember(at(index));
                          }
                        },
                        itemBuilder: sheet,
                      ),
                    ),
                    if (mark != null)
                      const Positioned(
                        top: -5,
                        right: 1,
                        child: IgnorePointer(
                          child: Icon(Icons.bookmark, color: _clay, size: 24),
                        ),
                      ),
                    if (selection case final selected?
                        when selected.boxes.isNotEmpty) ...[
                      for (final rect in selected.boxes)
                        Positioned.fromRect(
                          rect: rect,
                          child: const IgnorePointer(
                            child: ColoredBox(color: Color(0x55efba43)),
                          ),
                        ),
                      handle(selected, true),
                      handle(selected, false),
                      selectionMenu(selected, bounds.maxHeight),
                    ],
                    brightnessIndicator(),
                    if (preview != null)
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 8,
                        child: IgnorePointer(
                          child: Align(
                            alignment: Alignment(
                              last == 0 ? 0 : shown * 2 / last - 1,
                              0,
                            ),
                            child: Material(
                              color: _ink,
                              elevation: 5,
                              borderRadius: BorderRadius.circular(14),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                child: Text(
                                  previewTitle(chapters, shown),
                                  key: const ValueKey('reading-preview'),
                                  textAlign: TextAlign.center,
                                  maxLines:
                                      ((bounds.maxHeight - 34) /
                                              MediaQuery.textScalerOf(context)
                                                  .scale(23))
                                          .floor()
                                          .clamp(1, 6),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    height: 1.3,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xfffff8ef),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!widget.owner.hidden)
          SizedBox(
            height: 96,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  SizedBox(
                    height: 24,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: FittedBox(
                              child: Text(
                                'Стр. ${shown + 1} из $count',
                                style: const TextStyle(
                                  color: _ink,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                          FittedBox(
                            child: Text(
                              '${last == 0 ? 100 : (shown * 100 / last).floor()}%',
                              style: const TextStyle(
                                color: _clay,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 28,
                    child: LayoutBuilder(
                      builder: (context, box) {
                        int page(double x) =>
                            (((x - 8) / (box.maxWidth - 16)).clamp(0, 1) * last)
                                .round();
                        return Semantics(
                          label: 'Прогресс чтения',
                          value: '${shown + 1} из $count',
                          increasedValue: shown < last
                              ? '${shown + 2} из $count'
                              : null,
                          decreasedValue: shown > 0 ? '$shown из $count' : null,
                          onIncrease: shown < last ? () => go(shown + 1) : null,
                          onDecrease: shown > 0 ? () => go(shown - 1) : null,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (d) =>
                                go(page(d.localPosition.dx), jump: true),
                            onHorizontalDragStart: (d) =>
                                previewPage(page(d.localPosition.dx)),
                            onHorizontalDragUpdate: (d) =>
                                previewPage(page(d.localPosition.dx)),
                            onHorizontalDragCancel: cancelPreview,
                            onHorizontalDragEnd: (d) {
                              final target = preview ?? current;
                              setState(() => preview = null);
                              go(target, jump: true);
                            },
                            child: Listener(
                              onPointerCancel: (_) => cancelPreview(),
                              child: CustomPaint(
                                size: box.biggest,
                                painter: _Track(shown, last, chapters),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  SizedBox(
                    height: 44,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (chapters.isNotEmpty)
                          IconButton(
                            tooltip: 'Оглавление',
                            icon: const Icon(
                              Icons.format_list_bulleted,
                              color: _clay,
                            ),
                            onPressed: contents,
                          ),
                        IconButton(
                          tooltip: 'Предыдущая страница',
                          icon: const Icon(Icons.chevron_left),
                          onPressed: current > 0 ? () => go(current - 1) : null,
                        ),
                        if (previous != null)
                          IconButton(
                            tooltip: 'Вернуться к месту чтения',
                            icon: const Icon(Icons.undo, color: _clay),
                            onPressed: () => go(locate(previous), undo: true),
                          ),
                        IconButton(
                          tooltip: 'Следующая страница',
                          icon: const Icon(Icons.chevron_right),
                          onPressed: current < last
                              ? () => go(current + 1)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

String previewTitle(List<(int, String)> chapters, int page) {
  for (final chapter in chapters.reversed) {
    if (chapter.$1 <= page) return chapter.$2;
  }
  return 'Страница ${page + 1}';
}

/// Draws the progress bar, chapter marks and thumb.
/// (Рисует шкалу чтения с отметками глав и положением ползунка.)
class _Track extends CustomPainter {
  final int page, last;
  final List<(int, String)> chapters;
  _Track(this.page, this.last, this.chapters);
  @override
  void paint(Canvas canvas, Size size) {
    double x(int index) =>
        8 + (size.width - 16) * (last == 0 ? 1 : index / last);
    final paint = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xffe6d6c3);
    canvas.drawLine(const Offset(8, 14), Offset(size.width - 8, 14), paint);
    canvas.drawLine(
      const Offset(8, 14),
      Offset(x(page), 14),
      paint..color = _clay,
    );
    paint
      ..strokeWidth = 1
      ..color = const Color(0xff92634b);
    for (final chapter in chapters) {
      final at = x(chapter.$1);
      canvas.drawLine(Offset(at, 9), Offset(at, 19), paint);
    }
    canvas.drawCircle(Offset(x(page), 14), 6, paint..color = _clay);
  }

  @override
  bool shouldRepaint(_Track old) =>
      old.page != page || old.last != last || old.chapters != chapters;
}

/// Displays an asynchronously rendered Android PDF page or an error.
/// (Показывает лист PDF после асинхронного рендера Android или сообщение об ошибке.)
class _Page extends StatelessWidget {
  final Future<Uint8List?> image;
  final int index;
  final Future<Uint8List?> Function() render;
  final ValueChanged<bool> onZoom;
  const _Page({
    required this.image,
    required this.index,
    required this.render,
    required this.onZoom,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: FutureBuilder<Uint8List?>(
      future: image,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return PdfView(image: snapshot.data!, render: render, onZoom: onZoom);
        }
        return AspectRatio(
          aspectRatio: 0.71,
          child: Center(
            child: snapshot.hasError
                ? Text('Страница ${index + 1} недоступна')
                : const CircularProgressIndicator(),
          ),
        );
      },
    ),
  );
}
