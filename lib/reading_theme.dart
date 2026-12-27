import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

final appTheme = ValueNotifier(ReadingTheme.cream);
ReadingTheme get currentTheme => appTheme.value;

Future<void> applyTheme(ReadingTheme choice, Map<String, dynamic> prefs) async {
  final before = currentTheme;
  prefs['theme'] = choice.label;
  appTheme.value = choice;
  try {
    await const MethodChannel('books')
        .invokeMethod<String>('preferences', jsonEncode(prefs));
  } on PlatformException {
    if (currentTheme == choice) {
      appTheme.value = before;
      prefs['theme'] = before.label;
    }
    rethrow;
  }
}

/// Shares the page and control colors between the reader and app settings.
/// (Задаёт общую палитру страниц и элементов читалки для книги и настроек.)
enum ReadingTheme {
  cream(
    'Тёплая кремовая',
    0xfffff8ef,
    0xff402d23,
    0xfffbefdf,
    0xffa64c32,
    0xffcba98c,
  ),
  white('Белая', 0xffffffff, 0xff222326, 0xfff7f7f7, 0xff99442e, 0xffcacaca),
  sepia('Сепия', 0xffead6b0, 0xff462e18, 0xffe2c99e, 0xff813d21, 0xffb39668),
  dark('Тёмная', 0xff202124, 0xffe6dfd3, 0xff292a2e, 0xffffac7f, 0xff58575b);

  const ReadingTheme(
    this.label,
    this._page,
    this._text,
    this._panel,
    this._accent,
    this._line,
  );
  final String label;
  final int _page, _text, _panel, _accent, _line;
  Color get page => Color(_page);
  Color get text => Color(_text);
  Color get panel => Color(_panel);
  Color get accent => Color(_accent);
  Color get line => Color(_line);
  Color get surface => switch (this) {
    cream => const Color(0xfffffcf5),
    white => const Color(0xfffafafa),
    sepia => const Color(0xfff5e6ca),
    dark => const Color(0xff303135),
  };
  Color get muted => Color.lerp(text, page, 0.28)!;
  Color get selected =>
      Color.alphaBlend(accent.withValues(alpha: .15), surface);
  Color get narration => Color.alphaBlend(
    accent.withValues(alpha: this == dark ? .24 : .22),
    page,
  );
  Color get button => switch (this) {
    cream => const Color(0xffdb7946),
    white => const Color(0xffbc5437),
    sepia => const Color(0xff985632),
    dark => accent,
  };
  Color get onButton => this == dark ? page : Colors.white;

  ThemeData get material {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: this == dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: accent,
          onPrimary: onButton,
          surface: page,
          onSurface: text,
          onSurfaceVariant: muted,
          outline: line,
          outlineVariant: line,
          surfaceContainer: surface,
          surfaceContainerLow: panel,
          surfaceContainerHigh: surface,
          surfaceContainerHighest: panel,
          primaryContainer: selected,
          onPrimaryContainer: text,
          secondaryContainer: selected,
          onSecondaryContainer: text,
        );
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: page,
      dividerColor: line,
      cardColor: surface,
      canvasColor: page,
      textSelectionTheme: TextSelectionThemeData(
        selectionColor: accent.withValues(alpha: .32),
        cursorColor: accent,
        selectionHandleColor: accent,
      ),
    );
  }

  Color get match =>
      this == dark ? const Color(0xff714e22) : const Color(0xffffdf99);
  static ReadingTheme from(Object? name) =>
      values.where((v) => v.label == name).firstOrNull ?? cream;
}
