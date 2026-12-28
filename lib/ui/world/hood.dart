import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'brush.dart';
import 'noise.dart';
import 'world_paint.dart';

/// O bairro do PACE visto de lado: a rua de casa, a padaria, a praça com o
/// coreto, o parque com o lago e a avenida da chegada, até o mirante.
///
/// Unidades de desenho: 360 cabem na largura de um celular. O chão (encontro
/// das fachadas com a calçada) fica em y = 0, com o alto negativo.
abstract final class Hood {
  /// Onde ficam o pórtico de chegada e os lugares que as telas mostram
  /// (ponto do bairro na borda esquerda, com cerca de 225 unidades à vista).
  static const arch = 1812.0;
  static const home = 0.0, bakery = 392.0, square = 560.0, lake = 900.0, bridge = 1180.0, palms = 1500.0, lookout = 1900.0;
  static const spots = [home, 236.0, bakery, square, 764.0, lake, bridge, palms, lookout];

  /// Altura da calçada; abaixo dela vem o meio-fio e o asfalto.
  static const walk = 36.0;

  /// Linha dos pés de quem corre na calçada.
  static const feet = 25.0;

  /// Altura da faixa central da rua.
  static const lane = 58.0;

  static const _white = Color(0xFFFFFFFF), _trim = Color(0xFFFBF3E4), _glass = Color(0xFF8FC3DB), _warm = Color(0xFFFFE3A0);
  static const _tile = Color(0xFFC75E40), _green = Color(0xFF2E9C7C), _wood = Color(0xFFB5784A);

  static const leaf = [Color(0xFF2C7F56), Color(0xFF43A06C), Color(0xFF74C08A)];
  static const deep = [Color(0xFF1F6A52), Color(0xFF2F8565), Color(0xFF58A885)];
  static const yellow = [Color(0xFFE59A12), Color(0xFFFFC62E), Color(0xFFFFE071)];
  static const pink = [Color(0xFFD65E90), Color(0xFFF28AB2), Color(0xFFFBC0D6)];

  /// Ipês do caminho (posição, tamanho e cor): deles caem as pétalas.
  static const _ipes = [(600.0, 1.0, 3, yellow), (826.0, 0.88, 9, pink), (1392.0, 1.02, 40, yellow), (2010.0, 1.12, 77, yellow)];

  // -------------------------------------------------------------------------
  // O trecho à vista
  // -------------------------------------------------------------------------

  /// Morro com casinhas e arvoredo ao longe: anda mais devagar que a câmera.
  static void paintBackdrop(Brush k, double cam, double w) {
    final l = k.l, g = k.g;
    final night = l.night > 0.6;
    final x0 = cam * 0.35;
    double top(double x) => -24 - 14 * fbm1(x / 120, 51, 3);
    g.save();
    g.translate(-x0, 0);
    final p = Path()..moveTo(x0 - 10, 6);
    for (var x = (x0 / 8).floor() * 8.0 - 8; x <= x0 + w + 12; x += 8) {
      p.lineTo(x, top(x));
    }
    p
      ..lineTo(x0 + w + 12, 6)
      ..close();
    k.path(p, mixC(mixC(l.grass, l.ridge, 0.30), l.mist, night ? 0.10 : 0.26));
    const walls = [Color(0xFFF8E9C6), Color(0xFFF08F78), Color(0xFFFBF7EE), Color(0xFF8CBFDD), Color(0xFFF9D27A)];
    for (var i = ((x0 - 30) / 31).floor(); i * 31 < x0 + w + 20; i++) {
      if (hash01(i + 77) > 0.62) continue;
      final x = i * 31 + 14 * hash01(i + 2), y = top(x) - 3;
      final cw = 8 + 6 * hash01(i + 9), ch = 5 + 4 * hash01(i + 19);
      k.rect(x, y - ch + 4, cw, ch, k.t(walls[(i % 5 + 5) % 5], 0.36));
      k.poly([x - 1.4, y - ch + 4, x + cw / 2, y - ch - 1, x + cw + 1.4, y - ch + 4], k.t(_tile, 0.36));
      if (k.lit) k.rect(x + cw * 0.4, y - ch + 6, 1.8, 1.8, _warm);
    }
    for (var i = ((x0 - 20) / 19).floor(); i * 19 < x0 + w + 20; i++) {
      final x = i * 19 + 10 * hash01(i + 5), r = 4 + 4.4 * hash01(i + 15);
      k.dot(x, top(x) - r * 0.3, r, mixC(k.t(deep[1]), l.mist, (night ? 0.10 : 0.30) + 0.10 * hash01(i)));
    }
    g.restore();
  }

  /// Calçada com juntas, meio-fio e asfalto até [bottom].
  static void paintGround(Brush k, double x0, double w, double bottom) {
    final joint = k.t(const Color(0xFFCBC1AB));
    k.fadeRect(x0, 0, w, walk, k.t(const Color(0xFFD9D0BC)), k.t(const Color(0xFFEAE2D0)));
    for (var i = (x0 / 18).floor(); i * 18 < x0 + w + 18; i++) {
      k.line(i * 18.0 + 4, 0, i * 18.0 - 6, walk, 0.8, joint);
    }
    k.rect(x0, 17, w, 0.8, joint);
    k.rect(x0, walk, w, 4.4, k.t(const Color(0xFFF6F1E4)));
    k.rect(x0, walk + 4.4, w, 2.6, k.t(const Color(0xFFA9A391)));
    if (bottom > walk + 7) k.fadeRect(x0, walk + 7, w, bottom - walk - 7, k.t(const Color(0xFF54626A)), k.t(const Color(0xFF66757D)));
  }

