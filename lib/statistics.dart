part of 'main.dart';

const _months = [
  'Янв',
  'Фев',
  'Мар',
  'Апр',
  'Май',
  'Июн',
  'Июл',
  'Авг',
  'Сен',
  'Окт',
  'Ноя',
  'Дек',
];
const _days = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
String _duration(int s) => s > 0 && s < 60
    ? '$s с'
    : '${s >= 3600 ? "${s ~/ 3600} ч " : ""}${s ~/ 60 % 60} мин';
String _plural(int n, String one, String few, String many) =>
    '$n ${n % 100 >= 11 && n % 100 <= 14 ? many : switch (n % 10) {
            1 => one,
            2 || 3 || 4 => few,
            _ => many,
          }}';

/// Aggregates daily reading records using calendar dates without timezone shifts.
/// (Суммирует записи по календарным дням без сдвига при смене часового пояса.)
class ReadingSummary {
  final Map<String, int> shelves = {};
  final Map<String, int> bars = {};
  final finished = <String>{}, annual = <String>{};
  int seconds = 0, previous = 0, pages = 0, streak = 0, record = 0, best = 0;
  DateTime? bestDay;
  late final DateTime start, end;
  late final int elapsedDays;
  ReadingSummary(
    Map<String, dynamic> data,
    Map<String, String> names,
    int period,
    DateTime now,
  ) {
    final today = DateTime.utc(now.year, now.month, now.day);
    final dates =
        data.keys
            .where((k) => k.contains('-'))
            .map((k) => DateTime.parse('${k}T00:00:00Z'))
            .where((d) => !d.isAfter(today))
            .toList()
          ..sort();
    start = switch (period) {
      0 => today.subtract(Duration(days: today.weekday - 1)),
      1 => DateTime.utc(today.year, today.month),
      2 => DateTime.utc(today.year),
      _ => dates.firstOrNull ?? today,
    };
    end = switch (period) {
      0 => start.add(const Duration(days: 6)),
      1 => DateTime.utc(today.year, today.month + 1, 0),
      2 => DateTime.utc(today.year, 12, 31),
      _ => today,
    };
    final prior = switch (period) {
      0 => start.subtract(const Duration(days: 7)),
      1 => DateTime.utc(today.year, today.month - 1),
      2 => DateTime.utc(today.year - 1),
      _ => start,
    };
    elapsedDays = today.difference(start).inDays + 1;
    String label(DateTime date) => switch (period) {
      0 => _days[date.weekday - 1],
      1 =>
        '${1 + (date.day - 1) ~/ 7 * 7}–${(((date.day - 1) ~/ 7 + 1) * 7).clamp(1, end.day)}',
      2 => _months[date.month - 1],
      _ => date.year.toString(),
    };
    for (
      var d = start;
      !d.isAfter(end);
      d = period == 3
          ? DateTime.utc(d.year + 1)
          : d.add(const Duration(days: 1))
    ) {
      bars[label(d)] = 0;
    }
    DateTime? last;
    final seen = <String>{};
    for (final d in dates) {
      final entries = jsonDecode(
        data[d.toIso8601String().split('T').first],
      ) as Map<String, dynamic>;
      int daily = 0;
      for (final e in entries.entries) {
        final s = e.value['seconds'] as int;
        final done = e.value['finished'] == true && seen.add(e.key);
        if (done && d.year == today.year) annual.add(e.key);
        if (d.isBefore(start)) {
          if (!d.isBefore(prior)) previous += s;
        } else {
          if (done) finished.add(e.key);
          pages += e.value['pages'] as int;
          daily += s;
          final name = names[e.key] ?? 'Другие';
          shelves[name] = (shelves[name] ?? 0) + s;
        }
      }
      if (last == null || d.difference(last).inDays != 1) streak = 0;
      streak++;
      if (streak > record) record = streak;
      last = d;
      if (daily > best) {
        best = daily;
        bestDay = d;
      }
      if (daily > 0) {
        seconds += daily;
        bars[label(d)] = bars[label(d)]! + daily;
      }
    }
    if (last != null && today.difference(last).inDays > 1) streak = 0;
  }
}

