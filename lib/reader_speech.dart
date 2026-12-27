part of 'reader.dart';

const _voice = MethodChannel('speech');

typedef _Phrase = ({int page, int paragraph, int start, int end});

/// Tracks the spoken fragment independently of the page the reader is browsing.
/// (Хранит позицию диктора независимо от страницы, открытой пользователем.)
class _Narration {
  _Narration(this.pages, this.refresh);
  final _PagesState pages;
  final VoidCallback refresh;
  Layout get layout => pages.layout!;
  List<String> get paragraphs => layout.book.paragraphs;
  _Phrase? phrase;
  bool get active => phrase != null;
  bool get away => active && phrase!.page != pages.current;
  bool paused = false;
  int generation = 0;
  int resumeAt = 0;
  double speed = 1;
  String language = '';

  (Place, Place)? get highlight {
    final p = phrase;
    if (p == null) return null;
    return ((p.paragraph, p.start), (p.paragraph, p.end));
  }

  static final _sentence = RegExp(r'''[.?!…]+[»”"')\]]*(?=\s|$)|\n+''');
  static final _space = RegExp(r'\s');
  static final _readable = RegExp(r'[\p{L}\p{N}]', unicode: true);

  _Phrase? find(int page, {int paragraph = 0, int offset = 0}) {
    for (var i = page; i < layout.pages.length; i++) {
      for (final f in layout.pages[i]) {
        if (f.image != null ||
            f.paragraph < paragraph ||
            pages.emptySheet(f.paragraph)) {
          continue;
        }
        final text = paragraphs[f.paragraph];
        var start = f.start;
        if (f.paragraph == paragraph && start < offset) start = offset;
        while (start < f.end) {
          while (start < f.end && _space.hasMatch(text[start])) {
            start++;
          }
          if (start >= f.end) break;
          final limit = (start + 600).clamp(start, f.end);
          final piece = text.substring(start, limit);
          final sentence = _sentence.firstMatch(piece);
          var end = sentence == null ? limit : start + sentence.end;
          if (end == limit && limit < f.end && sentence == null) {
            final space = piece.lastIndexOf(_space);
            if (space > 0) end = start + space;
            if ((text.codeUnitAt(end - 1) & 0xfc00) == 0xd800) end--;
          }
          if (_readable.hasMatch(text.substring(start, end))) {
            return (page: i, paragraph: f.paragraph, start: start, end: end);
          }
          start = end;
        }
      }
    }
    return null;
  }

  void start() {
    if (active) {
      toggle();
      return;
    }
    final first = find(pages.current);
    if (first == null) {
      ScaffoldMessenger.of(pages.context).showSnackBar(
        const SnackBar(content: Text('Дальше нет текста для озвучки.')),
      );
      return;
    }
    final declared = pages.bookLanguage.trim().toLowerCase().replaceAll(
      '_',
      '-',
    );
    final sample = paragraphs
        .skip(first.paragraph)
        .take(8)
        .map((s) => s.substring(0, s.length.clamp(0, 400)))
        .join(' ');
    language = switch (declared) {
      'русский' || 'rus' => 'ru-RU',
      'английский' || 'eng' => 'en-US',
      _ when RegExp(r'^[a-z]{2,3}(-[a-z]{2})?$').hasMatch(declared) => declared,
      _ when RegExp('[А-Яа-яЁё]').hasMatch(sample) => 'ru-RU',
      _ when RegExp('[a-zA-Z]').hasMatch(sample) => 'en-US',
      _ => '',
    };
    paused = false;
    select(first);
  }

  void select(_Phrase next, {bool follow = true}) {
    phrase = next;
    resumeAt = next.start;
    if (follow) pages.showSpokenPage(next.page);
    refresh();
    if (!paused) speak();
  }

