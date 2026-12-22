import 'dart:convert';
import 'dart:io';

import 'document_text.dart';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

/// Stores text and chapters. Each PDF entry represents one source page.
/// (Текст книги и указатель глав. Для PDF каждый элемент списка соответствует одному исходному листу.)
class BookText {
  final List<String> paragraphs;
  final Map<int, String> chapters;
  final bool pdf;
  BookText(this.paragraphs, this.chapters, {this.pdf = false});
}

List<String> readBook(String path) => parseBook(path).paragraphs;

BookText parseBook(String path) {
  final chapters = <int, String>{};
  final file = File(path);
  const limit = 32 * 1024 * 1024;
  if (file.lengthSync() > 128 * 1024 * 1024) throw const FormatException();
  final paragraphs = <String>[];
  void add(String text) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isNotEmpty) paragraphs.add(clean);
  }

  void markup(String source, String name, Map<String, String> labels) {
    final body = html.parse(source).body!;
    for (final node in body.querySelectorAll(
      'script,style,template,iframe,object,embed,noscript',
    )) {
      node.remove();
    }
    final start = paragraphs.length;
    final buffer = StringBuffer();
    void flush() {
      add(buffer.toString());
      buffer.clear();
    }

    void visit(dom.Node node) {
      if (node is dom.Text) {
        buffer.write(node.data);
        return;
      }
      if (node is! dom.Element) return;
      final heading = const {
        'h1',
        'h2',
        'h3',
        'h4',
        'h5',
        'h6',
      }.contains(node.localName);
      final block =
          heading ||
          const {
            'p',
            'div',
            'section',
            'article',
            'li',
            'pre',
            'blockquote',
            'td',
            'br',
            'hr',
          }.contains(node.localName);
      if (block) flush();
      final target = labels['$name#${node.id}'];
      if (target != null) chapters[paragraphs.length] = target;
      if (heading && node.text.trim().isNotEmpty) {
        chapters.putIfAbsent(
          paragraphs.length,
          () => node.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
        );
      }
      for (final child in node.nodes) {
        visit(child);
      }
      if (block) flush();
    }

    visit(body);
    flush();
    if (paragraphs.length > start && labels.containsKey(name)) {
      chapters[start] = labels[name]!;
    }
  }

  final extension = path.split('.').last.toLowerCase();
  if (extension == 'mobi' || extension == 'azw3') {
    markup(kindleMarkup(file.readAsBytesSync()), '', {});
  } else if (const {'html', 'htm', 'mhtml', 'mht'}.contains(extension)) {
    if (file.lengthSync() > limit) throw const FormatException();
    final bytes = file.readAsBytesSync();
    markup(
      extension.startsWith('m') ? webArchive(bytes) : decodePlain(bytes),
      '',
      {},
    );
  } else if (extension == 'rtf') {
    for (final line in const LineSplitter().convert(
      rtfText(file.readAsBytesSync()),
    )) {
      add(line);
    }
  } else if (extension == 'txt' || extension == 'doc') {
    if (file.lengthSync() > limit) throw const FormatException();
    final bytes = file.readAsBytesSync();
    final text = extension == 'txt' ? decodePlain(bytes) : decodeWord(bytes);
    for (final line in const LineSplitter().convert(text)) {
      add(line);
      if (paragraphs.length > 200000) throw const FormatException();
    }
  } else if (extension == 'fb2') {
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
          final parent = node.parentElement;
          if (parent?.name.local == 'title' &&
              parent!.childElements.first == node) {
            final title = parent.childElements
                .map((e) => e.innerText.trim())
                .join(' ')
                .trim();
            if (title.isNotEmpty) chapters[paragraphs.length] = title;
          }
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
    final labels = <String, String>{};
    void label(String base, String? href, String title) {
      if (href == null || title.trim().isEmpty) return;
      final uri = Uri(path: base).resolve(href);
      labels[Uri.decodeComponent(uri.path) +
          (uri.hasFragment
              ? '#${Uri.decodeComponent(uri.fragment)}'
              : '')] = title
          .trim();
    }

    // Navigation is optional. A damaged index must not block reading the spine.
    for (final item in elements.where((e) => e.name.local == 'item')) {
      final ncx = item.getAttribute('media-type') == 'application/x-dtbncx+xml';
      final nav =
          item.getAttribute('properties')?.split(' ').contains('nav') ?? false;
      if (!ncx && !nav) continue;
      try {
        final base = Uri.decodeComponent(
          Uri(path: opf).resolve(item.getAttribute('href')!).path,
        );
        final markup = extract(base);
        if (ncx) {
          for (final point
              in XmlDocument.parse(markup).descendants
                  .whereType<XmlElement>()
                  .where((e) => e.name.local == 'navPoint')) {
            final target = point.childElements.firstWhere(
              (e) => e.name.local == 'content',
            );
            label(
              base,
              target.getAttribute('src'),
              point.childElements
                  .firstWhere((e) => e.name.local == 'navLabel')
                  .innerText,
            );
          }
        } else {
          final navs = html.parse(markup).querySelectorAll('nav');
          final toc = navs.firstWhere(
            (n) => n.attributes.values.contains('toc'),
            orElse: () => navs.first,
          );
          for (final link in toc.querySelectorAll('a[href]')) {
            label(base, link.attributes['href'], link.text);
          }
        }
      } catch (_) {
        continue;
      }
    }
    for (final ref in elements.where((e) => e.name.local == 'itemref')) {
      final href = items[ref.getAttribute('idref')]!;
      final name = Uri.decodeComponent(Uri(path: opf).resolve(href).path);
      markup(extract(name), name, labels);
    }
  }
  if (paragraphs.isEmpty) throw const FormatException();
  chapters.removeWhere((index, _) => index >= paragraphs.length);
  return BookText(paragraphs, chapters);
}

BookText parseWordXml(List<int> bytes) {
  final source = utf8.decode(bytes);
  if (source.contains('<!DOCTYPE')) throw const FormatException();
  final doc = XmlDocument.parse(source);
  final lines = <String>[];
  final chapters = <int, String>{};
  for (final p in doc.descendants.whereType<XmlElement>().where(
    (e) => e.name.local == 'p',
  )) {
    final text = StringBuffer();
    var heading = false;
    for (final node in p.descendants.whereType<XmlElement>()) {
      switch (node.name.local) {
        case 't':
          text.write(node.innerText);
        case 'br':
        case 'tab':
          text.write(' ');
        case 'pStyle':
          heading = node.attributes.any(
            (a) => a.value.toLowerCase().startsWith('heading'),
          );
      }
    }
    final line = text.toString().trim();
    if (line.isEmpty) continue;
    if (heading) chapters[lines.length] = line;
    lines.add(line);
  }
  if (lines.isEmpty) throw const FormatException();
  return BookText(lines, chapters);
}
