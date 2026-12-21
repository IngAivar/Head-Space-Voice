import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Draws the outgoing sheet over the next page on an edge tap.
/// (Показывает уходящий лист поверх новой страницы при касании края.)
class PageTurn extends StatelessWidget {
  final Animation<double> animation;
  final bool forward;
  final Widget child;
  const PageTurn({
    super.key,
    required this.animation,
    required this.forward,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: RepaintBoundary(child: child),
    builder: (context, sheet) {
      final t = Curves.easeInOut.transform(animation.value);
      return CustomPaint(
        foregroundPainter: _Fold(t, forward),
        child: ClipPath(clipper: _PaperClip(t, forward), child: sheet),
      );
    },
  );
}

// The leading edge bows most in the middle of the turn and straightens at rest.
Path _edge(Size size, double t) {
  final x = size.width * (1 - t);
  final curl = math.sin(t * math.pi) * size.width;
  return Path()
    ..moveTo(x + curl * .045, 0)
    ..quadraticBezierTo(
      x + curl * .09,
      size.height * .48,
      x - curl * .09,
      size.height,
    );
}

/// Clips the outgoing page along the fold.
/// (Ограничивает видимую часть старой страницы по линии сгиба.)
class _PaperClip extends CustomClipper<Path> {
  final double t;
  final bool forward;
  _PaperClip(this.t, this.forward);
  @override
  Path getClip(Size size) {
    final path = _edge(size, t)
      ..lineTo(0, size.height)
      ..lineTo(0, 0)
      ..close();
    if (forward) return path;
    return path.transform(
      (Matrix4.identity()
            ..setEntry(0, 0, -1)
            ..setEntry(0, 3, size.width))
          .storage,
    );
  }

  @override
  bool shouldReclip(_PaperClip old) => old.t != t || old.forward != forward;
}

/// Paints shadows and highlights along the clipping curve.
/// (Рисует тень и блик вдоль той же кривой, по которой обрезан лист.)
class _Fold extends CustomPainter {
  final double t;
  final bool forward;
  _Fold(this.t, this.forward);
  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (!forward) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final curl = math.sin(t * math.pi);
    final width = math.min(66.0, size.width * .18) * curl;
    final edge = _edge(size, t);
    final paper = edge.shift(const Offset(0, 0))
      ..lineTo(0, size.height)
      ..lineTo(0, 0)
      ..close();
    canvas.drawPath(
      edge.shift(Offset(width * .18, 0)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * .6
        ..color = const Color(0x66412a1d)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * .28),
    );
    canvas.clipPath(paper);
    for (final (factor, color) in const [
      (1.9, Color(0x3071472b)),
      (1.55, Color(0xffdfc5a5)),
      (1.22, Color(0xfff4e3ca)),
      (.84, Color(0xfffff8e9)),
      (.34, Color(0xffead5b9)),
      (.10, Color(0xffcdaa82)),
    ]) {
      canvas.drawPath(
        edge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * factor
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * .075),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Fold old) => old.t != t || old.forward != forward;
}
