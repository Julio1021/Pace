import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'noise.dart';
import 'sky.dart';
import 'world_paint.dart';

/// Pista de atletismo vista da arquibancada (câmera alta), em perspectiva.
///
/// Uma volta vai de 0 a 1 no sentido das corridas de pista (anti-horário),
/// começando na linha de chegada, à direita.
class Track {
  /// Raio interno e externo das curvas e meia extensão da reta, em metros.
  static const rIn = 31.0, rOut = 47.0, straight = 42.2;

  /// Largura da tela, topo (reta oposta) e base (reta principal) da pista.
  final double width, top, bottom;

  late final double _zc, _k, _y0, _k2;
  static const _rm = (rIn + rOut) / 2;
  static const _len = 4 * straight + 2 * math.pi * _rm;

  Track({required this.width, required this.top, required this.bottom, double margin = 0.026}) {
    const ratio = 1.5; // quanto a reta principal está mais perto da câmera
    _zc = rOut * (ratio + 1) / (ratio - 1);
    _k = (bottom - top) / (1 / (_zc - rOut) - 1 / (_zc + rOut));
    _y0 = bottom - _k / (_zc - rOut);
    var m = 0.0;
    for (var i = 0; i < 400; i++) {
      final (u, z) = _at(i / 400, rOut);
      m = math.max(m, u / z);
    }
    _k2 = width * (0.5 - margin) / m;
  }

  Offset _project(double u, double z) => Offset(width / 2 + _k2 * u / z, _y0 + _k / z);

  /// Ponto do chão na fração [f] da volta e no raio [r].
  (double, double) _at(double f, double r) {
    var s = (f - f.floorToDouble()) * _len;
    const q = math.pi * _rm / 2, a = straight;
    if (s < q) {
      final t = s / _rm;
      return (a + r * math.cos(t), _zc + r * math.sin(t));
    }
    s -= q;
    if (s < 2 * a) return (a - s, _zc + r);
    s -= 2 * a;
    if (s < 2 * q) {
      final t = math.pi / 2 + s / _rm;
      return (-a + r * math.cos(t), _zc + r * math.sin(t));
    }
    s -= 2 * q;
    if (s < 2 * a) return (-a + s, _zc - r);
    s -= 2 * a;
    final t = -math.pi / 2 + s / _rm;
    return (a + r * math.cos(t), _zc + r * math.sin(t));
  }

  Offset point(double f, double r) {
    final (u, z) = _at(f, r);
    return _project(u, z);
  }

  /// Tamanho aparente (1 no meio do campo; maior perto da câmera).
  double scaleAt(double f, double r) => _zc / _at(f, r).$2;

  /// Para onde corre quem está em [f], de −1 (esquerda) a 1 (direita).
  double facing(double f) {
    final d = point(f + 0.004, _rm) - point(f - 0.004, _rm);
    final n = d.distance;
    return n == 0 ? 1 : d.dx / n;
  }

  /// Faixa entre as frações [a] e [b] e os raios [r0] e [r1].
  Path band(double a, double b, double r0, double r1) {
    final n = math.max(2, ((b - a) * 180).ceil());
    final end = math.min(b, a + 0.99999);
    final p = Path();
    for (var i = 0; i <= n; i++) {
      final q = point(a + (end - a) * i / n, r0);
      i == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
    }
    for (var i = n; i >= 0; i--) {
      final q = point(a + (end - a) * i / n, r1);
      p.lineTo(q.dx, q.dy);
    }
    return p..close();
  }

  Path ring(double r) {
    final p = Path();
    for (var i = 0; i < 200; i++) {
      final q = point(i / 200, r);
      i == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
    }
    return p..close();
  }

  static double lane(double k) => rIn + (rOut - rIn) * k;

