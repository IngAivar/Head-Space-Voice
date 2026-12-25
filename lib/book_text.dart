import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'document_text.dart';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

typedef Fb2Run = ({String text, Map<String, String> style});

Map<String, String> _fontProperties(String css) {
  const allowed = {'font-weight', 'font-style'};
  final result = <String, String>{};
  for (final item in css.split(';')) {
    final key = item.split(':').first.trim().toLowerCase();
    if (allowed.contains(key) && item.contains(':')) {
      result[key] = item.substring(item.indexOf(':') + 1).trim().toLowerCase();
    }
  }
  return result;
}

/// Stores text and chapters. Each PDF entry represents one source page.
/// (Текст книги и указатель глав. Для PDF каждый элемент списка соответствует одному исходному листу.)
class BookText {
  final Map<String, String> details;
  final List<String> paragraphs;
  final Map<int, String> chapters;
  final bool pdf;
  final int introLength;
  final Set<int> fb2TitleParagraphs;
  final Map<int, List<Fb2Run>> fb2Runs;
  final Map<int, List<Uint8List>> imagesBefore;
  BookText(
    this.paragraphs,
    this.chapters, {
    this.pdf = false,
    this.details = const {},
    this.introLength = 0,
    this.fb2TitleParagraphs = const {},
    this.fb2Runs = const {},
    this.imagesBefore = const {},
  });
}

List<String> readBook(String path) => parseBook(path).paragraphs;

Map<String, String> readDetails(String path) =>
    parseBook(path, metadataOnly: true).details;

