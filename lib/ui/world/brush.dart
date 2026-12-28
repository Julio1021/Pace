import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'noise.dart';
import 'sky.dart';
import 'world_paint.dart';

/// Pincel do bairro: toda cor passa pela luz da hora (dia, pôr do sol, noite),
/// e as peças distantes ganham a névoa do horizonte.
class Brush {
  final Canvas g;
  final SkyLook l;
  Brush(this.g, this.l);

  final _fill = Paint();
  final _line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Janelas e postes acesos?
  bool get lit => l.lights > 0.3;

  /// [c] sob a luz de agora; [far] mistura a névoa da distância.
  Color t(Color c, [double far = 0]) {
    final k = l.light;
    final m = Color.from(alpha: c.a, red: c.r * k.r, green: c.g * k.g, blue: c.b * k.b);
    return far > 0 ? mixC(m, mixC(l.mist, l.ridge, l.night * 0.6), far) : m;
  }

  Paint _f(Color c) => _fill
    ..shader = null
    ..color = c;

  Paint _s(Color c, double w, [StrokeCap cap = StrokeCap.round]) => _line
    ..shader = null
    ..strokeCap = cap
    ..color = c
    ..strokeWidth = w;

  void rect(double x, double y, double w, double h, Color c) => g.drawRect(Rect.fromLTWH(x, y, w, h), _f(c));

  void rr(double x, double y, double w, double h, double r, Color c) =>
      g.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)), _f(c));

  void poly(List<double> p, Color c) => g.drawPath(_poly(p), _f(c));

  static Path _poly(List<double> p) {
    final path = Path()..moveTo(p[0], p[1]);
    for (var i = 2; i < p.length; i += 2) {
      path.lineTo(p[i], p[i + 1]);
    }
    return path..close();
  }

  void path(Path p, Color c) => g.drawPath(p, _f(c));
  void stroke(Path p, double w, Color c, [StrokeCap cap = StrokeCap.round]) => g.drawPath(p, _s(c, w, cap));

  void oval(double x, double y, double w, double h, Color c) => g.drawOval(Rect.fromCenter(center: Offset(x, y), width: w, height: h), _f(c));
  void dot(double x, double y, double r, Color c) => g.drawCircle(Offset(x, y), r, _f(c));
  void line(double x0, double y0, double x1, double y1, double w, Color c) => g.drawLine(Offset(x0, y0), Offset(x1, y1), _s(c, w));

  /// Fio ou braço curvo: [d] é quanto o meio desce.
  void sag(double x0, double y0, double x1, double y1, double d, double w, Color c) => g.drawPath(
        Path()
          ..moveTo(x0, y0)
          ..quadraticBezierTo((x0 + x1) / 2, (y0 + y1) / 2 + 2 * d, x1, y1),
        _s(c, w),
      );

  /// Preenche com um degradê de cima para baixo.
  void fade(Path p, double y0, double y1, List<Color> c, [List<double>? stops]) => g.drawPath(
        p,
        Paint()..shader = ui.Gradient.linear(Offset(0, y0), Offset(0, y1), c, stops),
      );

  void fadeRect(double x, double y, double w, double h, Color a, Color b) => g.drawRect(
        Rect.fromLTWH(x, y, w, h),
        Paint()..shader = ui.Gradient.linear(Offset(0, y), Offset(0, y + h), [a, b]),
      );

  void glow(double x, double y, double r, Color c, double a) {
    if (a < 0.02) return;
    g.drawCircle(
      Offset(x, y),
      r,
      Paint()..shader = ui.Gradient.radial(Offset(x, y), r, [c.withValues(alpha: a), c.withValues(alpha: a * 0.38), c.withValues(alpha: 0)], const [0, 0.4, 1]),
    );
  }

  /// Sombra no chão.
  void shade(double x, double y, double w, double h, [double a = 0.14]) => oval(x + w / 2, y, w, h, const Color(0xFF061816).withValues(alpha: a));

  /// Copa em três tons: sombra embaixo, corpo e luz em cima.
  void crown(double x, double y, double r, num seed, Color dark, Color mid, Color light) {
    final n = r > 34 ? 10 : 7;
    final p = <(double, double, double)>[
      for (var i = 0; i < n; i++)
        () {
          final a = i / n * 2 * math.pi + hash01(seed + i) * 0.5;
          final d = r * (0.52 + 0.12 * hash01(seed + i + 20));
          return (x + math.cos(a) * d * 1.12, y + math.sin(a) * d * 0.86, r * (0.46 + 0.14 * hash01(seed + i + 40)));
        }(),
    ];
    for (final (a, b, q) in p) {
      dot(a, b + r * 0.10, q, dark);
    }
    dot(x, y + r * 0.1, r * 0.62, dark);
    for (final (a, b, q) in p) {
      dot(a - r * 0.05, b - r * 0.05, q * 0.90, mid);
    }
    dot(x, y, r * 0.6, mid);
    for (final (a, b, q) in p) {
      if (b < y + r * 0.12) dot(a - r * 0.14, b - r * 0.16, q * 0.52, light);
    }
    dot(x - r * 0.16, y - r * 0.2, r * 0.32, light);
  }

  /// Texto centrado em ([x], [y]), nas placas e fachadas.
  void text(String s, double x, double y, TextStyle style) {
    final tp = TextPainter(text: TextSpan(text: s, style: style.copyWith(height: 1)), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    tp.paint(g, Offset(x - tp.width / 2, y - tp.height / 2));
    tp.dispose();
  }
}
