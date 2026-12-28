import 'package:flutter/material.dart';

/// Ícones próprios das abas, tirados do mundo do app: a casa de onde se sai, o
/// percurso, a serra e quem corre.
enum Glyph { home, route, ridge, person }

class PaceGlyph extends StatelessWidget {
  final Glyph glyph;
  final double size;
  final Color color;

  /// Preenchido quando a aba está ativa.
  final bool solid;
  const PaceGlyph(this.glyph, {super.key, required this.color, this.size = 26, this.solid = false});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _GlyphPainter(glyph, color, solid));
}

class _GlyphPainter extends CustomPainter {
  final Glyph glyph;
  final Color color;
  final bool solid;
  _GlyphPainter(this.glyph, this.color, this.solid);

  @override
  void paint(Canvas g, Size s) {
    g.save();
    g.scale(s.width / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;
    switch (glyph) {
      case Glyph.home:
        final roof = Path()
          ..moveTo(3, 11.4)
          ..lineTo(12, 4)
          ..lineTo(21, 11.4);
        final walls = Path()
          ..moveTo(5.4, 9.6)
          ..lineTo(5.4, 18.4)
          ..quadraticBezierTo(5.4, 20, 7, 20)
          ..lineTo(17, 20)
          ..quadraticBezierTo(18.6, 20, 18.6, 18.4)
          ..lineTo(18.6, 9.6);
        final door = RRect.fromLTRBAndCorners(9.8, 13.6, 14.2, 20, topLeft: const Radius.circular(1.2), topRight: const Radius.circular(1.2));
        if (solid) {
          final body = Path.from(walls)
            ..lineTo(12, 4.2)
            ..close();
          g.drawPath(Path.combine(PathOperation.difference, body, Path()..addRRect(door)), fill);
          g.drawPath(roof, line..strokeWidth = 2.3);
        } else {
          g.drawPath(walls, line);
          g.drawPath(roof, line);
          g.drawLine(const Offset(12, 20), const Offset(12, 15.4), line);
        }
      case Glyph.route:
        g.drawPath(
          Path()
            ..moveTo(6, 18.2)
            ..lineTo(14.2, 18.2)
            ..cubicTo(18.6, 18.2, 18.6, 12, 14.2, 12)
            ..lineTo(9.8, 12)
            ..cubicTo(5.4, 12, 5.4, 5.8, 9.8, 5.8)
            ..lineTo(18, 5.8),
          line..strokeWidth = solid ? 2.8 : 1.9,
        );
        g.drawCircle(const Offset(5.2, 18.2), solid ? 3.2 : 2.5, fill);
        g.drawCircle(const Offset(18.8, 5.8), solid ? 3.2 : 2.5, fill);
      case Glyph.ridge:
        final p = Path()
          ..moveTo(2.4, 18.6)
          ..lineTo(9.2, 7.4)
          ..lineTo(12.6, 12.6)
          ..lineTo(15, 9.4)
          ..lineTo(21.6, 18.6)
          ..close();
        if (solid) g.drawPath(p, fill);
        g.drawPath(p, line);
      case Glyph.person:
        final body = Path()
          ..moveTo(4.2, 20)
          ..cubicTo(4.2, 15.6, 7.6, 13.4, 12, 13.4)
          ..cubicTo(16.4, 13.4, 19.8, 15.6, 19.8, 20)
          ..close();
        if (solid) {
          g.drawCircle(const Offset(12, 7.4), 4.4, fill);
          g.drawPath(body, fill);
          g.drawPath(body, line);
        } else {
          g.drawCircle(const Offset(12, 7.4), 3.7, line);
          g.drawPath(body, line);
        }
    }
    g.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter o) => o.glyph != glyph || o.color != color || o.solid != solid;
}