BookText parseBook(String path, {bool metadataOnly = false}) {
  final details = <String, String>{};
  final chapters = <int, String>{};
  final file = File(path);
  const limit = 32 * 1024 * 1024;
  if (file.lengthSync() > 128 * 1024 * 1024) throw const FormatException();
  final paragraphs = <String>[];
  final images = <int, List<Uint8List>>{};
  var introLength = 0;
  final fb2TitleParagraphs = <int>{};
  final fb2Runs = <int, List<Fb2Run>>{};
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
    final binaries = {
      for (final e in doc.rootElement.childElements)
        if (e.name.local == 'binary' && e.getAttribute('id') != null)
          '#${e.getAttribute('id')}': e,
    };
    final decoded = <String, Uint8List?>{};
    Uint8List? decode(String ref) {
      final data = binaries[ref]?.innerText.replaceAll(RegExp(r'\s+'), '');
      if (data == null || data.isEmpty) return null;
      try {
        return base64Decode(data);
      } on FormatException {
        return null;
      }
    }

    final rules = <String, Map<String, String>>{};
    for (final sheet in doc.rootElement.childElements.where(
      (e) => e.name.local == 'stylesheet',
    )) {
      final css = sheet.innerText.replaceAll(
        RegExp(r'/\*.*?\*/', dotAll: true),
        '',
      );
      for (final match in RegExp(r'([^{}]+)\{([^{}]*)\}').allMatches(css)) {
        final properties = _fontProperties(match[2]!);
        for (final selector in match[1]!.split(',')) {
          (rules[selector.trim()] ??= {}).addAll(properties);
        }
      }
    }

    void flush(List<Fb2Run> runs) {
      if (runs.isEmpty) return;
      final last = runs.last;
      runs.last = (text: last.text.trimRight(), style: last.style);
      if (runs.last.text.isEmpty) runs.removeLast();
      if (runs.isEmpty) return;
      if (runs.any((r) => r.style.isNotEmpty)) {
        fb2Runs[paragraphs.length] = List.of(runs);
      }
      paragraphs.add(runs.map((r) => r.text).join());
      runs.clear();
    }

    final whitespace = RegExp(r'\s+');
    void visit(
      XmlElement node, [
      List<Fb2Run>? buffer,
      Map<String, String> inherited = const {},
    ]) {
      if (node.name.local == 'image') {
        for (final attr in node.attributes.where(
          (a) => a.name.local == 'href',
        )) {
          final ref = attr.value.trim();
          final bytes = decoded.putIfAbsent(ref, () => decode(ref));
          if (bytes == null) continue;
          if (buffer != null) flush(buffer);
          (images[paragraphs.length] ??= []).add(bytes);
          break;
        }
        return;
      }
      final paragraph =
          buffer == null &&
          const {'p', 'v', 'subtitle', 'text-author'}.contains(node.name.local);
      final start = paragraphs.length;
      if (paragraph) buffer = [];
      final tag = node.name.local;
      final name = tag == 'style' ? node.getAttribute('name') : null;
      final inline = node.getAttribute('style');
      final style = <String, String>{
        ...inherited,
        if (tag == 'strong') 'font-weight': 'bold',
        if (tag == 'emphasis') 'font-style': 'italic',
        ...?rules[tag],
        if (name != null) ...?rules['.$name'],
        if (inline != null) ..._fontProperties(inline),
      };
      for (final child in node.children) {
        if (child is XmlElement) {
          visit(child, buffer, style);
        } else if (buffer != null && (child is XmlText || child is XmlCDATA)) {
          var text = child.value!.replaceAll(whitespace, ' ');
          if (buffer.isEmpty || buffer.last.text.endsWith(' ')) {
            text = text.trimLeft();
          }
          if (text.isNotEmpty) buffer.add((text: text, style: style));
        }
      }
      if (paragraph) flush(buffer!);
      if (node.name.local == 'title' && paragraphs.length > start) {
        chapters[start] = paragraphs
            .getRange(start, paragraphs.length)
            .join(' ');
        for (var i = start; i < paragraphs.length; i++) {
          fb2TitleParagraphs.add(i);
        }
      }
    }

    final info = doc.rootElement.childElements
        .where((e) => e.name.local == 'description')
        .expand((e) => e.childElements)
        .where((e) => e.name.local == 'title-info')
        .firstOrNull;
    if (info != null) {
      final fields = info.childElements;
      final publication = info.parentElement?.getElement('publish-info');
      details.addAll({
        'Полное название': info.getElement('book-title')?.innerText ?? '',
        'Автор': info
            .findElements('author')
            .map((author) {
              final name = ['first-name', 'middle-name', 'last-name']
                  .map((key) => author.getElement(key)?.innerText.trim() ?? '')
                  .where((part) => part.isNotEmpty)
                  .join(' ');
              return name.isEmpty
                  ? author.getElement('nickname')?.innerText ?? ''
                  : name;
            })
            .where((name) => name.isNotEmpty)
            .join(', '),
        'Серия': info
            .findElements('sequence')
            .map(
              (series) => _seriesName(
                series.getAttribute('name'),
                series.getAttribute('number'),
              ),
            )
            .where((name) => name.isNotEmpty)
            .join(', '),
        'Жанр': info.findElements('genre').map((e) => e.innerText).join(', '),
        'Язык': info.getElement('lang')?.innerText ?? '',
        'Издательство': publication?.getElement('publisher')?.innerText ?? '',
        'Год издания': publication?.getElement('year')?.innerText ?? '',
        'ISBN': publication?.getElement('isbn')?.innerText ?? '',
      });
      final cover = fields
          .where((e) => e.name.local == 'coverpage')
          .firstOrNull;
      if (cover != null) visit(cover);
      final annotation = fields
          .where((e) => e.name.local == 'annotation')
          .firstOrNull;
      if (annotation != null && annotation.innerText.trim().isNotEmpty) {
        chapters[0] = 'Аннотация';
        add('Аннотация');
        visit(annotation);
        if (paragraphs.length == 1) add(annotation.innerText);
        introLength = paragraphs.length;
        details['Аннотация'] = paragraphs.skip(1).join('\n\n');
      }
    }
    if (metadataOnly) return BookText([], {}, details: details);
    for (final body in doc.rootElement.childElements.where(
      (e) => e.name.local == 'body',
    )) {
      visit(body);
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
    final metadata = package.rootElement.childElements
        .where((e) => e.name.local == 'metadata')
        .firstOrNull;
    if (metadata != null) {
      Iterable<XmlElement> fields(String key) =>
          metadata.childElements.where((e) => e.name.local == key);
      String values(String key) =>
          fields(key)
              .map((e) => e.innerText.trim())
              .where((s) => s.isNotEmpty)
              .join(', ');
      final meta = fields('meta');
      String? calibre(String key) => meta
          .where((e) => e.getAttribute('name') == 'calibre:$key')
          .firstOrNull
          ?.getAttribute('content');
      final collection = meta
          .where((e) => e.getAttribute('property') == 'belongs-to-collection')
          .firstOrNull;
      final position = meta
          .where(
            (e) =>
                e.getAttribute('property') == 'group-position' &&
                e.getAttribute('refines') ==
                    '#${collection?.getAttribute('id')}',
          )
          .firstOrNull;
      final isbnPrefix = RegExp(r'^(?:urn:)?isbn:', caseSensitive: false);
      final isbn = fields('identifier')
          .where(
            (id) =>
                isbnPrefix.hasMatch(id.innerText.trim()) ||
                id.attributes.any(
                  (a) =>
                      a.name.local == 'scheme' &&
                      a.value.toLowerCase() == 'isbn',
                ),
          )
          .firstOrNull;
      final description = values('description');
      details.addAll({
        'Полное название': values('title'),
        'Автор': values('creator'),
        if (isbn != null)
          'ISBN': isbn.innerText.trim().replaceFirst(isbnPrefix, '').trim(),
        'Серия': _seriesName(
          collection?.innerText ?? calibre('series'),
          collection == null ? calibre('series_index') : position?.innerText,
        ),
        'Жанр': values('subject'),
        'Язык': values('language'),
        'Издательство': values('publisher'),
        'Дата издания': values('date'),
        'Аннотация': description.contains('<')
            ? html.parseFragment(description).text ?? ''
            : description,
      });
    }
    if (metadataOnly) return BookText([], {}, details: details);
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
  if (paragraphs.isEmpty && images.isEmpty) throw const FormatException();
  chapters.removeWhere((index, _) => index >= paragraphs.length);
  details.removeWhere((_, value) => value.trim().isEmpty);
  return BookText(
    paragraphs,
    chapters,
    details: details.map((key, value) => MapEntry(key, value.trim())),
    imagesBefore: images,
    introLength: introLength,
    fb2TitleParagraphs: fb2TitleParagraphs,
    fb2Runs: fb2Runs,
  );
}

String _seriesName(String? name, String? number) {
  if (name == null || name.trim().isEmpty) return '';
  return number == null || number.isEmpty ? name : '$name · № $number';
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