  Future<void> speak() async {
    final ticket = ++generation;
    final p = phrase!;
    final from = resumeAt;
    try {
      final result = await _voice.invokeMethod<int>('speak', {
        'text': paragraphs[p.paragraph].substring(from, p.end),
        'speed': speed,
        'language': language,
      });
      if (ticket != generation || !pages.mounted) return;
      if (result != -1) {
        paused = true;
        resumeAt = (from + (result ?? 0)).clamp(p.start, p.end - 1);
        refresh();
        return;
      }
      final next = find(p.page, paragraph: p.paragraph, offset: p.end);
      if (next == null) {
        stop();
      } else {
        final follow =
            !away &&
            pages.preview == null &&
            !pages.controller!.position.isScrollingNotifier.value;
        select(next, follow: follow);
      }
    } on PlatformException catch (error) {
      if (ticket != generation || !pages.mounted) return;
      stop();
      await showDialog<void>(
        context: pages.context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          backgroundColor: currentTheme.page,
          title: const Text('Озвучка недоступна'),
          content: Text(error.message ?? 'Проверьте системный синтез речи.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Закрыть'),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  await _voice.invokeMethod<void>('settings');
                } on PlatformException catch (e) {
                  if (pages.mounted) {
                    ScaffoldMessenger.of(pages.context).showSnackBar(
                      SnackBar(
                        content: Text(e.message ?? 'Настройки недоступны'),
                      ),
                    );
                  }
                }
              },
              child: const Text('Настройки Android'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> pause({bool restart = false}) async {
    if (!active || paused) return;
    final ticket = ++generation;
    paused = true;
    refresh();
    final offset = await _voice.invokeMethod<int>('pause') ?? 0;
    if (ticket != generation || !pages.mounted) return;
    final p = phrase!;
    resumeAt = (resumeAt + offset).clamp(p.start, p.end - 1);
    if (restart) toggle();
  }

  void toggle() {
    if (!paused) {
      pause();
    } else {
      paused = false;
      refresh();
      speak();
    }
  }

  void stop({bool refresh = true}) {
    if (!active) return;
    generation++;
    phrase = null;
    paused = false;
    unawaited(_voice.invokeMethod<int>('stop'));
    if (refresh) this.refresh();
  }

  void returnToSpeaker() {
    if (!active) return;
    pages.showSpokenPage(phrase!.page);
    refresh();
  }

  Widget indicator() {
    final delta = phrase!.page - pages.current;
    final colors = pages.speechTheme;
    final label = 'Диктор: ${delta.abs()} стр.';
    return Material(
      color: colors.narration,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: returnToSpeaker,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              delta < 0 ? '← $label' : '$label →',
              semanticsLabel:
                  'Вернуться к диктору. ${delta.abs()} стр. ${delta < 0 ? "назад" : "вперёд"}',
              style: TextStyle(
                color: colors.text,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> choosePosition() async {
    final wasPlaying = !paused;
    final waiting = pause();
    final ticket = generation;
    final colors = pages.speechTheme;
    final useCurrent = await showDialog<bool>(
      context: pages.context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        backgroundColor: colors.page,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        title: Text(
          'Откуда продолжить чтение?',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'serif',
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: colors.text,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.button,
                foregroundColor: colors.onButton,
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 12,
                ),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'Читать с текущей страницы',
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'Вернуться к диктору',
                style: TextStyle(color: colors.accent),
              ),
            ),
            Divider(height: 1, color: colors.line),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Отмена', style: TextStyle(color: colors.muted)),
            ),
          ],
        ),
      ),
    );
    await waiting;
    if (!pages.mounted || ticket != generation || !active) return;
    if (useCurrent == true) {
      final next = find(pages.current);
      if (next != null) {
        paused = false;
        select(next);
        return;
      }
      ScaffoldMessenger.of(pages.context).showSnackBar(
        const SnackBar(content: Text('Дальше нет текста для озвучки.')),
      );
    }
    if (useCurrent == false) returnToSpeaker();
    if (wasPlaying || useCurrent == false) toggle();
  }

  void skip(int direction) {
    if (away) {
      choosePosition();
      return;
    }
    final p = phrase!;
    var index = p.paragraph + direction;
    while (index >= 0 &&
        index < paragraphs.length &&
        (pages.emptySheet(index) || !_readable.hasMatch(paragraphs[index]))) {
      index += direction;
    }
    if (index < 0) index = p.paragraph;
    if (index >= paragraphs.length) {
      stop();
      return;
    }
    final offset = index == 0 ? layout.book.imagesBefore[0]?.length ?? 0 : 0;
    final next = find(layout.locate((index, offset)), paragraph: index);
    if (next != null) {
      generation++;
      select(next);
    }
  }

  Widget controls() {
    final colors = pages.speechTheme;
    Widget button(
      String title,
      IconData icon,
      VoidCallback action, {
      bool primary = false,
    }) => Expanded(
      child: IconButton(
        tooltip: title,
        onPressed: action,
        padding: EdgeInsets.zero,
        icon: Icon(
          icon,
          size: primary ? 34 : 24,
          color: primary ? colors.accent : colors.text,
        ),
      ),
    );
    return Row(
      children: [
        button('Предыдущий абзац', Icons.skip_previous_rounded, () => skip(-1)),
        button(
          paused ? 'Продолжить озвучку' : 'Пауза',
          paused ? Icons.play_circle : Icons.pause_circle,
          toggle,
          primary: true,
        ),
        button('Следующий абзац', Icons.skip_next_rounded, () => skip(1)),
        button('Остановить озвучку', Icons.stop_rounded, stop),
        SizedBox(
          width: 62,
          child: PopupMenuButton<double>(
            tooltip: 'Скорость речи',
            color: colors.page,
            initialValue: speed,
            onSelected: (value) {
              if (!active || value == speed) return;
              speed = value;
              refresh();
              pause(restart: true);
            },
            itemBuilder: (_) => [
              for (final rate in [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
                CheckedPopupMenuItem(
                  value: rate,
                  checked: rate == speed,
                  child: Text('$rate×'),
                ),
            ],
            child: Center(
              child: FittedBox(
                child: Text(
                  '$speed×',
                  style: TextStyle(
                    color: colors.accent,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
