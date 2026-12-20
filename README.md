# Head-Space-Voice

Голосовой/пространственный интерфейс и тулчейн для сборки нативных приложений.

## Целевой стек

| Платформа | Технология | Статус |
|---|---|---|
| Windows / Linux / macOS | Python 3.12 + PySide6/Qt 6.12, сборка PyInstaller (onefile) | Пайплайн проверен: `gui_test.py` -> `dist/qt_smoke.exe` (~45 МБ), exit 0 |
| Android | python-for-android 2026.5.9 + Kivy 2.3.2 | В настройке (JDK/SDK) |
| iOS | PWA на Cloudflare | План |

## Окружение сборки

- Windows 11 (build 26300), Ryzen 7 9850X3D, Gigabyte B650 EAGLE AX
- Python 3.12.16 (`uv`), PySide6 6.12.1, PyInstaller 6.22.3
- WSL2: Ubuntu 26.04 LTS (ядро `6.18.58.1-microsoft-standard-WSL2`), пользователь `aivar` (uid 1000)
- Bun 26.3.0, .NET 8/9/10 SDK, Rust 1.100.1 (`x86_64-pc-windows-msvc`)

## Структура репозитория

- `gui_test.py` — Qt-smoke тест (окно `420x160`, проверка PySide6)
- `qt_smoke.spec` — spec PyInstaller для onefile-сборки

## Headspace Voice для Android

Текущая версия использует Flutter 3.50.3 и Dart. Команды из корня проекта — `flutter pub get`, `flutter test`, `flutter run` и `flutter build apk --debug`.

Кнопка «Добавить книгу» открывает системный выбор файла. Приложение проверяет расширение EPUB, FB2 или PDF и непустой размер. Копии сохраняются в files/books по SHA-256 содержимого. При удалении приложения локальные копии удаляются. Оригиналы остаются на месте.

При повторном импорте приложение предлагает сохранить отдельную пронумерованную копию. Кнопка корзины после подтверждения удаляет только выбранную запись и её локальный файл.
