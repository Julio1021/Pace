import 'package:flutter/material.dart';

/// Ícones próprios das abas, tirados do mundo do app: a pista, o percurso,
/// a serra e quem corre.
enum Glyph { track, route, ridge, person }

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
