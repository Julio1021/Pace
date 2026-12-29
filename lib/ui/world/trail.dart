import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'birds.dart';
import 'brush.dart';
import 'noise.dart';
import 'scenery.dart';
import 'sky.dart';

/// Serra e mata ao longe, com o horizonte em [yH]: para cenas sem a trilha.
void paintRange(Canvas g, Size s, double yH, SkyInfo sky) {
  final k = s.width / 360;
  paintPlace(g, sky, 'fundo', Rect.fromLTWH(-150 * k, yH - 160 * k, 750 * k, 172.5 * k));
}

/// Vitória-régia na água de perto: o centro e a largura, em pontos, e o que ela é.
enum PadKind {
  group(Rect.fromLTRB(3, 38, 538, 168)),
  flower(Rect.fromLTRB(537, 58, 703, 145)),
  leaf(Rect.fromLTRB(721, 58, 880, 143));

  /// Onde está na imagem (regias_*.webp).
  final Rect part;
  const PadKind(this.part);
}

typedef Pad = ({PadKind kind, double x, double y, double w, bool flip});

/// A trilha do lago vista de lado: placa da entrada, ipês, capivaras, a pontinha
/// do riacho, as palmeiras da chegada e o mirante. É uma pintura em três faixas
/// (serra, campo e trilha) que andam em ritmos diferentes.
///
/// Unidades de desenho: 360 cabem na largura de um celular. A borda de trás da
/// trilha fica em y = 0, com o alto negativo.
abstract final class Trail {
  /// Onde ficam o pórtico de chegada e os lugares que as telas mostram (ponto da
  /// trilha na borda esquerda, com cerca de 225 unidades à vista).
  static const arch = 1812.0;
  static const home = 0.0, flowers = 210.0, ipe = 500.0, bench = 700.0, capybaras = 880.0, bridge = 1125.0, ipe2 = 1310.0, palms = 1490.0, lookout = 1950.0;
  static const spots = [64.0, flowers, ipe, bench, capybaras, bridge, ipe2, palms, lookout];

  /// Borda da frente da trilha, linha dos pés de quem corre, linha d'água e a
  /// fila das vitórias-régias (os quilômetros).
  static const walk = 36.0, feet = 25.0, shore = 46.0, lane = 63.0;

  // Medidas das imagens, em unidades (tool/cenarios/cenas.py).
  static const _piece = 500.0, _pieces = 5, _bleed = 2 / 3.6;
  static const _far = Rect.fromLTWH(-24, -50 - 128 * 1.25, 600 * 1.25, 138 * 1.25), _farDrift = 0.10;
  static const _field = Rect.fromLTWH(0, -6 - 168, 1360, 182), _fieldDrift = 0.45;

  /// Trechos da trilha à vista.
  static Iterable<int> _seen(double cam, double w) sync* {
    for (var i = math.max(0, (cam / _piece).floor()); i < _pieces && i * _piece < cam + w; i++) {
      yield i;
    }
  }

  /// Imagens do trecho entre [cam] e [cam] + [w].
  static List<String> places(double cam, double w) => ['fundo', 'campo', for (final i in _seen(cam, w)) ...['trilha$i', 'frente$i']];

  /// Serra e campo.
  static void paintBack(Canvas g, SkyInfo sky, double cam) {
    paintPlace(g, sky, 'fundo', _far.translate(-cam * _farDrift, 0));
    paintPlace(g, sky, 'campo', _field.translate(-cam * _fieldDrift, 0));
  }

  /// A trilha com o que está à beira dela, e a margem do lago.
  static void paintNear(Canvas g, SkyInfo sky, double cam, double w) {
    for (final i in _seen(cam, w)) {
      paintPlace(g, sky, 'trilha$i', Rect.fromLTWH(i * _piece - _bleed - cam, -200, _piece + 2 * _bleed, 276));
    }
  }

  /// Taboas e capim da margem, na frente de quem corre.
  static void paintFront(Canvas g, SkyInfo sky, double cam, double w) {
    for (final i in _seen(cam, w)) {
      paintPlace(g, sky, 'frente$i', Rect.fromLTWH(i * _piece - _bleed - cam, -20, _piece + 2 * _bleed, 96));
    }
  }

  /// Vitórias-régias perto de quem olha, na água que aparece atrás do vidro
  /// translúcido. Balançam de leve com o lago.
  static void paintPads(Canvas g, SkyInfo sky, List<Pad> pads, double t) {
    for (final (i, a) in pads.indexed) {
      final h = a.w * a.kind.part.height / a.kind.part.width;
      g.save();
      g.translate(a.x + 1.3 * math.sin(t * 0.33 + i * 2.1), a.y + 0.8 * math.sin(t * 0.72 + i * 1.7));
      if (a.flip) g.scale(-1, 1);
      paintPlace(g, sky, 'regias', Rect.fromCenter(center: Offset.zero, width: a.w, height: h), part: a.kind.part);
      g.restore();
    }
  }