  /// Pista vazia: gramado do meio com faixas de corte, piso e raias.
  void paintBase(Canvas g, SkyLook l) {
    final n = l.night;
    final all = Rect.fromLTRB(0, top - 40, width, bottom + 60);
    final outer = ring(rOut);
    g.drawPath(ring(rOut + 2.4).shift(const Offset(0, 7)), Paint()..color = const Color(0xFF041E16).withValues(alpha: 0.16 + 0.2 * n));
    g.drawPath(ring(rOut + 1.7), Paint()..color = mixC(l.grass, Colors.white, 0.16 - 0.08 * n));
    g.drawPath(outer, Paint()..color = mixC(const Color(0xFFCFE9DD), mixC(l.grass, const Color(0xFF0B3A30), 0.4), 0.18 + 0.62 * n));

    final field = ring(rIn);
    g.save();
    g.clipPath(field);
    g.drawRect(all, Paint()..color = l.grass);
    for (var i = -6; i < 6; i += 2) {
      final a = _project(i * 12.5, _zc - rIn - 2), b = _project((i + 1) * 12.5, _zc - rIn - 2);
      final c = _project((i + 1) * 12.5, _zc + rIn + 2), d = _project(i * 12.5, _zc + rIn + 2);
      g.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..lineTo(c.dx, c.dy)
          ..lineTo(d.dx, d.dy)
          ..close(),
        Paint()..color = l.grass2,
      );
    }
    g.drawRect(
      all,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, top),
          Offset(0, bottom),
          [l.mist.withValues(alpha: 0.20), l.mist.withValues(alpha: 0), const Color(0x1A001E14)],
          const [0, 0.5, 1],
        ),
    );
    if (l.lights > 0.2) {
      final c = _project(0, _zc);
      g.drawRect(
        all,
        Paint()
          ..shader = ui.Gradient.radial(c, width * 0.5, [const Color(0xFFD6FFE8).withValues(alpha: 0.28 * l.lights), const Color(0x00D6FFE8)]),
      );
    }
    g.restore();
  }

  /// Raias e linha de chegada (por cima do trecho percorrido).
  void paintLines(Canvas g) {
    for (var i = 0; i <= 5; i++) {
      final edge = i == 0 || i == 5;
      g.drawPath(
        ring(lane(i / 5)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = edge ? 1.7 : 0.9
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.white.withValues(alpha: edge ? 0.96 : 0.5),
      );
    }
    for (var r = 0; r < 10; r++) {
      for (var k = 0; k < 3; k++) {
        final f = 1 - 0.007 + k * 0.0046;
        g.drawPath(band(f, f + 0.0046, lane(r / 10), lane((r + 1) / 10)), Paint()..color = (r + k).isOdd ? Colors.white : PaceColors.ink);
      }
    }
  }

  /// Trecho já percorrido; a partir de 1 volta, o excedente vira ouro na raia 1.
  void paintProgress(Canvas g, double p, SkyLook l) {
    if (p <= 0) return;
    final n = l.night;
    g.drawPath(
      band(0, math.min(1, p), rIn, rOut),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, top),
          Offset(0, bottom),
          [mixC(const Color(0xFF0E9F73), const Color(0xFF0B7E5E), 0.4 * n), mixC(const Color(0xFF1CC794), const Color(0xFF12B886), 0.4 * n)],
        ),
    );
    if (p > 1) {
      g.drawPath(band(0, math.min(1, p - 1), rIn, lane(0.4)), Paint()..color = PaceColors.gold);
    }
  }

  /// Bandeirinha fincada na borda, na fração [f].
  void paintFlag(Canvas g, double f) {
    final q = point(f, rOut + 3.2);
    final s = scaleAt(f, rOut) * width / 360;
    g.drawLine(
      q,
      q - Offset(0, 20 * s),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 1.5 * s
        ..strokeCap = StrokeCap.round,
    );
    g.drawPath(
      Path()
        ..moveTo(q.dx, q.dy - 20 * s)
        ..lineTo(q.dx + 11 * s, q.dy - 15.5 * s)
        ..lineTo(q.dx, q.dy - 11 * s)
        ..close(),
      Paint()..color = Colors.white,
    );
  }

  /// Texto pintado no gramado do meio, deitado como as marcas de um campo.
  /// O número fica na metade de cima, para o Guará não passar na frente.
  void paintInfield(Canvas g, String big, String small, {double textScale = 1}) {
    final k = width / 360;
    final num = TextPainter(
      text: TextSpan(text: big, style: numStyle(70 * k, color: Colors.white, height: 1)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final cap = TextPainter(
      text: TextSpan(text: small, style: TextStyle(fontFamily: kTextFont, fontWeight: FontWeight.w600, fontSize: 18 * k * math.min(textScale, 1.15), color: Colors.white, height: 1)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final gap = small.isEmpty ? 0.0 : 8 * k;
    final w = num.width + gap + cap.width;
    final h = num.height;

    // Quadrilátero de destino: mais estreito em cima, mais largo embaixo.
    final yT = _project(0, _zc + rIn * 0.99).dy, yB = yT + h * 0.98;
    final wT = w / 2 * 0.965, wB = w / 2 * 1.075;
    final q = wT / wB - 1;
    final cx = width / 2;
    final m = Matrix4.identity()
      ..setEntry(0, 0, wT)
      ..setEntry(0, 1, cx * q)
      ..setEntry(0, 3, cx)
      ..setEntry(1, 1, yB * (1 + q) - yT)
      ..setEntry(1, 3, yT)
      ..setEntry(3, 1, q)
      ..setEntry(3, 3, 1);
    g.save();
    g.transform(m.storage);
    g.scale(2 / w, 1 / h);
    g.translate(-w / 2, 0);
    num.paint(g, Offset.zero);
    final base = num.computeDistanceToActualBaseline(TextBaseline.alphabetic) - cap.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    cap.paint(g, Offset(num.width + gap, base));
    g.restore();
    num.dispose();
    cap.dispose();
  }
}

/// Curva de quem larga, embala e chega diminuindo.
double runEase(double t) => lerpD(smooth(0, 1, t), Curves.easeOutCubic.transform(t.clamp(0.0, 1.0)), 0.45);