/// Displays reading periods, goals and distribution across library shelves.
/// (Показывает периоды чтения, цели и распределение по полкам библиотеки.)
class _Statistics extends StatefulWidget {
  const _Statistics({
    required this.shelves,
    required this.formats,
    required this.navigation,
  });
  final Map<String, String> shelves;
  final List<String> formats;
  final Widget navigation;
  @override
  State<_Statistics> createState() => _StatisticsState();
}

/// Loads local history and updates the chosen reading targets.
/// (Загружает локальную историю и сохраняет выбранные цели чтения.)
class _StatisticsState extends State<_Statistics> {
  static const channel = MethodChannel('books');

  static const periods = ['Неделя', 'Месяц', 'Год', 'Все время'];
  int period = 0, goal = 30, minutes = 30;
  Map<String, dynamic>? data;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final values =
          await channel.invokeMapMethod<String, dynamic>('readingStats', {}) ??
          {};
      if (!mounted) return;
      setState(() {
        data = values;
        goal = values['goal'] ?? 30;
        minutes = values['minutes'] ?? 30;
      });
    } on PlatformException {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> editGoals() async {
    final values = await changeGoals(context, goal, minutes);
    if (!mounted || values == null) return;
    setState(() {
      goal = values.$1;
      minutes = values.$2;
    });
  }

  static Future<(int, int)?> changeGoals(
    BuildContext context,
    int goal,
    int minutes,
  ) async {
    final key = GlobalKey<FormState>();
    int books = goal, daily = minutes;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: paper,
        title: const Text('Цели чтения'),
        scrollable: true,
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final book in [false, true])
                TextFormField(
                  initialValue: (book ? goal : minutes).toString(),
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: book ? 'Книг в год' : 'Минут в день',
                  ),
                  validator: (s) {
                    final n = int.tryParse(s ?? '') ?? 0;
                    final max = book ? 9999 : 1440;
                    return n < 1 || n > max ? 'Введите от 1 до $max' : null;
                  },
                  onSaved: (s) {
                    if (book) {
                      books = int.parse(s!);
                    } else {
                      daily = int.parse(s!);
                    }
                  },
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) {
                key.currentState!.save();
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (ok != true) return null;
    await channel.invokeMethod<void>('readingStats', {
      'goal': books,
      'minutes': daily,
    });
    return (books, daily);
  }

  Widget label(
    String text, {
    double size = 12,
    Color? color,
    bool bold = false,
  }) => Text(
    text,
    style: TextStyle(
      fontSize: size,
      color: color ?? ink,
      fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
    ),
  );
  Widget note(String text) => label(text, size: 10.5, color: muted);
  Widget title(String text) => label(text, size: 14, bold: true);
  Widget panel(List<Widget> children, {bool tinted = false}) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: tinted ? currentTheme.panel : currentTheme.surface,
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: currentTheme.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
  Widget metric(IconData icon, String name, String value, String subtitle) =>
      Expanded(
        child: panel([
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: currentTheme.selected,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Icon(icon, color: orange, size: 17),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: title(name),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          label(value, size: 18, bold: true),
          note(subtitle),
        ]),
      );
  String date(DateTime d) =>
      '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';
  Widget activity(ReadingSummary s) {
    final best = s.bestDay;
    final max = s.bars.values.reduce((a, b) => a > b ? a : b);
    final scale = period == 0 && minutes * 60 > max
        ? minutes * 60
        : max == 0
        ? 60
        : max;
    final heading = [
      'Активность по дням',
      'Активность по неделям',
      'Активность по месяцам',
      'Активность по годам',
    ][period];
    final range = period == 0
        ? '${date(s.start)} — ${date(s.end)}'
        : period == 1
        ? '${_months[s.start.month - 1]} ${s.start.year}'
        : period == 2
        ? '${s.start.year}'
        : '${s.start.year} — ${s.end.year}';
    return panel([
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [title(heading), label(range, size: 10.5, bold: true)],
      ),
      const SizedBox(height: 4),
      note(
        'Всего ${['за неделю', 'за месяц', 'за год', 'за всё время'][period]}: ${_duration(s.seconds)}${best == null ? "" : " · Самый активный день — ${date(best)} (${_duration(s.best)})"}',
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, c) {
          final weekly = period == 0;
          final width = (c.maxWidth - (weekly ? 42 : 0)) / s.bars.length;
          final barWidth = width < (weekly ? 30 : 42)
              ? (weekly ? 30.0 : 42.0)
              : width;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              height: 114,
              width: barWidth * s.bars.length + (weekly ? 42 : 0),
              child: Stack(
                children: [
                  if (weekly)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 18 + 70 * minutes * 60 / scale - 14,
                      child: Row(
                        children: [
                          Expanded(
                            child: LayoutBuilder(
                              builder: (_, box) => Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: List.generate(
                                  box.maxWidth ~/ 6,
                                  (_) => SizedBox(
                                    width: 3,
                                    child: Divider(color: border, thickness: 1),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 42,
                            child: note(' Цель:\n $minutes м'),
                          ),
                        ],
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final e in s.bars.entries)
                        SizedBox(
                          width: barWidth,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (e.value > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: e.value == max ? border : null,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: FittedBox(
                                    child: label(
                                      e.value < 60
                                          ? '${e.value}с'
                                          : e.value >= 6000
                                          ? '${(e.value / 3600).toStringAsFixed(1)}ч'
                                          : '${e.value ~/ 60}м',
                                      size: 10,
                                      bold: e.value == max,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 3),
                              Container(
                                width: barWidth.clamp(0, 39) * .66,
                                height: e.value == 0
                                    ? 0
                                    : (70 * e.value / scale).clamp(4.0, 70.0),
                                decoration: BoxDecoration(
                                  color: e.value == max
                                      ? orange
                                      : const Color(0xffe6a079),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(4),
                                  ),
                                ),
                              ),
                              Container(
                                height: 18,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  border: Border(
                                    top: BorderSide(color: border),
                                  ),
                                ),
                                child: FittedBox(child: note(e.key)),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ]);
  }

  Widget goalCard(ReadingSummary s, int year) {
    final done = s.annual.length;
    final ratio = (done / goal).clamp(0.0, 1.0);
    return InkWell(
      onTap: editGoals,
      child: panel([
        title('Цель на $year год'),
        const SizedBox(height: 12),
        Row(
          children: [
            SizedBox.square(
              dimension: 76,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CircularProgressIndicator(
                      value: ratio,
                      backgroundColor: border,
                      color: orange,
                      strokeWidth: 6,
                      strokeCap: StrokeCap.round,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.library_books, size: 16, color: orange),
                      title('${(100 * ratio).floor()}%'),
                      FittedBox(child: note('$done из $goal')),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title(
                    _plural(
                      done,
                      'книга прочитана',
                      'книги прочитано',
                      'книг прочитано',
                    ),
                  ),
                  note(
                    done >= goal
                        ? 'Цель достигнута!'
                        : 'Осталось ${_plural(goal - done, "книга", "книги", "книг")} до конца года',
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (int i = 0; i < 3; i++) ...[
                        Expanded(
                          child: LinearProgressIndicator(
                            value: (ratio * 3 - i).clamp(0.0, 1.0),
                            minHeight: 6,
                            color: orange,
                            backgroundColor: border,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        Icon(
                          Icons.library_books,
                          size: 14,
                          color: ratio * 3 > i ? orange : currentTheme.muted,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ]),
    );
  }

  Widget distribution(ReadingSummary s) {
    final colors = [orange, Color(0xffa49d69), Color(0xffdbaf73)];
    final sorted = s.shelves.entries.where((e) => e.key != 'Другие').toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final groups = Map.fromEntries(sorted.take(2));
    final rest = s.seconds - groups.values.fold<int>(0, (a, b) => a + b);
    if (rest > 0) groups['Другие'] = rest;
    final formats = <String, int>{};
    for (final f in widget.formats) {
      formats[f] = (formats[f] ?? 0) + 1;
    }
    return panel([
      title('Чтение по полкам'),
      const SizedBox(height: 8),
      if (groups.isEmpty)
        note('За этот период пока нет чтения')
      else ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Row(
            children: [
              for (final (i, e) in groups.entries.indexed)
                Expanded(
                  flex: e.value,
                  child: Container(height: 9, color: colors[i]),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (i, e) in groups.entries.indexed)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 8, color: colors[i]),
                  const SizedBox(width: 4),
                  Flexible(
                    child: label(
                      '${e.key} (${(100 * e.value / s.seconds).round()}%)',
                      size: 10,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
      const SizedBox(height: 9),
      note(
        'Форматы ваших книг: ${formats.isEmpty ? "нет книг" : formats.entries.map((e) => "${e.value} ${e.key}").join(" · ")}',
      ),
    ]);
  }

  Widget report() {
    final now = DateTime.now();
    final s = ReadingSummary(data!, widget.shelves, period, now);
    final diff = s.seconds - s.previous;
    final heading = [
      'Время чтения на этой неделе',
      'Время чтения в этом месяце',
      'Время чтения в этом году',
      'Время чтения за всё время',
    ][period];
    final completed = _plural(
      s.finished.length,
      'книга завершена',
      'книги завершены',
      'книг завершено',
    );
    final streak = _plural(s.streak, 'день', 'дня', 'дней');
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Статистика чтения',
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: clay,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Поделиться',
                onPressed: () => channel.invokeMethod<void>(
                  'shareStats',
                  'Headspace Voice · ${periods[period]}\n$heading: ${_duration(s.seconds)}\nПрочитано: ${s.pages} стр. · $completed\nУдарный режим: $streak',
                ),
                icon: Icon(Icons.ios_share, size: 20, color: clay),
              ),
              IconButton(
                tooltip: 'Цели чтения',
                onPressed: editGoals,
                icon: Icon(
                  Icons.workspace_premium_outlined,
                  size: 22,
                  color: clay,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: currentTheme.panel,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                for (final (i, name) in periods.indexed)
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => period = i),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        decoration: BoxDecoration(
                          color: i == period ? orange : null,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: FittedBox(
                          child: label(
                            name,
                            color: i == period ? currentTheme.onButton : ink,
                            bold: i == period,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 13),
          panel([
            title(heading),
            const SizedBox(height: 4),
            label(_duration(s.seconds), size: 24, bold: true),
            if (period < 3)
              label(
                diff == 0
                    ? 'Как в прошлом периоде'
                    : '${diff > 0 ? "↑" : "↓"} на ${_duration(diff.abs())} ${diff > 0 ? "больше" : "меньше"}, чем ${["на прошлой неделе", "в прошлом месяце", "в прошлом году"][period]}',
                size: 11,
                color: diff > 0
                    ? (currentTheme == ReadingTheme.dark
                          ? const Color(0xff91d8a1)
                          : const Color(0xff417b48))
                    : diff < 0
                    ? clay
                    : muted,
              ),
            const SizedBox(height: 8),
            note(
              'Ср. время в день: ${_duration(s.seconds ~/ s.elapsedDays)} · Цель: $minutes мин',
            ),
          ], tinted: true),
          const SizedBox(height: 13),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              metric(
                Icons.menu_book,
                'Прочитано',
                '${s.pages} стр.',
                completed,
              ),
              const SizedBox(width: 10),
              metric(
                Icons.local_fire_department,
                'Ударный режим',
                streak,
                'Рекорд: ${_plural(s.record, "день", "дня", "дней")}',
              ),
            ],
          ),
          const SizedBox(height: 13),
          activity(s),
          const SizedBox(height: 13),
          goalCard(s, now.year),
          const SizedBox(height: 13),
          distribution(s),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            children: [
              Expanded(
                child: data != null
                    ? report()
                    : Center(
                        child: failed
                            ? TextButton(
                                onPressed: load,
                                child: const Text('Повторить загрузку'),
                              )
                            : const CircularProgressIndicator(),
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
