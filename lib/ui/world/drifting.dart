import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'noise.dart';
import 'sky.dart';
import 'world_paint.dart';

/// O que flutua na frente de alguns lugares: as pétalas das cerejeiras e as borboletas da
/// mata e do lavandário.
enum Drift { none, petals, morpho, butterflies }

/// Desenha [kind] entre [top] e [bottom]. Borboletas dormem à noite e se escondem da
/// chuva; as pétalas caem mais depressa com vento.
class DriftPainter extends CustomPainter {
  final Drift kind;
  final SkyInfo sky;
  final double top, bottom;
  final ValueListenable<double> sec;
  DriftPainter(this.kind, this.sky, this.top, this.bottom, this.sec) : super(repaint: sec);

  @override
  bool shouldRepaint(DriftPainter o) => o.kind != kind || o.sky != sky || o.top != top || o.bottom != bottom;

  @override
  void paint(Canvas g, Size s) {
    switch (kind) {
      case Drift.none:
        break;
      case Drift.petals:
        _petals(g, s, sec.value);
      case Drift.morpho:
        if (_awake) _wings(g, s, sec.value, 2, 14.5, const [_blue]);
      case Drift.butterflies:
        if (_awake) _wings(g, s, sec.value, 6, 7.6, const [_yellow, _white, _orange]);
    }
  }

  bool get _awake => sky.look.night < 0.45 && sky.rain == 0;

  Color _lit(Color c, [double alpha = 1]) {
    final l = sky.look.light;
    return Color.from(alpha: alpha, red: c.r * l.r, green: c.g * l.g, blue: c.b * l.b);
  }

  static final _paint = Paint();

  // Uma pétala deitada, com a ponta em coração, de 1 de comprimento.
  static final _petal = Path()
    ..moveTo(-0.5, 0)
    ..cubicTo(-0.36, -0.42, 0.18, -0.46, 0.44, -0.20)
    ..quadraticBezierTo(0.34, -0.06, 0.36, 0)
    ..quadraticBezierTo(0.34, 0.06, 0.44, 0.20)
    ..cubicTo(0.18, 0.46, -0.36, 0.42, -0.5, 0)
    ..close();

  void _petals(Canvas g, Size s, double t) {
    final u = s.width / 360, h = bottom - top, wind = sky.wind;
    for (var i = 0; i < 26; i++) {
      final near = hash01(i * 3 + 1), size = (2.7 + 3.4 * near) * u, fall = (15 + 17 * near) * u * (0.85 + 0.15 * wind);
      final k = ((t * fall / h) + hash01(i * 5 + 2)) % 1.0, turn = ((t * fall / h) + hash01(i * 5 + 2)).floor();
      // Caem mais dos lados, onde estão as copas.
      final from = hash01(i * 7 + turn * 13 + 3), side = i.isEven ? from * 0.44 : 1 - from * 0.44;
      final beat = 0.9 + 0.7 * hash01(i + 40), sway = math.sin(t * beat + i * 2.1);
      final x = side * s.width + (sway * 11 + 10 * wind * k * (1 + 0.5 * math.sin(t * 0.21))) * u, y = top + k * h + 3 * u * math.cos(t * beat * 2 + i);
      final flip = math.sin(t * (1.5 + near) + i * 1.7), show = smooth(0, 0.08, k) * (1 - smooth(0.80, 1.0, k));
      g.save();
      g.translate(x, y);
      g.rotate(sway * 0.7 + i * 1.3 + t * 0.12);
      g.scale(size, size * (0.22 + 0.78 * flip.abs()));
      // O avesso é mais claro.
      g.drawPath(_petal, _paint..color = _lit(flip > 0 ? const Color(0xFFF7A9C4) : const Color(0xFFFFDCE6), 0.94 * show));
      g.restore();
    }
  }