  /// Traços da faixa central, presos ao chão (a câmera passa por eles).
  static void paintDashes(Brush k, double x0, double w, {double pitch = 40, double long = 24}) {
    for (var i = (x0 / pitch).floor() - 1; i * pitch < x0 + w; i++) {
      k.rr(i * pitch, lane, long, 4, 1.4, Colors.white.withValues(alpha: 0.86));
    }
  }

  /// Tudo o que fica em pé entre [cam] e [cam] + [w].
  static void paint(Brush k, double cam, double w) {
    void at(double a, double b, void Function() f) {
      if (b > cam - 4 && a < cam + w + 4) f();
    }

    at(520, 1500, () => _lawn(k, 566, 1452, 15));
    for (var i = 0; i < 14; i++) {
      final x = 600 + i * 62 + 20 * hash01(i + 3);
      at(x - 44, x + 44, () => tree(k, x, 0.92 + 0.35 * hash01(i), i * 7, pal: deep, far: 0.34));
    }
    for (final (a, b) in const [(-240.0, 150.0), (150.0, 396.0), (396.0, 556.0), (556.0, 790.0)]) {
      at(a, b, () => _wires(k, a, b));
    }
    at(0, 142, () => _firstHouse(k, 8));
    at(150, 250, () => _townhouse(k, 162));
    at(244, 304, () => _gardenWall(k, 250, 48));
    at(296, 402, () => _gableHouse(k, 308));
    at(428, 546, () => _bakery(k, 436));
    at(376, 452, () => tree(k, 414, 1, 4));
    for (final (x, s, seed, pal) in _ipes) {
      if (x < 900) at(x - 46, x + 46, () => ipe(k, x, s, seed, pal));
    }
    at(630, 668, () => globe(k, 648));
    at(652, 760, () => bandstand(k, 706));
    at(766, 806, () => bench(k, 770));
    at(840, 924, () => tree(k, 882, 1.25, 21));
    at(890, 1240, () {
      pond(k, 906, 326);
      _capybara(k, 972, 1);
      _capybara(k, 934, 0.62);
    });
    at(1140, 1180, () => globe(k, 1160));
    at(1200, 1322, () => _footbridge(k, 1206, 110));
    at(1276, 1368, () => tree(k, 1322, 1.35, 31));
    for (final (x, s, seed, pal) in _ipes) {
      if (x > 900 && x < 1800) at(x - 46, x + 46, () => ipe(k, x, s, seed, pal));
    }
    at(1410, 1450, () => bench(k, 1414));
    for (var i = 0; i < 5; i++) {
      final x = 1484 + i * 76.0;
      at(x - 36, x + 36, () => palm(k, x, 1, i * 9));
    }
    for (var i = 0; i < 4; i++) {
      final x = 1484 + i * 76.0;
      at(x, x + 76, () => _bunting(k, x, x + 76, -88, 7, i));
    }
    at(1490, 1776, () => _fence(k, 1496, 8));
    at(1900, 2156, () => _rail(k, 1908, 2150));
    at(1960, 2060, () => ipe(k, 2010, 1.12, 77, yellow));
    at(2060, 2104, () => bench(k, 2066));
    for (final x in const [150.0, 396.0, 556.0]) {
      at(x - 40, x + 60, () => _pole(k, x));
    }
    at(150, 206, () => _plate(k, 152, -74, 'Rua do Guará'));
  }

  /// O que se mexe por ali: pétalas, patos, fumaça da chaminé e o caramelo.
  static void paintLife(Brush k, double cam, double w, double t) {
    bool seen(double a, double b) => b > cam - 4 && a < cam + w + 4;
    final l = k.l;
    if (seen(80, 130)) {
      for (var i = 0; i < 4; i++) {
        final u = (t / 5.2 + i / 4) % 1;
        k.dot(94.5 + 9 * u + 3 * math.sin(t * 0.9 + i * 2 + u * 3), -88 - 34 * u, 2.4 + 5.2 * u,
            mixC(Colors.white, l.mist, 0.35).withValues(alpha: 0.34 * (1 - u) * math.min(1, u * 6) * (1 - 0.4 * l.night)));
      }
    }
    if (seen(520, 566)) _caramel(k, 543, 1, math.sin(t * 8) * (math.sin(t * 0.8) > -0.2 ? 1 : 0.1));
    if (seen(1050, 1170)) {
      final a = 12 * math.sin(t * 0.22);
      _duck(k, 1092 + a, -18 + 0.4 * math.sin(t * 1.7), _white);
      _duck(k, 1112 + a * 0.8, -14 + 0.4 * math.sin(t * 1.9 + 2), const Color(0xFFE9D9B8));
    }
    if (seen(906, 1232)) {
      for (var i = 0; i < 7; i++) {
        final x = 940 + i * 40 + 12 * hash01(i + 41), y = -21 + 12 * hash01(i + 52);
        final a = (0.5 + 0.5 * math.sin(t * (0.9 + 0.5 * hash01(i)) + i * 1.7)) * 0.5 * (1 - 0.45 * l.night);
        k.rr(x - 7, y, 14 + 8 * hash01(i + 7), 1.1, 0.6, Colors.white.withValues(alpha: a));
      }
    }
    for (final (x, s, seed, pal) in _ipes) {
      if (!seen(x - 50, x + 50)) continue;
      for (var i = 0; i < 6; i++) {
        final u = (t / (5 + 2 * hash01(seed + i)) + hash01(seed + i + 30)) % 1;
        final px = x + (hash01(seed + i * 3) - 0.5) * 56 * s + 7 * math.sin(t * 1.5 + i * 2) + 8 * u;
        final py = lerpD(-66 * s, 8, u);
        k.oval(px, py, 1.4 + 1.6 * math.sin(t * 4 + i).abs(), 1.7, k.t(pal[1 + i % 2]).withValues(alpha: math.min(1.0, (1 - u) * 5)));
      }
    }
  }

  // -------------------------------------------------------------------------
  // Casas
  // -------------------------------------------------------------------------