  static const _yellow = [Color(0xFFF2B21B), Color(0xFFFFD54D)], _pink = [Color(0xFFE06FA6), Color(0xFFF7A8CB)];

  /// Ipês da beira da trilha (posição e cor): deles caem as pétalas.
  static const _ipes = [(621.0, 3, _yellow), (837.0, 9, _pink), (1416.0, 40, _yellow), (2064.0, 77, _pink)];

  /// Moitas de flor por onde passeiam as borboletas.
  static const _blooms = [(286.0, -46.0), (372.0, -58.0), (548.0, -52.0), (1392.0, -40.0), (1700.0, -44.0), (1986.0, -48.0), (2196.0, -52.0)];

  /// O que se mexe por ali: pétalas caindo e borboletas.
  static void paintLife(Brush k, double cam, double w, double t) {
    bool seen(double a, double b) => b > cam - 4 && a < cam + w + 4;
    for (final (x, seed, pal) in _ipes) {
      if (!seen(x - 80, x + 80)) continue;
      for (var i = 0; i < 9; i++) {
        final u = (t / (6 + 3 * hash01(seed + i)) + hash01(seed + i + 30)) % 1;
        final px = x + (hash01(seed + i * 3) - 0.5) * 104 + 9 * math.sin(t * 1.2 + i * 2) + 14 * u;
        final py = lerpD(-116, 30 * hash01(seed + i + 50), u);
        k.oval(px, py, 1.4 + 2.0 * math.sin(t * 3.4 + i).abs(), 1.9, k.t(pal[i % 2]).withValues(alpha: math.min(1.0, math.min(u * 9, (1 - u) * 5))));
      }
    }
    for (final (i, (x, y)) in _blooms.indexed) {
      if (seen(x - 40, x + 40)) paintButterfly(k.g, Offset(x, y), 1, t, i * 3 + 1, k.l);
      if (i.isEven && seen(x - 40, x + 40)) paintButterfly(k.g, Offset(x + 26, y - 14), 1, t * 0.9 + 4, i * 3 + 2, k.l);
    }
  }

  /// Tubo inflado: a luz corre numa linha em [at] (0 a 1 na direção [dir]) e cai
  /// para os lados.
  static void _tube(Brush k, RRect r, Color dark, Color shine, Offset dir, double at) {
    final a = r.outerRect.topLeft, size = Offset(r.width * dir.dx, r.height * dir.dy);
    k.g.drawRRect(r, Paint()..shader = ui.Gradient.linear(a + size * at, a + size, [k.t(shine), k.t(dark)], null, TileMode.mirror));
  }

  /// Pórtico inflável com o quadriculado e o nome.
  static void paintArch(Brush k, double x, String label) {
    const dark = Color(0xFF07694D), shine = Color(0xFF35C89B);
    for (final d in const [-1.0, 1.0]) {
      final q = x + d * 62;
      k.shade(q - 18, 24, 36, 7, 0.34);
      final col = RRect.fromRectAndRadius(Rect.fromLTWH(q - 8, -104, 16, 131), const Radius.circular(7));
      _tube(k, col, dark, shine, const Offset(1, 0), 0.32);
      for (final y in const [-70.0, -36.0, -2.0]) {
        k.rect(q - 8, y, 16, 1.2, const Color(0x33021A12));
      }
    }
    final band = RRect.fromRectAndRadius(Rect.fromLTWH(x - 76, -128, 152, 36), const Radius.circular(9));
    _tube(k, band, dark, shine, const Offset(0, 1), 0.10);
    k.g.save();
    k.g.clipRRect(band);
    for (var i = 0; i < 26; i++) {
      for (var r = 0; r < 2; r++) {
        k.rect(x - 76 + i * 6, -104 + r * 6, 6, 6, k.t((i + r).isOdd ? Colors.white : PaceColors.ink));
      }
    }
    k.g.restore();
    k.text(label, x + 1, -112.5, wideStyle(17, color: Colors.white).copyWith(letterSpacing: 2));
  }
}

/// Quadriculado de chegada, em [cols] × [rows] casas de lado [q].
void paintChecker(Canvas g, Offset at, double q, int cols, int rows) {
  for (var i = 0; i < cols; i++) {
    for (var r = 0; r < rows; r++) {
      g.drawRect(Rect.fromLTWH(at.dx + i * q, at.dy + r * q, q, q), Paint()..color = (i + r).isOdd ? Colors.white : PaceColors.ink);
    }
  }
}
