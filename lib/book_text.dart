import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

List<String> readBook(String path) {
  final file = File(path);
  const limit = 32 * 1024 * 1024;
  if (file.lengthSync() > 128 * 1024 * 1024) throw const FormatException();
  final paragraphs = <String>[];
  void add(String text) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isNotEmpty) paragraphs.add(clean);
  }

  if (path.toLowerCase().endsWith('.fb2')) {
    if (file.lengthSync() > limit) throw const FormatException();
    final doc = XmlDocument.parse(file.readAsStringSync());
    if (doc.rootElement.name.local != 'FictionBook') {
      throw const FormatException();
    }
    for (final body in doc.rootElement.childElements.where(
      (e) => e.name.local == 'body',
    )) {
      for (final node in body.descendants.whereType<XmlElement>()) {
        if (const {
          'p',
          'v',
          'subtitle',
          'text-author',
        }.contains(node.name.local)) {
          add(node.innerText);
        }
      }
    }
  } else {
    final zip = ZipDecoder().decodeBytes(file.readAsBytesSync());
    var remaining = limit;
    String extract(String name) {
      final item = zip.findFile(name);
      if (item == null || item.size > remaining) throw const FormatException();
      remaining -= item.size;
      return utf8.decode(item.content);
    }

    final container = XmlDocument.parse(extract('META-INF/container.xml'));
    final opf = container.descendants
        .whereType<XmlElement>()
        .firstWhere((e) => e.name.local == 'rootfile')
        .getAttribute('full-path')!;
    final package = XmlDocument.parse(extract(opf));
    final elements = package.descendants.whereType<XmlElement>();
    final items = {
      for (final item in elements.where((e) => e.name.local == 'item'))
        item.getAttribute('id')!: item.getAttribute('href')!,
    };
    for (final ref in elements.where((e) => e.name.local == 'itemref')) {
      final href = items[ref.getAttribute('idref')]!;
      final name = Uri.decodeComponent(Uri(path: opf).resolve(href).path);
      final body = html.parse(extract(name)).body!;
      for (final node in body.querySelectorAll('script,style')) {
        node.remove();
      }
      final blocks = body.querySelectorAll(
        'p,h1,h2,h3,h4,h5,h6,li,pre,blockquote,div,section,td',
      );
      if (blocks.isEmpty) add(body.text);
      for (final node in blocks) {
        if (node.querySelector(
              'p,h1,h2,h3,h4,h5,h6,li,pre,blockquote,div,section,td',
            ) ==
            null) {
          add(node.text);
        }
      }
    }
  }
  if (paragraphs.isEmpty) throw const FormatException();
  return paragraphs;
}