  static Color _pane(Brush k) => k.lit ? mixC(k.t(const Color(0xFF9CCBE0)), _warm, k.l.lights * 1.2) : mixC(k.t(_glass), k.l.mid, 0.3);

  static void _window(Brush k, double x, double y, double w, double h, {Color frame = _white, Color? shutter, Color? flower}) {
    final fr = k.t(frame);
    if (shutter != null) {
      for (final q in [x - w * 0.5, x + w * 1.08]) {
        k.rr(q, y - 1.4, w * 0.42, h + 2.8, 1, k.t(shutter));
        for (var i = 1; i < 5; i++) {
          k.rect(q + 1, y + h * i / 5, w * 0.42 - 2, 0.7, const Color(0x29000000));
        }
      }
    }
    k.rr(x - 1.8, y - 1.8, w + 3.6, h + 3.6, 1.6, fr);
    k.rect(x, y, w, h, _pane(k));
    if (!k.lit) k.poly([x + w * 0.1, y + h, x + w * 0.55, y, x + w * 0.85, y, x + w * 0.4, y + h], const Color(0x38FFFFFF));
    k.rect(x + w / 2 - 0.7, y, 1.4, h, fr);
    if (h > w * 0.9) k.rect(x, y + h * 0.42, w, 1.3, fr);
    if (k.lit) k.glow(x + w / 2, y + h / 2, w * 1.5, const Color(0xFFFFCF7A), 0.34 * k.l.lights);
    if (flower != null) {
      k.rr(x - 2.5, y + h + 2, w + 5, 4.6, 1.2, k.t(const Color(0xFFA2583C)));
      for (var i = 0; i < 6; i++) {
        k.dot(x - 1 + i * (w + 2) / 5, y + h + 1.2 - (i % 2), 1.9, k.t(i.isOdd ? flower : const Color(0xFF4FA56B)));
      }
    }
  }

  static void _door(Brush k, double x, double w, double h, Color c, {Color frame = _white}) {
    k.rr(x - 2, -h - 2, w + 4, h + 2, 1.5, k.t(frame));
    k.rr(x, -h, w, h, 1, k.t(c));
    k.rect(x + w * 0.16, -h + h * 0.10, w * 0.68, h * 0.30, _pane(k));
    k.rect(x + w * 0.16, -h * 0.50, w * 0.68, h * 0.38, const Color(0x1A000000));
    k.dot(x + w * 0.82, -h * 0.47, 1.1, k.t(const Color(0xFFF4D27A)));
    k.rect(x - 3, -2.2, w + 6, 2.2, k.t(const Color(0xFFD9D2C2)));
  }

  /// Parede com barrado colorido no pé.
  static void _wall(Brush k, double x, double w, double h, Color c, Color band) {
    k.fadeRect(x, -h, w, h, k.t(mixC(c, Colors.white, 0.10)), k.t(mixC(c, const Color(0xFF5A4A3A), 0.08)));
    k.rect(x, -11, w, 11, k.t(band));
    k.rect(x + w - 5, -h, 5, h, const Color(0x12141E28));
  }

  /// Telhado de quatro águas.
  static void _roof(Brush k, double x, double w, double y, double h, double inset) {
    const dark = Color(0xFF461408);
    k.poly([x - 6, y, x + inset, y - h, x + w - inset, y - h, x + w + 6, y], k.t(_tile));
    for (var i = 1; i < 4; i++) {
      final v = i / 4, a = x - 6 + (inset + 6) * v, b = x + w + 6 - (inset + 6) * v;
      k.rect(a, y - h * v, b - a, 1.1, dark.withValues(alpha: 0.20));
    }
    final n = (w / 9).floor();
    for (var i = 1; i < n; i++) {
      final u = i / n;
      k.line(x - 6 + (w + 12) * u, y - 1, x + inset + (w - 2 * inset) * u, y - h + 1, 0.7, dark.withValues(alpha: 0.16));
    }
    k.poly([x + inset, y - h, x + w - inset, y - h, x + w - inset + 1.4, y - h + 2.4, x + inset - 1.4, y - h + 2.4], k.t(mixC(_tile, Colors.white, 0.28)));
    k.rr(x - 7, y - 1.4, w + 14, 3.2, 1.4, k.t(mixC(_tile, Colors.white, 0.18)));
    k.rect(x, y + 1.8, w, 3.4, const Color(0x2914141E));
  }

  /// A casa do Guará: porta laranja e venezianas verdes.
  static void _firstHouse(Brush k, double x) {
    const w = 112.0, h = 54.0;
    k.shade(x - 6, 1, w + 16, 7);
    _wall(k, x, w, h, const Color(0xFFF8E9C6), _green);
    k.rect(x + 82, -h - 30, 9, 16, k.t(const Color(0xFFB5523A)));
    k.rect(x + 80.5, -h - 32, 12, 3, k.t(const Color(0xFFD9CBB4)));
    _roof(k, x, w, -h, 28, 20);
    _door(k, x + 46, 20, 41, const Color(0xFFE8762E));
    _window(k, x + 14, -41, 17, 19, shutter: _green, flower: const Color(0xFFF06A7A));
    _window(k, x + 82, -41, 17, 19, shutter: _green, flower: const Color(0xFFF06A7A));
    k.rect(x + 121, -17, 2, 17, k.t(const Color(0xFF5B4A3E)));
    k.rr(x + 115, -26, 14, 10, 3, k.t(_green));
    k.rect(x + 128, -29, 1.6, 8, k.t(const Color(0xFFE8762E)));
  }

