part of 'reader.dart';

/// Edits complete paragraphs intersecting the current reader page.
/// (Редактирует целиком абзацы, попавшие на текущую страницу читалки.)
class _TextEditor extends StatefulWidget {
  final BookText book;
  final List<int> indices;
  final double fontSize;
  final Future<void> Function(Map<int, String>) save;

  const _TextEditor({
    required this.book,
    required this.indices,
    required this.fontSize,
    required this.save,
  });

  @override
  State<_TextEditor> createState() => _TextEditorState();
}

/// Keeps drafts separate from the reader until the book copy is saved.
/// (Хранит черновик отдельно от текста читалки до сохранения правок копии.)
class _TextEditorState extends State<_TextEditor> {
  final draft = <int, String>{};
  bool saving = false;

  Future<void> save() async {
    if (saving || draft.isEmpty) return;
    setState(() => saving = true);
    try {
      await widget.save(draft);
      if (mounted) Navigator.pop(context);
    } on PlatformException {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось сохранить правки. Попробуйте ещё раз.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      backgroundColor: const Color(0xfffff8ef),
      appBar: AppBar(
        backgroundColor: _panelColor,
        shape: const Border(bottom: _panelLine),
        automaticallyImplyLeading: false,
        titleSpacing: 8,
        title: TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        actions: [
          TextButton(
            onPressed: saving || draft.isEmpty ? null : save,
            child: const Text('Сохранить'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              children: [for (final index in widget.indices) paragraph(index)],
            ),
          ),
        ),
      ),
    ),
  );

  Widget paragraph(int index) {
    final book = widget.book;
    final title = book.fb2TitleParagraphs.contains(index);
    final heading = title || book.chapters.containsKey(index);
    final original = book.paragraphs[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextFormField(
        key: ValueKey(index),
        initialValue: draft[index] ?? original,
        readOnly: saving,
        maxLines: null,
        cursorColor: _clay,
        textAlign: title ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          fontFamily: 'serif',
          fontSize: widget.fontSize + (heading ? 2 : 0),
          height: 1.45,
          fontWeight: heading ? FontWeight.bold : FontWeight.normal,
          color: const Color(0xff402d23),
        ),
        decoration: const InputDecoration.collapsed(hintText: 'Абзац'),
        onChanged: (text) {
          final wasEmpty = draft.isEmpty;
          if (text == original) {
            draft.remove(index);
          } else {
            draft[index] = text;
          }
          if (wasEmpty != draft.isEmpty) setState(() {});
        },
      ),
    );
  }
}
