import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

Uint8List? readCover(String path) {
  const limit = 32 * 1024 * 1024;
  try {
    final file = File(path);
    if (path.toLowerCase().endsWith('.fb2')) {
      if (file.lengthSync() > limit) return null;
      final root = XmlDocument.parse(file.readAsStringSync()).rootElement;
      final image = root
          .getElement('description')
          ?.getElement('title-info')
          ?.getElement('coverpage')
          ?.getElement('image');
      final ref = image?.attributes
          .where((a) => a.name.local == 'href')
          .firstOrNull
          ?.value;
      if (ref == null || !ref.startsWith('#')) return null;
      final data = root
          .findElements('binary')
          .firstWhere((e) => e.getAttribute('id') == ref.substring(1))
          .innerText;
      return base64Decode(data.replaceAll(RegExp(r'\s+'), ''));
    }
    if (!path.toLowerCase().endsWith('.epub') ||
        file.lengthSync() > 4 * limit) {
      return null;
    }
    final zip = ZipDecoder().decodeBytes(file.readAsBytesSync());
    Uint8List bytes(String name) {
      final item = zip.findFile(name);
      if (item == null || item.size > limit) throw const FormatException();
      return item.content;
    }

    XmlDocument xml(String name) => XmlDocument.parse(utf8.decode(bytes(name)));
    final opf = xml('META-INF/container.xml')
        .findAllElements('rootfile')
        .first
        .getAttribute('full-path')!;
    final package = xml(opf);
    final id = package
        .findAllElements('meta')
        .where((e) => e.getAttribute('name') == 'cover')
        .firstOrNull
        ?.getAttribute('content');
    final items = package.findAllElements('item');
    final cover =
        items
            .where(
              (e) => (e.getAttribute('properties') ?? '')
                  .split(RegExp(r'\s+'))
                  .contains('cover-image'),
            )
            .firstOrNull ??
        items
            .where((e) => id != null && e.getAttribute('id') == id)
            .firstOrNull;
    final href = cover?.getAttribute('href');
    if (href == null) return null;
    return bytes(Uri.decodeComponent(Uri(path: opf).resolve(href).path));
  } on Exception {
    return null;
  } on StateError {
    return null;
  } on TypeError {
    return null;
  }
}
