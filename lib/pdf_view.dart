import 'dart:typed_data';

import 'package:flutter/widgets.dart';

String cleanPdfText(String value) => value
    .replaceAll(RegExp(r'[\u0000\u00ad]'), '')
    .replaceAllMapped(
      RegExp(r'([а-яёА-ЯЁa-zA-Z])-[ \t]*\r?\n[ \t]*([а-яёa-z])'),
      (m) => '${m[1]}${m[2]}',
    )
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

bool hasReadableText(String value) =>
    RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(value);

/// Displays the original PDF page and requests a sharper image on zoom.
/// (Отображает исходный лист PDF и запрашивает более чёткое изображение при увеличении.)
class PdfView extends StatefulWidget {
  final Uint8List image;
  final Future<Uint8List?> Function() render;
  final ValueChanged<bool> onZoom;
  const PdfView({
    super.key,
    required this.image,
    required this.render,
    required this.onZoom,
  });
  @override
  State<PdfView> createState() => _PdfViewState();
}

/// Controls zoom and tells the reader when swipes should pan instead of turning pages.
/// (Управляет масштабом и сообщает читалке, когда свайп должен двигать лист вместо перелистывания.)
class _PdfViewState extends State<PdfView> {
  final transform = TransformationController();
  Offset target = Offset.zero;
  Uint8List? detail;
  bool loading = false, zoomed = false;

  @override
  void dispose() {
    if (detail != null) MemoryImage(detail!).evict();
    transform.dispose();
    super.dispose();
  }

  void update() {
    final active = transform.value.getMaxScaleOnAxis() > 1.01;
    if (active == zoomed) return;
    zoomed = active;
    widget.onZoom(active);
    if (!active && detail != null) {
      final old = detail!;
      setState(() => detail = null);
      MemoryImage(old).evict();
    }
  }

  Future<void> sharpen() async {
    update();
    if (!zoomed || loading || detail != null) return;
    loading = true;
    try {
      final bytes = await widget.render();
      if (mounted && zoomed && bytes != null) setState(() => detail = bytes);
    } on Exception {
      // Keep the normal resolution if the larger render failed.
    } finally {
      loading = false;
    }
  }

  void toggle() {
    transform.value = zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..setEntry(0, 0, 2.5)
            ..setEntry(1, 1, 2.5)
            ..setEntry(0, 3, -1.5 * target.dx)
            ..setEntry(1, 3, -1.5 * target.dy));
    sharpen();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTapDown: (d) => target = d.localPosition,
    onDoubleTap: toggle,
    child: InteractiveViewer(
      transformationController: transform,
      minScale: 1,
      maxScale: 5,
      onInteractionUpdate: (_) => update(),
      onInteractionEnd: (_) => sharpen(),
      child: Image.memory(
        detail ?? widget.image,
        fit: BoxFit.contain,
        gaplessPlayback: true,
      ),
    ),
  );
}
