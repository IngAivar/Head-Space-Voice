import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'reading_theme.dart';

Future<String> _latestTag() async {
  final client = HttpClient()..userAgent = 'Headspace-Voice';
  Future<String> fetch() async {
    final request = await client.getUrl(
      Uri.https(
        'api.github.com',
        '/repos/IngAivar/Head-Space-Voice/releases/latest',
      ),
    );
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('GitHub ${response.statusCode}');
    }
    final body = await response.transform(utf8.decoder).join();
    return jsonDecode(body)['tag_name'] as String;
  }

  try {
    return await fetch().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}

String? newerVersion(String installed, String tag) {
  final match = RegExp(r'^v?(\d+\.\d+\.\d+)(?:_\d{2}\.\d{2}\.\d{2})?$')
      .firstMatch(tag);
  if (match == null) throw const FormatException();
  final version = match[1]!;
  final next = version.split('.').map(int.parse).toList();
  final current = installed.split('+').first.split('.').map(int.parse).toList();
  if (current.length != 3) throw const FormatException();
  for (var i = 0; i < 3; i++) {
    if (next[i] != current[i]) return next[i] > current[i] ? version : null;
  }
  return null;
}

/// Shares the last GitHub check across settings visits in this session.
/// (Сохраняет результат проверки GitHub между открытиями настроек в текущем сеансе.)
class UpdateCheck extends ValueNotifier<Future<String?>?> {
  UpdateCheck({this.fetch = _latestTag}) : super(null);
  final Future<String> Function() fetch;

  void start(String installed) {
    value = fetch().then((tag) => newerVersion(installed, tag));
    // The request may fail before the dialog's first frame.
    value!.ignore();
  }
}

/// Shows the installed Android version and opens the release dialog.
/// (Показывает установленную версию Android-приложения и открывает окно обновлений.)
class VersionButton extends StatelessWidget {
  const VersionButton({
    super.key,
    required this.installed,
    required this.updates,
  });
  final String installed;
  final UpdateCheck updates;

  Widget observe(Widget Function(AsyncSnapshot<String?>) render) =>
      ValueListenableBuilder(
        valueListenable: updates,
        builder: (_, future, _) => FutureBuilder<String?>(
          future: future,
          builder: (_, snapshot) => render(snapshot),
        ),
      );

  String status(AsyncSnapshot<String?> result) {
    if (result.connectionState == ConnectionState.none) {
      return 'Проверить обновления';
    }
    if (result.connectionState != ConnectionState.done) return 'Проверяем…';
    if (result.hasError) return 'Повторить проверку';
    return result.hasData ? 'Доступна ${result.data}' : 'Обновлений нет';
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: TextButton.styleFrom(
      foregroundColor: currentTheme.accent,
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
    ),
    icon: const Icon(Icons.system_update_alt, size: 17),
    label: observe(
      (result) => Text(
        'Версия $installed · ${status(result)}',
        style: const TextStyle(fontSize: 12),
      ),
    ),
    onPressed: () {
      updates.start(installed);
      showDialog<void>(
        context: context,
        builder: (ctx) => observe((result) => dialog(ctx, result)),
      );
    },
  );

  Future<void> openReleases(BuildContext context) async {
    try {
      await const MethodChannel('books').invokeMethod<void>('openReleases');
    } on PlatformException {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось открыть GitHub')),
        );
        Navigator.pop(context);
      }
    }
  }

  Widget dialog(BuildContext context, AsyncSnapshot<String?> result) {
    final theme = currentTheme;
    final done = result.connectionState == ConnectionState.done;
    final update = done && result.hasData;
    final error = done && result.hasError;
    return AlertDialog(
      scrollable: true,
      backgroundColor: theme.page,
      insetPadding: const EdgeInsets.all(22),
      title: Text(
        'Версия $installed',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'serif',
          fontSize: 21,
          fontWeight: FontWeight.bold,
          color: theme.text,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!done)
            CircularProgressIndicator(color: theme.accent)
          else if (error)
            Icon(Icons.cloud_off_outlined, size: 48, color: theme.accent)
          else
            Image.asset(
              update ? 'assets/yarn_cat.png' : 'assets/working_cat.png',
              height: 148,
              fit: BoxFit.contain,
              semanticLabel: update
                  ? 'Рыжий кот играет с красным клубком'
                  : 'Кот работает за ноутбуком',
            ),
          const SizedBox(height: 14),
          Text(
            !done
                ? 'Проверяем обновления…'
                : error
                ? 'Не удалось проверить обновления. Попробуйте ещё раз позже.'
                : update
                ? 'Доступна версия ${result.data}. Хотите обновиться?'
                : 'Установлена последняя версия приложения.',
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.text, fontSize: 16),
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        if (error || update)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: theme.button),
            onPressed: error
                ? () => updates.start(installed)
                : () => openReleases(context),
            child: Text(error ? 'Повторить' : 'Открыть GitHub Releases'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            done ? 'Закрыть' : 'Скрыть',
            style: TextStyle(color: theme.accent),
          ),
        ),
      ],
    );
  }
}
