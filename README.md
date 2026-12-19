# Head-Space-Voice

Р“РѕР»РѕСЃРѕРІРѕР№/РїСЂРѕСЃС‚СЂР°РЅСЃС‚РІРµРЅРЅС‹Р№ РёРЅС‚РµСЂС„РµР№СЃ Рё С‚СѓР»С‡РµР№РЅС‹ РґР»СЏ СЃР±РѕСЂРєРё РЅР°С‚РёРІРЅС‹С… РїСЂРёР»РѕР¶РµРЅРёР№.

## Р¦РµР»РµРІРѕР№ СЃС‚РµРє
| РџР»Р°С‚С„РѕСЂРјР° | РўРµС…РЅРѕР»РѕРіРёСЏ | РЎС‚Р°С‚СѓСЃ |
|---|---|---|
| Windows / Linux / macOS | Python 3.12 + PySide6/Qt 6.12, СЃР±РѕСЂРєР° PyInstaller (onefile) | РїР°Р№РїР»Р°Р№РЅ РїСЂРѕРІРµСЂРµРЅ: gui_test.py -> dist/qt_smoke.exe (~45 РњР‘), exit 0 |
| Android | python-for-android 2026.5.9 + Kivy 2.3.2 | РІ РЅР°СЃС‚СЂРѕР№РєРµ (JDK/SDK) |
| iOS | PWA РЅР° Cloudflare | РїР»Р°РЅ |

## РћРєСЂСѓР¶РµРЅРёРµ СЃР±РѕСЂРєРё
- Windows 11 (build 26300), Ryzen 7 9850X3D, Gigabyte B650 EAGLE AX
- Python 3.12.16 (uv), PySide6 6.12.1, PyInstaller 6.22.3
- WSL2: Ubuntu 26.04 LTS (СЏРґСЂРѕ 6.18.58.1-microsoft-standard-WSL2), РїРѕР»СЊР·РѕРІР°С‚РµР»СЊ aivar (uid 1000)
- Bun 26.3.0, .NET 8/9/10 SDK, Rust 1.100.1 (x86_64-pc-windows-msvc)

## РЎС‚СЂСѓРєС‚СѓСЂР° СЂРµРїРѕР·РёС‚РѕСЂРёСЏ
- `gui_test.py` вЂ” Qt-smoke С‚РµСЃС‚ (РѕРєРЅРѕ 420x160, РїСЂРѕРІРµСЂРєР° PySide6)
- `qt_smoke.spec` вЂ” spec PyInstaller РґР»СЏ onefile-СЃР±РѕСЂРєРё