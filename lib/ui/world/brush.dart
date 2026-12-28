import 'package:flutter/material.dart';

import 'sky.dart';

/// Pincel do que é desenhado na trilha: toda cor passa pela luz da hora (dia,
/// pôr do sol, noite).
class Brush {
  final Canvas g;
  final SkyLook l;
  Brush(this.g, this.l);

  final _fill = Paint();

  /// [c] sob a luz de agora.
  Color t(Color c) {
    final k = l.light;
    return Color.from(alpha: c.a, red: c.r * k.r, green: c.g * k.g, blue: c.b * k.b);
  }

  void rect(double x, double y, double w, double h, Color c) => g.drawRect(Rect.fromLTWH(x, y, w, h), _fill..color = c);
  void oval(double x, double y, double w, double h, Color c) => g.drawOval(Rect.fromCenter(center: Offset(x, y), width: w, height: h), _fill..color = c);

  /// Sombra no chão.
  void shade(double x, double y, double w, double h, double a) => oval(x + w / 2, y, w, h, const Color(0xFF061816).withValues(alpha: a));

  /// Texto centrado em ([x], [y]).
  void text(String s, double x, double y, TextStyle style) {
    final tp = TextPainter(text: TextSpan(text: s, style: style.copyWith(height: 1)), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    tp.paint(g, Offset(x - tp.width / 2, y - tp.height / 2));
    tp.dispose();
  }
}