  static void _townhouse(Brush k, double x) {
    const w = 80.0, h = 106.0, coral = Color(0xFFF08F78), iron = Color(0xFF3F4B52);
    k.shade(x - 4, 1, w + 12, 7);
    _wall(k, x, w, h, coral, const Color(0xFFB65A47));
    k.rr(x - 3, -h - 4, w + 6, 5, 1, k.t(_trim));
    k.rect(x, -h - 13, w, 10, k.t(const Color(0xFFF29C87)));
    k.rr(x - 2, -h - 16, w + 4, 4, 1, k.t(_trim));
    k.poly([x + w / 2 - 13, -h - 16, x + w / 2, -h - 24, x + w / 2 + 13, -h - 16], k.t(_trim));
    k.dot(x + w / 2, -h - 18.2, 2.4, k.t(coral));
    k.rect(x, -h + 1, w, 3, const Color(0x2414141E));
    k.rr(x - 1, -56, w + 2, 3.4, 1, k.t(_trim));
    for (final q in [x + 12, x + 48]) {
      _window(k, q, -h + 17, 19, 27);
      k.rr(q - 4, -h + 46, 27, 2.4, 1, k.t(iron));
      for (var i = 0; i < 7; i++) {
        k.rect(q - 3 + i * 4, -h + 38, 1, 9, k.t(iron));
      }
      k.rect(q - 4, -h + 37, 27, 1.4, k.t(iron));
    }
    _door(k, x + 10, 19, 42, const Color(0xFF36546B), frame: _trim);
    _window(k, x + 46, -42, 22, 21, frame: _trim, flower: const Color(0xFFFFD25A));
  }

  static void _gableHouse(Brush k, double x) {
    const w = 84.0, h = 52.0, cream = Color(0xFFFBF7EE);
    k.shade(x - 4, 1, w + 12, 7);
    _wall(k, x, w, h, const Color(0xFF8CBFDD), const Color(0xFF4E86A8));
    k.poly([x, -h, x + w / 2, -h - 36, x + w, -h], k.t(const Color(0xFF97C7E2)));
    k.dot(x + w / 2, -h - 13, 6.4, k.t(_white));
    k.dot(x + w / 2, -h - 13, 4.6, _pane(k));
    Path ridge(double d) => Path()
      ..moveTo(x - 7 + d / 2, -h + 4 - d)
      ..lineTo(x + w / 2, -h - 37 - d)
      ..lineTo(x + w + 7 - d / 2, -h + 4 - d);
    k.stroke(ridge(0), 6, k.t(const Color(0xFFB9523A)));
    k.stroke(ridge(2), 1.8, k.t(const Color(0xFFD97A5C)));
    _door(k, x + 12, 19, 40, cream);
    _window(k, x + 48, -40, 20, 19, shutter: cream, flower: const Color(0xFFFF8FA8));
  }

  static void _bakery(Brush k, double x) {
    const w = 104.0, h = 66.0;
    final g = k.g;
    k.shade(x - 4, 1, w + 12, 7);
    _wall(k, x, w, h, const Color(0xFFF9D27A), const Color(0xFFC98B3E));
    k.rr(x - 3, -h - 4, w + 6, 6, 1.5, k.t(const Color(0xFFFFF6E2)));
    final glass = k.lit ? const Color(0xFFFFE09A) : mixC(k.t(const Color(0xFFA9D3E2)), k.l.mid, 0.25);
    k.rr(x + 8, -36, 54, 30, 1.5, k.t(_white));
    k.rect(x + 10, -34, 50, 26, glass);
    for (var i = 0; i < 5; i++) {
      k.oval(x + 16 + i * 9.6, -11.5, 8, 4.6, k.t(const Color(0xFFC9803C)));
      k.oval(x + 15.6 + i * 9.6, -12.6, 5, 1.8, k.t(const Color(0xFFE7AE6A)));
    }
    k.rect(x + 10, -9, 50, 1.4, k.t(const Color(0xFF8C5A34)));
    k.rr(x + 71, -41, 23, 41, 1.5, k.t(_white));
    k.rect(x + 73, -39, 19, 37, glass);
    k.rect(x + 82, -39, 1.4, 37, k.t(_white));
    if (k.lit) {
      k.glow(x + 36, -20, 46, const Color(0xFFFFCF7A), 0.36 * k.l.lights);
      k.glow(x + 82, -20, 28, const Color(0xFFFFCF7A), 0.30 * k.l.lights);
    }
    // Toldo listrado.
    const n = 10, sw = (w + 4) / n, top = (w - 4) / n;
    for (var i = 0; i < n; i++) {
      final c = k.t(i.isOdd ? _white : const Color(0xFFE2574C)), a = x - 2 + i * sw;
      k.poly([x + 2 + i * top, -52, x + 2 + (i + 1) * top, -52, a + sw, -40, a, -40], c);
      g.drawArc(Rect.fromCircle(center: Offset(a + sw / 2, -40), radius: sw / 2), 0, math.pi, true, Paint()..color = c);
    }
    k.rect(x - 2, -41, w + 4, 1, const Color(0x1A000000));
    k.rr(x + 20, -65, 64, 12, 3, k.t(const Color(0xFF8F3B2E)));
    k.text('PADARIA', x + 52.5, -59, wideStyle(8.6, color: k.lit ? const Color(0xFFFFF3CF) : k.t(const Color(0xFFFFF6E2))).copyWith(letterSpacing: 1));
  }

  /// Muro com primavera florida por cima.
  static void _gardenWall(Brush k, double x, double w) {
    k.shade(x, 1, w, 5);
    k.fadeRect(x, -22, w, 22, k.t(const Color(0xFFF4E9D6)), k.t(const Color(0xFFDCCFB8)));
    k.rr(x - 1, -25, w + 2, 4, 1.4, k.t(_tile));
    for (var i = 0; i < w / 5; i++) {
      k.dot(x + 3 + i * 5 + hash01(i + x) * 3, -23 - hash01(i + x + 9) * 11, 5.2, k.t(const Color(0xFF3F8F5C)));
    }
    for (var i = 0; i < w / 2.6; i++) {
      k.dot(x + 2 + i * 2.6, -24 - hash01(i + x + 50) * 15, 2.1 + hash01(i + 3) * 1.1, k.t(i % 3 == 0 ? const Color(0xFFF48BC0) : const Color(0xFFE8529A)));
    }
  }

