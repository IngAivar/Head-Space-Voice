import 'dart:convert';
import 'dart:typed_data';

String _ansi(List<int> bytes, bool russian) => String.fromCharCodes(
  bytes.map((b) {
    if (b < 128 || !russian) return b;
    if (b >= 192) return 0x410 + b - 192;
    return 'ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—�™љ›њќћџ ЎўЈ¤Ґ¦§Ё©Є«¬­®Ї°±Ііґµ¶·ё№є»јЅѕї'
        .codeUnitAt(b - 128);
  }),
);

String decodePlain(Uint8List bytes) {
  if (bytes.contains(0)) throw const FormatException();
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return _ansi(bytes, true);
  }
}

void _check(bool ok) {
  if (!ok) throw const FormatException('Повреждённый или неподдерживаемый DOC');
}

/// Reads bounded OLE streams without loading embedded objects or executing macros.
/// (Читает потоки OLE с ограничениями, не загружая вложения и не исполняя макросы.)
class _Compound {
  final Uint8List bytes;
  late final ByteData data = ByteData.sublistView(bytes);
  late final int size;
  final fat = <int>[];
  final entries = <String, (int, int)>{};
  late final mini = chain(entries['Root Entry']!.$1, fat, size, bytes, size);
  late final miniFat = words(chain(u32(data, 60), fat, size, bytes, size));

  static int u32(ByteData d, int i) => d.getUint32(i, Endian.little);
  static List<int> words(Uint8List b) {
    final d = ByteData.sublistView(b);
    return List.generate(b.length ~/ 4, (i) => u32(d, 4 * i));
  }

  _Compound(this.bytes) {
    _check(data.getUint64(0) == 0xd0cf11e0a1b11ae1);
    size = 1 << data.getUint16(30, Endian.little);
    _check(size == 512 || size == 4096);
    Uint8List sector(int n) =>
        Uint8List.sublistView(bytes, (n + 1) * size, (n + 2) * size);
    final ids = words(Uint8List.sublistView(bytes, 76, 512));
    var next = u32(data, 68);
    final count = u32(data, 44);
    _check(count <= bytes.length ~/ size && count * size <= 1024 * 1024);
    while (ids.length < count) {
      final extra = words(sector(next));
      next = extra.removeLast();
      ids.addAll(extra);
    }
    for (final n in ids.take(count)) {
      fat.addAll(words(sector(n)));
    }
    final dir = chain(u32(data, 48), fat, size, bytes, size);
    final d = ByteData.sublistView(dir);
    for (var i = 0; i < dir.length; i += 128) {
      final len = d.getUint16(i + 64, Endian.little);
      if (len < 2 || len > 64) continue;
      final key = String.fromCharCodes(
        List.generate(
          len ~/ 2 - 1,
          (j) => d.getUint16(i + 2 * j, Endian.little),
        ),
      );
      if (const {
        'WordDocument',
        '0Table',
        '1Table',
        'Root Entry',
      }.contains(key)) {
        entries.putIfAbsent(key, () => (u32(d, i + 116), u32(d, i + 120)));
      }
    }
  }

  Uint8List chain(int n, List<int> map, int step, Uint8List source, int base) {
    final seen = <int>{};
    final result = BytesBuilder(copy: false);
    while (n != 0xfffffffe) {
      _check(seen.add(n) && result.length < source.length);
      final pos = base + n * step;
      result.add(Uint8List.sublistView(source, pos, pos + step));
      n = map[n];
    }
    return result.takeBytes();
  }

  ByteData stream(String key) {
    final (start, length) = entries[key]!;
    final b = length < 4096
        ? chain(start, miniFat, 64, mini, 0)
        : chain(start, fat, size, bytes, size);
    return ByteData.sublistView(b, 0, length);
  }
}