  static const _blue = (Color(0xFF1C78E6), Color(0xFF7CD8FF), Color(0xFF10131C));
  static const _yellow = (Color(0xFFF7CE3A), Color(0xFFFFEE9C), Color(0xFF7A5B12));
  static const _white = (Color(0xFFF1F0E8), Color(0xFFFFFFFF), Color(0xFF6C6A62));
  static const _orange = (Color(0xFFF08A2C), Color(0xFFFFC071), Color(0xFF3A2114));

  // Asa da frente e a de trás, abertas, com o corpo em x = 0 e a cabeça para cima.
  static final _fore = Path()
    ..moveTo(0.04, -0.10)
    ..cubicTo(0.24, -0.72, 0.78, -0.86, 0.98, -0.72)
    ..cubicTo(1.04, -0.42, 0.72, -0.02, 0.05, 0.06)
    ..close();
  static final _hind = Path()
    ..moveTo(0.04, 0.02)
    ..cubicTo(0.44, -0.06, 0.82, 0.10, 0.80, 0.40)
    ..cubicTo(0.72, 0.76, 0.28, 0.80, 0.05, 0.22)
    ..close();

  /// Um passeio sem rumo, que volta ao começo: soma de voltas de tamanhos diferentes.
  Offset _stroll(int i, double t, Size s) {
    final h = bottom - top, a = hash01(i * 11 + 5) * 6.28, w = 0.10 + 0.05 * hash01(i + 21);
    final x = 0.5 + 0.44 * math.sin(t * w + a) + 0.12 * math.sin(t * w * 2.7 + a * 2) + 0.03 * math.sin(t * 1.3 + i);
    final y = 0.5 + 0.34 * math.sin(t * w * 1.7 + a * 3) + 0.12 * math.sin(t * w * 4.1 + a) + 0.035 * math.sin(t * 2.6 + i * 2);
    return Offset(x * s.width, top + y * h);
  }

  void _wings(Canvas g, Size s, double t, int count, double size, List<(Color, Color, Color)> looks) {
    final u = s.width / 360;
    for (var i = 0; i < count; i++) {
      final (base, bright, dark) = looks[i % looks.length];
      final at = _stroll(i, t, s), next = _stroll(i, t + 0.25, s), d = next - at;
      // Bate as asas em rajadas e plana entre elas.
      final glide = smooth(0.55, 0.9, math.sin(t * 0.8 + i * 2.6)), beat = t * (kind == Drift.morpho ? 26 : 34) + i * 1.9;
      final open = 0.18 + 0.82 * (0.5 + 0.5 * math.sin(beat)) * (1 - glide) + 0.74 * glide;
      final bob = math.sin(beat) * 1.3 * (1 - glide) * u, r = size * u * (0.86 + 0.28 * hash01(i + 60));
      g.save();
      g.translate(at.dx, at.dy + bob);
      // Vista de cima e um pouco de lado, inclinada para onde vai.
      g.rotate((d.dx / (d.distance + 0.01)) * 0.75);
      g.scale(r * 0.62, r * 0.62 * 0.82);
      for (final side in const [-1.0, 1.0]) {
        g.save();
        g.scale(side * (0.12 + 0.88 * open), 1);
        for (final (w, k) in [(_hind, 0.86), (_fore, 1.0)]) {
          g.drawPath(w, _paint..color = _lit(dark));
          g.save();
          g.translate(0.03, -0.03);
          g.scale(0.86 * k + 0.02, 0.84 * k + 0.02);
          g.drawPath(
            w,
            Paint()..shader = ui.Gradient.radial(const Offset(0.30, -0.15), 0.9, [_lit(mixC(base, bright, 0.25 + 0.75 * open)), _lit(base)]),
          );
          g.restore();
        }
        g.restore();
      }
      g.drawOval(Rect.fromCenter(center: const Offset(0, -0.02), width: 0.13, height: 0.62), _paint..color = _lit(dark));
      g.restore();
    }
  }
}