  // -------------------------------------------------------------------------
  // Árvores
  // -------------------------------------------------------------------------

  static void tree(Brush k, double x, double s, num seed, {List<Color> pal = leaf, double far = 0}) {
    final h = 46 * s, r = 25 * s;
    final bark = k.t(const Color(0xFF7C5B44), far);
    k.shade(x - 15 * s, 1.5, 30 * s, 6 * s, 0.16);
    k.poly([x - 3 * s, 0, x - 2 * s, -h, x + 2 * s, -h, x + 3.4 * s, 0], bark);
    k.line(x, -h * 0.72, x - 9 * s, -h * 1.02, 2.2 * s, bark);
    k.line(x, -h * 0.66, x + 9 * s, -h * 0.98, 2 * s, bark);
    k.crown(x, -h - r * 0.55, r, seed, k.t(pal[0], far), k.t(pal[1], far), k.t(pal[2], far));
  }

  /// Ipê florido, com o tapete de pétalas no pé.
  static void ipe(Brush k, double x, double s, num seed, List<Color> pal, {double far = 0}) {
    final bark = k.t(const Color(0xFF6E5344), far);
    final a = k.t(pal[0], far), b = k.t(pal[1], far), c = k.t(pal[2], far);
    k.shade(x - 17 * s, 1.5, 34 * s, 6 * s, 0.15);
    for (var i = 0; i < 26; i++) {
      k.oval(x + (hash01(seed + i) - 0.5) * 62 * s, (1 + hash01(seed + i + 70) * 7) * math.min(1.4, s), 2.6 * math.min(1.6, s), 1.4 * math.min(1.6, s), i.isEven ? b : c);
    }
    k.poly([x - 3.4 * s, 0, x - 1.8 * s, -34 * s, x + 1.8 * s, -34 * s, x + 3.6 * s, 0], bark);
    for (final (dx, dy) in const [(-23.0, -62.0), (-9.0, -78.0), (9.0, -80.0), (24.0, -64.0), (0.0, -60.0)]) {
      k.stroke(
        Path()
          ..moveTo(x, -32 * s)
          ..quadraticBezierTo(x + dx * 0.35 * s, -46 * s, x + dx * s, dy * s),
        2.4 * s,
        bark,
      );
    }
    const puffs = [(-26.0, -64.0, 13.0), (-12.0, -80.0, 14.0), (8.0, -86.0, 14.5), (25.0, -68.0, 13.5), (-2.0, -64.0, 13.0), (14.0, -60.0, 10.0), (-16.0, -56.0, 9.0)];
    for (final (i, (dx, dy, r)) in puffs.indexed) {
      k.crown(x + dx * s, dy * s, r * s, seed + i * 11, a, b, c);
    }
  }

  static void palm(Brush k, double x, double s, num seed) {
    final h = 104 * s;
    k.shade(x - 10 * s, 1.5, 20 * s, 5 * s, 0.15);
    k.poly([x - 4.4 * s, 0, x - 2.4 * s, -h * 0.5, x - 2 * s, -h, x + 2 * s, -h, x + 2.6 * s, -h * 0.5, x + 4.6 * s, 0], k.t(const Color(0xFFB9A78E)));
    for (var i = 1; i < 9; i++) {
      k.rect(x - 3 * s, -h * i / 9.4, 6 * s, 0.9, const Color(0x38503C28));
    }
    k.poly([x - 2.2 * s, -h + 1, x - 2.6 * s, -h - 9 * s, x + 2.6 * s, -h - 9 * s, x + 2.2 * s, -h + 1], k.t(const Color(0xFF5FA36B)));
    for (var i = 0; i < 10; i++) {
      final a = -math.pi * (0.02 + 0.96 * i / 9), l = (27 + 5 * hash01(seed + i)) * s, cx = math.cos(a), sy = math.sin(a);
      final tip = Offset(x + cx * l * 1.05, -h - 8 * s + sy * l * 0.62 + cx.abs() * l * 0.50);
      final mid = Offset(x + cx * l * 0.55, -h - 11 * s + sy * l);
      k.path(
        Path()
          ..moveTo(x, -h - 7 * s)
          ..quadraticBezierTo(mid.dx, mid.dy - 4 * s, tip.dx, tip.dy)
          ..quadraticBezierTo(mid.dx - cx * 2 * s, mid.dy + 5.5 * s, x, -h - 7 * s),
        k.t(i.isOdd ? const Color(0xFF2F8A5A) : const Color(0xFF48A86E)),
      );
    }
  }

  // -------------------------------------------------------------------------
  // Rua e praça
  // -------------------------------------------------------------------------

  static void _pole(Brush k, double x) {
    final c = k.t(const Color(0xFFB4B7AE));
    k.shade(x - 5, 1.5, 10, 3, 0.2);
    k.poly([x - 2.8, 0, x - 1.8, -128, x + 1.8, -128, x + 2.8, 0], c);
    k.rect(x + 0.6, -128, 1.2, 128, const Color(0x1A000000));
    k.rr(x - 15, -121, 30, 2.8, 1, k.t(const Color(0xFF8B6B50)));
    for (final q in const [-13.0, -5.0, 5.0, 13.0]) {
      k.rect(x + q - 1, -124.6, 2, 4, k.t(const Color(0xFFE9E4D8)));
    }
    k.sag(x + 1, -96, x + 22, -104, -1.5, 2, c);
    k.rr(x + 17, -106, 13, 4, 2, k.t(const Color(0xFF6B756F)));
    final n = k.l.lights;
    if (n < 0.1) return;
    final lx = x + 23.5;
    k.fade(
      Path()
        ..moveTo(lx - 4, -102)
        ..lineTo(lx + 4, -102)
        ..lineTo(lx + 34, 12)
        ..lineTo(lx - 34, 12)
        ..close(),
      -102,
      14,
      [const Color(0xFFFFECBE).withValues(alpha: 0.34 * n), const Color(0x05FFECBE)],
    );
    k.oval(lx, 12, 70, 11, const Color(0xFFFFE8B0).withValues(alpha: 0.22 * n));
    k.glow(lx, -101, 20, const Color(0xFFFFEFC4), 0.85 * n);
    k.rr(lx - 4.6, -102.6, 9.2, 2.6, 1.3, const Color(0xFFFFFAE8).withValues(alpha: 0.5 + 0.5 * n));
  }

