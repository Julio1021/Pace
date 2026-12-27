import 'package:flutter/material.dart';

/// Ícones próprios das abas, tirados do mundo do app: a pista, o percurso,
/// a serra e o número de peito.
enum Glyph { track, route, ridge, bib }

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
    RRect rr(double l, double t, double r, double b, double q) => RRect.fromLTRBR(l, t, r, b, Radius.circular(q));
    switch (glyph) {
      case Glyph.track:
        final outer = rr(2, 5.6, 22, 18.4, 6.4), inner = rr(6.4, 9.8, 17.6, 14.2, 2.2);
        if (solid) {
          g.drawDRRect(outer, inner, fill);
        } else {
          g.drawRRect(rr(2.6, 6.2, 21.4, 17.8, 5.8), line);
          g.drawRRect(rr(7, 10.3, 17, 13.7, 1.7), line..strokeWidth = 1.6);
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
      case Glyph.bib:
        final o = rr(3.2, 4.6, 20.8, 19.4, 2.6);
        if (solid) {
          g.drawRRect(o, fill);
          final cut = Paint()
            ..color = Colors.white
            ..strokeWidth = 2.1
            ..strokeCap = StrokeCap.round;
          g.drawLine(const Offset(8, 13.4), const Offset(16, 13.4), cut);
          g.drawCircle(const Offset(6.6, 7.9), 0.95, cut);
          g.drawCircle(const Offset(17.4, 7.9), 0.95, cut);
        } else {
          g.drawRRect(o, line);
          g.drawLine(const Offset(8.2, 13.6), const Offset(15.8, 13.6), line);
          g.drawCircle(const Offset(6.9, 8.2), 0.9, fill);
          g.drawCircle(const Offset(17.1, 8.2), 0.9, fill);
        }
    }
    g.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter o) => o.glyph != glyph || o.color != color || o.solid != solid;
}
