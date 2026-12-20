import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'book_text.dart';

const _books = MethodChannel('books');

class Reader extends StatefulWidget {
  final String id;
  final String title;
  const Reader({super.key, required this.id, required this.title});
  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> {
  late final content = open();
  Future<Object> open() async {
    final result = await _books.invokeMethod<Object>('open', {'id': widget.id});
    if (result is int) return result;
    return compute(readBook, result as String);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      foregroundColor: const Color(0xff492f24),
      leading: BackButton(onPressed: () => Navigator.pop(context)),
      title: Text(
        widget.title,
        style: const TextStyle(fontFamily: 'serif', fontSize: 20),
      ),
    ),
    body: SafeArea(
      child: FutureBuilder<Object>(
        future: content,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Text(
                  'Не удалось открыть книгу. Возможно, файл повреждён, защищён или слишком велик.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final data = snapshot.data;
          if (data is int) {
            return ListView.builder(
              itemCount: data,
              itemBuilder: (context, index) =>
                  _Page(id: widget.id, index: index),
            );
          }
          if (data is List<String>) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 44),
                  itemCount: data.length,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      data[index],
                      style: const TextStyle(
                        fontFamily: 'serif',
                        fontSize: 19,
                        height: 1.55,
                        color: Color(0xff402d23),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }
          return const Center(child: CircularProgressIndicator());
        },
      ),
    ),
  );
}

class _Page extends StatefulWidget {
  final String id;
  final int index;
  const _Page({required this.id, required this.index});
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  late final image = _books.invokeMethod<Uint8List>('page', {
    'id': widget.id,
    'page': widget.index,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: FutureBuilder<Uint8List?>(
      future: image,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return Image.memory(snapshot.data!, fit: BoxFit.fitWidth);
        }
        return AspectRatio(
          aspectRatio: 0.71,
          child: Center(
            child: snapshot.hasError
                ? Text('Страница ${widget.index + 1} недоступна')
                : const CircularProgressIndicator(),
          ),
        );
      },
    ),
  );
}