  static void _wires(Brush k, double x0, double x1) {
    final c = k.l.night > 0.5 ? const Color(0x8C060E16) : const Color(0x6B282E34);
    for (final q in const [-13.0, 5.0, 13.0]) {
      k.sag(x0 + q, -124, x1 + q, -124, 8, 0.8, c);
    }
  }

  static void _plate(Brush k, double x, double y, String t) {
    k.rr(x - 1, y - 6.4, 52, 12.8, 2, k.t(const Color(0xFFF4F4F0)));
    k.rr(x, y - 5.4, 50, 10.8, 1.4, k.t(const Color(0xFF1F5FA8)));
    k.text(t, x + 25, y, TextStyle(fontFamily: kTextFont, fontSize: 6.2, fontWeight: FontWeight.w600, color: k.t(_white)));
  }

  /// Poste de praça com três globos.
  static void globe(Brush k, double x) {
    final c = k.t(const Color(0xFF2F3F3C)), n = k.l.lights;
    k.shade(x - 5, 1.5, 10, 3, 0.2);
    k.rr(x - 4, -4, 8, 4, 1, c);
    k.rect(x - 1.3, -66, 2.6, 64, c);
    k.sag(x - 1, -60, x - 10, -66, 2, 1.6, c);
    k.sag(x + 1, -60, x + 10, -66, 2, 1.6, c);
    for (final (a, b) in const [(-10.0, -71.0), (10.0, -71.0), (0.0, -75.0)]) {
      k.dot(x + a, b, 4.8, n > 0.2 ? const Color(0xFFFFF1CC) : k.t(const Color(0xFFF4F2E8)));
      if (n > 0.1) k.glow(x + a, b, 17, const Color(0xFFFFE9B0), 0.62 * n);
    }
    if (n > 0.1) k.oval(x, 11, 74, 11, const Color(0xFFFFE8B0).withValues(alpha: 0.20 * n));
  }

  static void bench(Brush k, double x) {
    final iron = k.t(const Color(0xFF3B4744)), wood = k.t(_wood);
    k.shade(x - 1, 1.5, 34, 4, 0.18);
    for (final q in [x + 3, x + 27]) {
      k.rect(q, -9, 2, 9, iron);
      k.rect(q - 1.6, -20, 1.8, 13, iron);
    }
    for (final y in const [-21.0, -17.4, -13.8]) {
      k.rr(x, y, 32, 2.5, 1, wood);
    }
    k.rr(x - 1, -10.4, 34, 2.8, 1, k.t(const Color(0xFFC98A58)));
  }

  /// O coreto da praça.
  static void bandstand(Brush k, double x) {
    final w = k.t(_white);
    k.shade(x - 50, 2, 100, 9, 0.16);
    k.rr(x - 46, -9, 92, 9, 1, k.t(const Color(0xFFE9DFCB)));
    k.rr(x - 42, -13, 84, 5, 1, k.t(const Color(0xFFF6EEDD)));
    for (var i = 0; i < 3; i++) {
      k.rect(x - 10 + i * 1.5, -9.0 + i * 3, 20, 1, const Color(0x14000000));
    }
    for (final q in const [-37.0, -19.0, 19.0, 37.0]) {
      k.rect(x + q - 1.6, -56, 3.2, 44, w);
      k.rr(x + q - 3, -57, 6, 3, 1, w);
    }
    for (var i = -37.0; i < 37; i += 4.6) {
      if ((i + 2).abs() > 19) k.rect(x + i + 2, -24, 1, 12, w);
    }
    k.rect(x - 37, -25, 18, 1.6, w);
    k.rect(x + 19, -25, 18, 1.6, w);
    k.poly([x - 46, -56, x - 27, -76, x + 27, -76, x + 46, -56], k.t(_green));
    k.poly([x - 46, -56, x - 27, -76, x - 10, -76, x - 17, -56], k.t(const Color(0xFF3DB693)));
    k.poly([x + 17, -56, x + 10, -76, x + 27, -76, x + 46, -56], k.t(const Color(0xFF23846A)));
    k.rr(x - 48, -58, 96, 4, 1.6, w);
    k.poly([x - 15, -76, x - 9, -86, x + 9, -86, x + 15, -76], k.t(const Color(0xFF3DB693)));
    k.poly([x - 10, -86, x, -95, x + 10, -86], k.t(_green));
    k.rect(x - 0.8, -101, 1.6, 8, k.t(const Color(0xFFE8B23C)));
    k.dot(x, -102, 2, k.t(const Color(0xFFF2C450)));
    if (k.l.lights > 0.2) k.glow(x, -46, 40, const Color(0xFFFFDF9A), 0.42 * k.l.lights);
  }

  // -------------------------------------------------------------------------
  // Parque
  // -------------------------------------------------------------------------