// Word 97–2003: read only the main story from the CLX piece table.
String decodeWord(Uint8List bytes) {
  try {
    final file = _Compound(bytes);
    final doc = file.stream('WordDocument');
    int word(int i) => doc.getUint16(i, Endian.little);
    _check(word(0) == 0xa5ec && word(2) >= 0xc1 && (word(10) & 0x8100) == 0);
    final table = file.stream((word(10) & 512) == 0 ? '0Table' : '1Table');
    final russian = (word(6) & 1023) == 25;
    final length = _Compound.u32(doc, 76);
    _check(length > 0 && length <= 16 * 1024 * 1024);
    var pos = _Compound.u32(doc, 418);
    final end = pos + _Compound.u32(doc, 422);
    _check(end <= table.lengthInBytes);
    while (pos < end && table.getUint8(pos) == 1) {
      pos += 3 + table.getUint16(pos + 1, Endian.little);
    }
    _check(table.getUint8(pos) == 2);
    final len = _Compound.u32(table, pos + 1);
    pos += 5;
    _check(len >= 16 && (len - 4) % 12 == 0 && pos + len <= end);
    final pieces = (len - 4) ~/ 12;
    final text = StringBuffer();
    for (var i = 0; i < pieces && text.length < length; i++) {
      final start = _Compound.u32(table, pos + 4 * i);
      final stop = _Compound.u32(table, pos + 4 * i + 4).clamp(0, length);
      _check(start == text.length && stop >= start);
      final fc = _Compound.u32(table, pos + 4 * (pieces + 1) + 8 * i + 2);
      final count = stop - start;
      if ((fc & 0x40000000) != 0) {
        final offset = (fc & 0x3fffffff) ~/ 2;
        text.write(
          _ansi(Uint8List.sublistView(doc, offset, offset + count), russian),
        );
      } else {
        for (var j = 0; j < count; j++) {
          text.writeCharCode(word(fc + 2 * j));
        }
      }
    }
    _check(text.length == length);
    return text
        .toString()
        .replaceAll(RegExp(r'[\x07\x0b\x0c]'), '\n')
        .replaceAll(RegExp(r'[\x00-\x08\x0e-\x1f]'), '');
  } on Object {
    throw const FormatException('Не удалось прочитать DOC');
  }
}

String webArchive(Uint8List bytes) {
  final raw = latin1.decode(bytes).replaceAll('\r\n', '\n');
  final boundary = RegExp(
    r'boundary\s*=\s*"?([^"\s;]+)',
    caseSensitive: false,
  ).firstMatch(raw)?.group(1);
  if (boundary == null || boundary.length > 200) throw const FormatException();
  final marker = '\n--$boundary';
  var start = raw.indexOf(marker);
  for (var n = 0; start >= 0 && n < 256; n++) {
    start += marker.length;
    final end = raw.indexOf(marker, start);
    if (end < 0) break;
    final part = raw.substring(start, end);
    start = end;
    final split = part.indexOf('\n\n');
    if (split < 0) continue;
    final header = part.substring(0, split).toLowerCase();
    if (!header.contains('text/html')) continue;
    var body = part.substring(split + 2);
    if (body.length > 12 * 1024 * 1024) throw const FormatException();
    if (header.contains('base64')) {
      return decodePlain(base64.decode(body.replaceAll(RegExp(r'\s'), '')));
    }
    if (header.contains('quoted-printable')) {
      body = body
          .replaceAll('=\n', '')
          .replaceAllMapped(
            RegExp('=([a-fA-F0-9]{2})'),
            (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)),
          );
    }
    return decodePlain(latin1.encode(body));
  }
  throw const FormatException();
}

String rtfText(Uint8List bytes) {
  final raw = latin1.decode(bytes).trimLeft();
  if (!raw.startsWith(r'{\rtf')) throw const FormatException();
  final russian = raw.contains(r'\ansicpg1251');
  final groups = <(bool, int)>[];
  var hidden = false, uc = 1, skip = 0;
  final out = StringBuffer();
  final control = RegExp(
    r"([a-zA-Z]+)(-?\d+)? ?|'([a-fA-F0-9]{2})|(.)",
    dotAll: true,
  );
  void emit(int c) {
    if (skip > 0) {
      skip--;
      return;
    }
    if (!hidden) out.write(_ansi([c], russian));
  }

  for (int i = 0; i < raw.length;) {
    final c = raw.codeUnitAt(i++);
    if (c == 123) {
      if (groups.length > 128) throw const FormatException();
      groups.add((hidden, uc));
    } else if (c == 125) {
      if (groups.isEmpty) throw const FormatException();
      (hidden, uc) = groups.removeLast();
      skip = 0;
    } else if (c == 92) {
      final token = control.matchAsPrefix(raw, i);
      if (token == null) throw const FormatException();
      i = token.end;
      final word = token[1] ?? token[4];
      final arg = int.tryParse(token[2] ?? '') ?? 0;
      if (token[3] != null) {
        emit(int.parse(token[3]!, radix: 16));
        continue;
      }
      if (const {
        '*',
        'fonttbl',
        'colortbl',
        'stylesheet',
        'info',
        'pict',
        'object',
        'fldinst',
        'header',
        'footer',
        'listtable',
        'generator',
        'datastore',
      }.contains(word)) {
        hidden = true;
      }
      if (word == 'bin') {
        if (arg < 0 || arg > raw.length - i) throw const FormatException();
        i += arg;
      }
      if (hidden) continue;
      switch (word) {
        case 'uc':
          uc = arg.clamp(0, 32);
        case 'u':
          out.writeCharCode(arg & 65535);
          skip = uc;
        case 'par':
        case 'line':
        case 'page':
          out.writeln();
        case 'tab':
        case '~':
          out.write(' ');
        case '{':
        case '}':
        case '\\':
          emit(word!.codeUnitAt(0));
      }
    } else if (c >= 32) {
      emit(c);
    }
  }
  if (groups.isNotEmpty) throw const FormatException();
  return out.toString();
}