  static void _lawn(Brush k, double x0, double x1, double top) {
    final l = k.l;
    final p = Path()
      ..moveTo(x0 - 46, 1)
      ..cubicTo(x0 - 20, 1, x0 - 14, -top, x0 + 40, -top - 2);
    for (var x = x0 + 40; x <= x1 - 40; x += 10) {
      p.lineTo(x, -top - 3 * math.sin((x - x0) / 70) - 2);
    }
    p
      ..cubicTo(x1 + 14, -top, x1 + 20, 1, x1 + 46, 1)
      ..close();
    k.fade(p, -top - 8, 2, [mixC(l.grass, l.mist, 0.22), mixC(l.grass, l.grass2, 0.6)]);
  }

  static void pond(Brush k, double x, double w) {
    final l = k.l, g = k.g;
    const y = -15.0, h = 22.0;
    k.oval(x + w / 2, y + 1.4, w + 12, h + 7, mixC(l.grass2, const Color(0xFFF0E2B8), 0.38 * (1 - l.night) + 0.10));
    g.save();
    g.clipPath(Path()..addOval(Rect.fromCenter(center: Offset(x + w / 2, y), width: w, height: h)));
    k.fade(Path()..addRect(Rect.fromLTWH(x, y - h, w, 2 * h)), y - h / 2, y + h / 2,
        [mixC(l.low, l.ridge, 0.30), mixC(l.mid, l.low, 0.35), mixC(l.top, l.mid, 0.55)], const [0, 0.45, 1]);
    // Reflexo do arvoredo na margem de lá.
    for (var i = 0; i < 9; i++) {
      k.oval(x + w * (0.08 + 0.84 * hash01(i + 300)), y - h / 2 + 1, 14 + 16 * hash01(i + 5), 7, mixC(l.ridge, l.grass, 0.5).withValues(alpha: 0.40));
    }
    for (var i = 0; i < 16; i++) {
      final n = 8 + 18 * hash01(i + 180);
      k.rr(x + w * (0.06 + 0.88 * hash01(i + 140)) - n / 2, y - h * 0.32 + h * 0.72 * hash01(i + 160), n, 1.1, 0.6,
          Colors.white.withValues(alpha: (0.18 + 0.30 * hash01(i)) * (1 - 0.5 * l.night)));
    }
    g.restore();
  }

  static void _capybara(Brush k, double x, double s) {
    final g = k.g;
    final body = k.t(const Color(0xFFA87448)), dark = k.t(const Color(0xFF7E5232)), back = k.t(const Color(0xFFC08D5E));
    g.save();
    g.translate(x, 0);
    g.scale(s, s);
    k.oval(2, 1, 40, 5, const Color(0x2E061816));
    for (final q in const [-11.0, -6.0, 9.0, 14.0]) {
      k.rr(q, -7, 3.6, 7.6, 1.2, dark);
    }
    k.path(
      Path()
        ..moveTo(-17, -6)
        ..cubicTo(-21, -20, -6, -23, 4, -21)
        ..cubicTo(12, -20, 17, -15, 16, -6)
        ..quadraticBezierTo(0, -2, -17, -6),
      body,
    );
    k.path(
      Path()
        ..moveTo(-15, -14)
        ..cubicTo(-10, -21, -2, -21.6, 6, -20)
        ..quadraticBezierTo(-4, -18.5, -15, -14),
      back,
    );
    g.drawRRect(
      RRect.fromRectAndCorners(const Rect.fromLTWH(9, -27, 20, 13),
          topLeft: const Radius.circular(6), topRight: const Radius.circular(5), bottomRight: const Radius.circular(5), bottomLeft: const Radius.circular(4)),
      Paint()..color = body,
    );
    k.rr(23, -23, 7, 8.6, 3, dark);
    k.oval(12.4, -28, 4.6, 4, dark);
    k.dot(18.6, -22.8, 1.2, const Color(0xFF17120F));
    g.restore();
  }

  static void _duck(Brush k, double x, double y, Color c) {
    final b = k.t(c);
    k.oval(x, y, 9, 4.6, b);
    k.poly([x - 4, y - 1, x - 7.4, y - 3.6, x - 3, y + 1.4], b);
    k.dot(x + 4, y - 3.6, 2.1, b);
    k.poly([x + 5.6, y - 4.2, x + 9, y - 3.2, x + 5.6, y - 2.6], k.t(const Color(0xFFF39A2E)));
    k.rr(x - 7, y + 1.8, 15, 0.9, 0.5, const Color(0x73FFFFFF));
  }

  static void _footbridge(Brush k, double x, double w) {
    final wood = k.t(_wood), dark = k.t(const Color(0xFF8A5836));
    Path bow(double y, double top) => Path()
      ..moveTo(x, y)
      ..quadraticBezierTo(x + w / 2, top, x + w, y);
    double on(double y, double top, double u) => y * (1 - u) * (1 - u) + 2 * top * u * (1 - u) + y * u * u;
    k.stroke(bow(-4, -34), 5, dark, StrokeCap.butt);
    k.stroke(bow(-16, -48), 2.6, wood, StrokeCap.butt);
    for (var i = 0; i <= 8; i++) {
      final u = i / 8;
      k.line(x + w * u, on(-4, -34, u), x + w * u, on(-16, -48, u), 1.5, wood);
    }
  }

  /// Vira-lata caramelo sentado na porta da padaria; [wag] move o rabo.
  static void _caramel(Brush k, double x, double s, double wag) {
    final g = k.g;
    final b = k.t(const Color(0xFFD08A45)), d = k.t(const Color(0xFFA9672E)), l = k.t(const Color(0xFFF0C48C)), n = k.t(const Color(0xFF3A2418));
    g.save();
    g.translate(x, 0);
    g.scale(s, s);
    k.oval(0, 1.2, 26, 4.4, const Color(0x2E061816));
    k.stroke(
      Path()
        ..moveTo(-8, -3)
        ..quadraticBezierTo(-15, -4, -16 + 2 * wag, -12 - 1.5 * wag),
      3.2,
      b,
    );
    k.path(
      Path()
        ..moveTo(-9.5, 0)
        ..cubicTo(-12, -9, -6, -15, 0, -20)
        ..lineTo(6.5, -19)
        ..cubicTo(8, -12, 7, -5, 7.4, 0)
        ..close(),
      b,
    );
    k.path(
      Path()
        ..moveTo(3, -18)
        ..cubicTo(6.6, -14, 6.6, -7, 6.4, -2)
        ..lineTo(3.4, -2)
        ..cubicTo(3.6, -9, 1.6, -13, 3, -18),
      l,
    );
    k.rr(3.6, -9, 3.4, 9.4, 1.4, b);
    k.rr(-0.4, -8, 3.2, 8.4, 1.4, d);
    k.rr(2.8, -1.6, 5.2, 2, 1, l);
    k.oval(-6, -3.4, 9, 7, b);
    k.rr(-7.4, -1.6, 7, 2, 1, d);
    k.rr(-0.6, -20.6, 7.8, 2.4, 1.1, k.t(const Color(0xFF17B98A)));
    k.oval(4, -26, 13.2, 12, b);
    k.rr(6, -26.6, 9, 5.4, 2.6, l);
    k.oval(14.6, -25.4, 3, 2.6, n);
    k.path(
      Path()
        ..moveTo(-1.6, -29.6)
        ..quadraticBezierTo(-6, -26, -3.6, -19.6)
        ..quadraticBezierTo(0.6, -22, 1.6, -29.4)
        ..close(),
      d,
    );
    k.dot(6.4, -27.6, 1.05, n);
    k.stroke(
      Path()
        ..moveTo(8.6, -22.2)
        ..quadraticBezierTo(11, -20.6, 13, -22),
      0.8,
      n,
    );
    g.restore();
  }

  // -------------------------------------------------------------------------
  // Avenida da chegada e mirante
  // -------------------------------------------------------------------------

  static void _bunting(Brush k, double x0, double x1, double y, double d, int seed) {
    const colors = [Color(0xFFFFC62E), Color(0xFFF0615A), Color(0xFF36C79A), Color(0xFFFFFFFF), Color(0xFF4FA3E0)];
    k.sag(x0, y, x1, y, d, 0.9, k.t(const Color(0xFF6B7A76)));
    final n = ((x1 - x0) / 9).round();
    for (var i = 1; i < n; i++) {
      final u = i / n, x = x0 + (x1 - x0) * u, yy = y + 4 * d * u * (1 - u);
      k.poly([x - 3, yy, x + 3, yy, x + 3, yy + 8, x, yy + 5.4, x - 3, yy + 8], k.t(colors[(i + seed) % 5]));
    }
  }

  static void _fence(Brush k, double x, int n) {
    const mint = Color(0xFF17B98A);
    final foot = k.t(const Color(0xFF55645F));
    for (var i = 0; i < n; i++) {
      final a = x + i * 34;
      k.rr(a, -19, 32, 13, 2, k.t(i.isOdd ? _white : mint));
      k.rect(a + 3, -6, 2, 6, foot);
      k.rect(a + 27, -6, 2, 6, foot);
      k.rr(a + 7, -14, 18, 3, 1, k.t(i.isOdd ? mint : _white));
    }
  }

  /// Pórtico de chegada sobre a calçada, centrado em [x].
  static void paintArch(Brush k, double x, String label) {
    const c = Color(0xFF0C9A72), shine = Color(0xFF35C89B);
    for (final d in const [-1.0, 1.0]) {
      final q = x + d * 62;
      k.shade(q - 16, 24, 32, 6, 0.22);
      k.rr(q - 8, -104, 16, 129, 7, k.t(c));
      k.rr(q - 5.6, -100, 3.6, 119, 1.8, k.t(shine));
    }
    final band = RRect.fromRectAndRadius(Rect.fromLTWH(x - 76, -128, 152, 36), const Radius.circular(9));
    k.g.drawRRect(band, Paint()..color = k.t(c));
    k.rr(x - 70, -124, 140, 4, 2, k.t(shine));
    k.g.save();
    k.g.clipRRect(band);
    for (var i = 0; i < 26; i++) {
      for (var r = 0; r < 2; r++) {
        k.rect(x - 76 + i * 6, -104 + r * 6, 6, 6, (i + r).isOdd ? Colors.white : PaceColors.ink);
      }
    }
    k.g.restore();
    k.text(label, x + 1, -112.5, wideStyle(17, color: Colors.white).copyWith(letterSpacing: 2));
  }

  static void _rail(Brush k, double x0, double x1) {
    final c = k.t(const Color(0xFFF2EEE2));
    for (var x = x0; x <= x1; x += 22) {
      k.rr(x - 1.6, -18, 3.2, 18, 1, c);
    }
    k.rr(x0 - 3, -18, x1 - x0 + 6, 2.6, 1.2, c);
    k.rr(x0 - 3, -10, x1 - x0 + 6, 2.2, 1.1, c);
  }
}

/// Quadriculado de chegada: [cols] × [rows] casas de lado [q].
void paintChecker(Canvas g, Offset at, double q, int cols, int rows) {
  for (var i = 0; i < cols; i++) {
    for (var r = 0; r < rows; r++) {
      g.drawRect(Rect.fromLTWH(at.dx + i * q, at.dy + r * q, q, q), Paint()..color = (i + r).isOdd ? Colors.white : PaceColors.ink);
    }
  }
}

/// Falhas na tinta da rua: o número parece pintado no asfalto, já com uso.
void paintWear(Canvas g, Rect r, Color asphalt, int n) {
  final p = Paint()..color = asphalt.withValues(alpha: 0.6);
  for (var i = 0; i < n; i++) {
    g.drawCircle(Offset(r.left + r.width * hash01(i + 610), r.top + r.height * hash01(i + 720)), 0.35 + 0.5 * hash01(i + 830), p);
  }
}
