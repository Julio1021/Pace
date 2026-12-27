import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../services/weather.dart';
import 'noise.dart';
import 'sky.dart';

/// Peças do cenário do PACE: o céu da hora, a Serra no horizonte, o gramado
/// e os refletores do estádio. Cada função pinta uma camada; as telas
/// combinam as que precisam.

Color mixC(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0.0, 1.0))!;

Shader _vertical(double y0, double y1, List<Color> c, [List<double>? stops]) =>
    ui.Gradient.linear(Offset(0, y0), Offset(0, y1), c, stops);

Shader _halo(Offset c, double r, List<Color> colors, [List<double>? stops]) => ui.Gradient.radial(c, math.max(r, 0.01), colors, stops);

/// Céu, brilho do sol ou da lua e estrelas paradas. [yH] é o horizonte.
/// [weight] escurece o alto do céu, para dar apoio a um texto longo.
void paintSky(Canvas g, Size s, double yH, SkyInfo info, {Offset? body, double weight = 0}) {
  final l = info.look;
  final w = s.width;
  final area = Rect.fromLTWH(0, 0, w, yH + 40);
  g.drawRect(
    Offset.zero & s,
    Paint()..shader = _vertical(0, yH + 8, [l.top, mixC(l.top, l.mid, 0.16), l.mid, l.low], const [0, 0.22, 0.62, 1]),
  );

  if (weight > 0) {
    final deep = mixC(l.top, const Color(0xFF04141C), 0.55);
    g.drawRect(
      Rect.fromLTWH(0, 0, w, yH),
      Paint()..shader = _vertical(0, yH, [deep.withValues(alpha: weight), deep.withValues(alpha: weight * 0.66), deep.withValues(alpha: 0)], const [0, 0.55, 0.95]),
    );
  }

  final clear = (1 - info.overcast * 1.05).clamp(0.0, 1.0);
  final stars = l.night * clear;
  if (stars > 0.05) {
    final p = Paint();
    for (var i = 0; i < 90; i++) {
      final y = hash01(i + 99) * yH * 0.86;
      final a = (0.2 + 0.7 * hash01(i + 5)) * stars * (1 - y / yH);
      p.color = Colors.white.withValues(alpha: a.clamp(0.0, 1.0));
      g.drawCircle(Offset(hash01(i) * w, y), 0.35 + hash01(i + 300) * 0.85, p);
    }
  }

  final at = body ?? Offset(info.bodyAt.x * w, info.bodyAt.y * yH);
  final twilight = !info.sunUp && (info.moment == SkyMoment.aurora || info.moment == SkyMoment.dusk);
  if (twilight) {
    // O sol ainda não nasceu (ou já se pôs): só o clarão atrás da Serra.
    final c = Offset(info.moment == SkyMoment.aurora ? w * 0.72 : w * 0.28, yH);
    g.drawRect(area, Paint()..shader = _halo(c, w * 0.8, [l.sun.withValues(alpha: 0.55 * l.glow), l.sun.withValues(alpha: 0)]));
  }

  final sun = info.sunUp;
  final power = (sun ? l.glow : 0.28) * math.max(clear, 0.12);
  final tone = sun ? l.sun : const Color(0xFFEAF1E2);
  final r = w * (sun ? 0.72 : 0.36);
  g.drawRect(
    area,
    Paint()
      ..shader = _halo(
        at,
        r,
        [tone.withValues(alpha: power), tone.withValues(alpha: power * 0.46), tone.withValues(alpha: power * 0.13), tone.withValues(alpha: 0)],
        const [0, 0.16, 0.45, 1],
      ),
  );
  final disc = (1 - info.overcast * 1.5).clamp(0.0, 1.0);
  if (disc > 0.05) {
    if (sun) {
      final hot = info.weather?.hot ?? false;
      g.drawCircle(at, w * (hot ? 0.070 : 0.060), Paint()..color = mixC(l.sun, Colors.white, 0.45).withValues(alpha: disc));
    } else {
      _moon(g, at, w * 0.046, info, disc);
    }
  }
}

/// Lua na fase real, vista do hemisfério sul (crescente iluminada à esquerda).
void _moon(Canvas g, Offset c, double r, SkyInfo info, double alpha) {
  final m = info.moon;
  final right = !m.waxing;
  final disc = Rect.fromCircle(center: c, radius: r);
  g.drawCircle(c, r, Paint()..color = const Color(0xFF9FB4B4).withValues(alpha: 0.20 * alpha));
  final k = math.cos(math.pi * m.lit); // 1 nova … −1 cheia
  final lit = Path();
  // Meia-lua do lado iluminado + elipse do terminador.
  lit.addArc(disc, right ? -math.pi / 2 : math.pi / 2, math.pi);
  final ell = Path()..addOval(Rect.fromCenter(center: c, width: 2 * r * k.abs(), height: 2 * r));
  final shape = k >= 0 ? Path.combine(PathOperation.difference, lit, ell) : Path.combine(PathOperation.union, lit, ell);
  g.drawPath(shape, Paint()..color = const Color(0xFFF1F3E4).withValues(alpha: alpha));
  g.save();
  g.clipPath(shape);
  final crater = Paint()..color = const Color(0xFF7E8E8C).withValues(alpha: 0.28 * alpha);
  for (final (a, b, q) in const [(-0.3, -0.2, 0.26), (0.32, 0.12, 0.2), (-0.05, 0.42, 0.17), (0.18, -0.42, 0.13)]) {
    g.drawCircle(c + Offset(a * r, b * r), q * r, crater);
  }
  g.restore();
}

/// Serra em quatro camadas, com neblina no pé e luz do lado do sol.
void paintSerra(Canvas g, Size s, double yH, SkyInfo info) {
  final l = info.look;
  final w = s.width;
  const layers = [
    (0.24, 0.245, 2.0, 3, -0.10),
    (0.40, 0.185, 1.75, 8, -0.055),
    (0.60, 0.125, 2.7, 21, -0.02),
    (0.80, 0.075, 2.1, 33, 0.012),
  ];
  final night = l.night > 0.6;
  for (final (i, (k, amp, fr, seed, dy)) in layers.indexed) {
    final a = amp * yH, base = yH + dy * yH;
    final p = Path()..moveTo(0, yH + 30);
    for (double x = 0; x <= w + 2; x += 2) {
      final u = x / w * fr;
      final n = i < 2 ? ridged1(u + seed, seed, 6) : fbm1(u * 1.6 + seed, seed);
      p.lineTo(x, base - a * n);
    }
    p
      ..lineTo(w + 2, yH + 30)
      ..close();
    final col = mixC(l.low, l.ridge, k);
    g.drawPath(
      p,
      Paint()..shader = _vertical(base - a * 0.9, base + yH * 0.06, [col, mixC(col, l.mist, night ? 0.22 : 0.46)]),
    );
    final glow = (l.night > 0.8 ? 0.10 : 0.30 * (1 - i * 0.18)) * (1 - info.overcast * 0.9);
    if (glow > 0.02) {
      final sx = info.bodyAt.x * w;
      g.save();
      g.clipPath(p);
      g.drawRect(
        Rect.fromLTWH(0, base - a * 1.2, w, a * 2),
        Paint()..shader = _halo(Offset(sx, base - a), w * 0.55, [l.sun.withValues(alpha: glow), l.sun.withValues(alpha: 0)]),
      );
      g.restore();
    }
  }
}

/// Gramado até o pé da tela, com o arvoredo distante na linha do horizonte.
void paintField(Canvas g, Size s, double yH, SkyLook l) {
  final w = s.width, h = s.height;
  final p = Path()..moveTo(0, h);
  for (double x = 0; x <= w + 6; x += 6) {
    p.lineTo(x, yH + 2 - 5 * fbm1(x / 90, 71, 3));
  }
  p
    ..lineTo(w, h)
    ..close();
  g.drawPath(
    p,
    Paint()
      ..shader = _vertical(yH - 2, h, [
        mixC(l.grass, l.mist, l.night > 0.6 ? 0.18 : 0.42),
        mixC(l.grass, l.mist, 0.06),
        mixC(l.grass, const Color(0xFF06201A), 0.22 + 0.18 * l.night),
      ], const [0, 0.2, 1]),
  );
  for (var i = 0; i < 46; i++) {
    final x = hash01(i + 500) * w, r = (1.6 + hash01(i + 600) * 3.4) * w / 360;
    if ((x / w - 0.5).abs() < 0.09 && hash01(i + 4) > 0.3) continue;
    g.drawOval(
      Rect.fromCenter(center: Offset(x, yH + 1 - r * 0.4), width: r * 2.3, height: r * 2),
      Paint()..color = mixC(mixC(l.grass, l.ridge, 0.55), l.mist, 0.12 + 0.2 * hash01(i + 8)),
    );
  }
}

void _lamp(Canvas g, Offset c, double w, double h, double power, Color body) {
  g.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: w, height: h), Radius.circular(h * 0.18)), Paint()..color = body);
  if (power < 0.1) return;
  final glow = w * 0.42;
  for (var r = 0; r < 2; r++) {
    for (var k = 0; k < 4; k++) {
      final o = Offset(c.dx - w * 0.345 + k * w * 0.23, c.dy - h * 0.22 + r * h * 0.44);
      g.drawCircle(
        o,
        glow,
        Paint()..shader = _halo(o, glow, [const Color(0xFFECFFF5).withValues(alpha: 0.72 * power), const Color(0x00ECFFF5)]),
      );
      g.drawCircle(o, math.max(0.5, h * 0.125), Paint()..color = const Color(0xFFFBFFF8).withValues(alpha: 0.4 + 0.6 * power));
    }
  }
}

/// Dois refletores nas pontas, com os fachos cruzando o gramado (Início).
void paintFloods(Canvas g, Size s, double yH, SkyLook l) {
  final n = l.lights, w = s.width;
  if (n < 0.1) return;
  final dark = mixC(l.ridge, Colors.black, 0.25);
  for (final right in const [false, true]) {
    final x = right ? w * 0.955 : w * 0.045, y = yH - w * 0.27;
    final d = right ? -1.0 : 1.0;
    final beam = Path()
      ..moveTo(x - d * 4, y - 3)
      ..lineTo(x + d * w * 0.18, yH + w * 0.50)
      ..lineTo(x + d * w * 0.98, yH + w * 0.42)
      ..lineTo(x + d * 4, y + 3)
      ..close();
    g.drawPath(
      beam,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x, y),
          Offset(x + d * w * 0.42, yH + w * 0.42),
          [const Color(0xFFE2FFF0).withValues(alpha: 0.26 * n), const Color(0x00E2FFF0)],
        ),
    );
    g.drawLine(
      Offset(x, y),
      Offset(x, yH + 8),
      Paint()
        ..color = dark
        ..strokeWidth = 2.2,
    );
    _lamp(g, Offset(x, y - 2), 22, 12, n, dark);
  }
}

/// Postes ao longo da reta, diminuindo até o horizonte (Correr).
void paintPoles(Canvas g, Size s, double yH, SkyLook l) {
  final w = s.width, h = s.height, cx = w / 2;
  final dark = mixC(l.ridge, const Color(0xFF0A1414), 0.35);
  for (final k in const [0.105, 0.21, 0.42]) {
    for (final d in const [-1.0, 1.0]) {
      final x = cx + d * w * 1.12 * k, foot = yH + (h - yH) * k * 0.62, tall = w * 1.05 * k;
      g.drawLine(
        Offset(x, foot),
        Offset(x, foot - tall),
        Paint()
          ..color = dark
          ..strokeWidth = math.max(0.7, 5 * k),
      );
      _lamp(g, Offset(x, foot - tall - 10 * k), 46 * k, 20 * k, l.lights, dark);
    }
  }
}

/// Reta de largada em primeira pessoa: seis raias até o ponto de fuga.
void paintStraight(Canvas g, Size s, double yH, SkyLook l) {
  final w = s.width, h = s.height, cx = w / 2, vy = yH + 1;
  final half = w * 0.98;
  double at(double u, double y) => cx + u * half * (y - vy) / (h - vy);
  _mowing(g, w, h, vy, l);
  final n = l.night;
  final bed = Path()
    ..moveTo(at(-0.92, h), h)
    ..lineTo(cx - 1.2, vy)
    ..lineTo(cx + 1.2, vy)
    ..lineTo(at(0.92, h), h)
    ..close();
  g.drawPath(
    bed,
    Paint()
      ..shader = _vertical(vy, h, [
        mixC(mixC(const Color(0xFF0E9F73), l.mist, 0.45), l.grass, 0.25 * n),
        mixC(const Color(0xFF12A87C), const Color(0xFF0A5C47), 0.5 * n),
        mixC(const Color(0xFF1CC794), const Color(0xFF0D7F60), 0.62 * n),
      ], const [0, 0.25, 1]),
  );
  for (var i = 0; i <= 6; i++) {
    final u = -0.92 + i * 1.84 / 6;
    final edge = i == 0 || i == 6;
    final t = edge ? 0.018 : 0.011;
    g.drawPath(
      Path()
        ..moveTo(at(u - t, h), h)
        ..lineTo(cx - 0.25, vy)
        ..lineTo(cx + 0.25, vy)
        ..lineTo(at(u + t, h), h)
        ..close(),
      Paint()..color = Colors.white.withValues(alpha: edge ? 0.95 : 0.78),
    );
  }
  _pool(g, s, vy, l);
}

/// Estrada para o pedal: asfalto, faixa amarela tracejada e acostamento.
void paintRoad(Canvas g, Size s, double yH, SkyLook l) {
  final w = s.width, h = s.height, cx = w / 2, vy = yH + 1;
  final half = w * 0.98;
  double at(double u, double y) => cx + u * half * (y - vy) / (h - vy);
  _mowing(g, w, h, vy, l);
  final n = l.night;
  Path strip(double a, double b) => Path()
    ..moveTo(at(a, h), h)
    ..lineTo(cx + a * 1.3, vy)
    ..lineTo(cx + b * 1.3, vy)
    ..lineTo(at(b, h), h)
    ..close();
  g.drawPath(strip(-0.90, 0.90), Paint()..shader = _vertical(vy, h, [mixC(const Color(0xFF7C8D8B), l.mist, 0.35), mixC(const Color(0xFF55666A), const Color(0xFF17262A), 0.7 * n), mixC(const Color(0xFF3E4F54), const Color(0xFF101C1F), 0.7 * n)], const [0, 0.3, 1]));
  for (final (a, b) in const [(-0.86, -0.835), (0.835, 0.86)]) {
    g.drawPath(strip(a, b), Paint()..color = Colors.white.withValues(alpha: 0.92));
  }
  // Traços centrais: igualmente espaçados na estrada, encurtando ao longe.
  final paint = Paint()..color = const Color(0xFFFFC53D);
  for (var i = 0; i < 14; i++) {
    final z0 = 1 + i * 0.62, z1 = z0 + 0.34;
    final y0 = vy + (h - vy) / z0, y1 = vy + (h - vy) / z1;
    g.drawPath(
      Path()
        ..moveTo(at(-0.016, y0), y0)
        ..lineTo(at(-0.016, y1), y1)
        ..lineTo(at(0.016, y1), y1)
        ..lineTo(at(0.016, y0), y0)
        ..close(),
      paint,
    );
  }
  _pool(g, s, vy, l);
}

/// Pista vista de lado: raias horizontais que abrem perto da câmera.
void paintSideTrack(Canvas g, Size s, double top, SkyLook l, {bool startLine = false}) {
  final h = s.height - top;
  final bed = Rect.fromLTWH(0, top, s.width, h);
  g.drawRect(
    bed,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, top),
        Offset(0, s.height),
        [mixC(const Color(0xFF0E9F73), const Color(0xFF0A5C47), 0.45 * l.night), mixC(const Color(0xFF1CC794), const Color(0xFF0D7F60), 0.55 * l.night)],
      ),
  );
  for (var i = 0; i <= 5; i++) {
    final k = i / 5;
    final y = top + h * (0.02 + 0.98 * k * (0.45 + 0.55 * k));
    g.drawRect(Rect.fromLTWH(0, y, s.width, 1.4 + 3.4 * k), Paint()..color = Colors.white.withValues(alpha: 0.86));
  }
  if (!startLine) return;
  // Linha de largada, inclinada pela perspectiva.
  final x0 = s.width * 0.40, x1 = s.width * 0.22;
  g.drawPath(
    Path()
      ..moveTo(x0, top)
      ..lineTo(x0 + 5, top)
      ..lineTo(x1 + 16, s.height)
      ..lineTo(x1, s.height)
      ..close(),
    Paint()..color = Colors.white,
  );
}

void _mowing(Canvas g, double w, double h, double vy, SkyLook l) {
  for (var i = 0; i < 9; i++) {
    final z0 = 1 / (1 + i * 0.8), z1 = 1 / (1 + (i + 0.5) * 0.8);
    final y0 = vy + (h - vy) * z0, y1 = vy + (h - vy) * z1;
    g.drawRect(Rect.fromLTRB(0, y1, w, y0), Paint()..color = l.grass2.withValues(alpha: 0.34 * (1 - i / 10)));
  }
}

/// Poça de luz dos refletores no chão.
void _pool(Canvas g, Size s, double vy, SkyLook l) {
  if (l.lights < 0.15) return;
  final c = Offset(s.width / 2, vy + (s.height - vy) * 0.42);
  g.drawRect(
    Rect.fromLTRB(0, vy, s.width, s.height),
    Paint()..shader = _halo(c, s.width * 0.62, [const Color(0xFFDCFFEC).withValues(alpha: 0.28 * l.lights), const Color(0x00DCFFEC)]),
  );
}

// ---------------------------------------------------------------------------
// O que se mexe
// ---------------------------------------------------------------------------

void _softOval(Canvas g, Offset c, double w, double h, Color col, double alpha) {
  if (alpha <= 0.01) return;
  g.save();
  g.translate(c.dx, c.dy);
  g.scale(w / 2, h / 2);
  g.drawCircle(
    Offset.zero,
    1,
    Paint()..shader = _halo(Offset.zero, 1, [col.withValues(alpha: alpha), col.withValues(alpha: alpha * 0.45), col.withValues(alpha: 0)], const [0, 0.5, 1]),
  );
  g.restore();
}

/// Nuvens finas deslizando; com o tempo fechado, um teto de nuvens pesadas.
void paintClouds(Canvas g, Size s, double yH, SkyInfo info, double t) {
  final l = info.look;
  final w = s.width, o = info.overcast;
  if (o >= 0.45) {
    for (var i = 0; i < 9; i++) {
      final span = w * 1.9, cw = w * (0.62 + 0.4 * hash01(i + 21));
      final x = (hash01(i + 60) * span + t * (3 + 3 * hash01(i + 31)) * info.wind) % span - w * 0.45;
      final y = yH * (0.02 + 0.44 * hash01(i + 88));
      _softOval(g, Offset(x, y), cw, cw * 0.30, l.mist, l.cloud * (0.55 + 0.35 * hash01(i + 13)));
    }
  }
  for (var i = 0; i < 6; i++) {
    final span = w * 1.7, cw = w * (0.32 + 0.5 * hash01(i + 9));
    final x = (hash01(i + 41) * span + t * (2 + 2.5 * hash01(i + 71)) * info.wind) % span - w * 0.35;
    final y = yH * (0.16 + 0.60 * hash01(i + 77));
    _softOval(g, Offset(x, y), cw, cw * (0.09 + 0.06 * hash01(i + 3)), l.mist, l.cloud * (0.6 + 0.4 * hash01(i + 13)));
  }
}

/// Estrelas que piscam, estrela cadente, aves e vaga-lumes.
void paintLife(Canvas g, Size s, double yH, SkyInfo info, double t, {bool birds = true}) {
  final l = info.look;
  final w = s.width, mo = info.moment;
  final clear = 1 - info.overcast;
  if (l.night > 0.35 && clear > 0.4) {
    final p = Paint();
    for (var i = 0; i < 14; i++) {
      final o = Offset(hash01(i + 700) * w, hash01(i + 730) * yH * 0.66);
      final a = (0.5 + 0.5 * math.sin(t * (0.8 + hash01(i + 760) * 1.6) + i)) * l.night * clear;
      p.color = Colors.white.withValues(alpha: a * 0.95);
      g.drawCircle(o, 1.25, p);
      p.color = Colors.white.withValues(alpha: a * 0.16);
      g.drawCircle(o, 3.6, p);
    }
  }
  if (mo == SkyMoment.night && clear > 0.6) {
    final n = (t / 11).floor();
    final k = (t % 11) / 1.0;
    if (k < 1) {
      final head = Offset(w * (0.12 + hash01(n) * 0.5) + k * 140, yH * (0.12 + hash01(n + 50) * 0.3) + k * 62);
      final tail = head - const Offset(74, 33);
      g.drawLine(
        tail,
        head,
        Paint()
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(tail, head, [const Color(0x00FFFFFF), Colors.white.withValues(alpha: (1 - k) * 0.95)]),
      );
    }
  }
  if (birds && info.rain <= 0 && info.overcast < 0.7) {
    final c = mixC(l.ridge, const Color(0xFF0C1A22), 0.35).withValues(alpha: 0.6);
    if (mo == SkyMoment.sunrise || mo == SkyMoment.day) {
      final k = (t / 46) % 1;
      const v = [(0.0, 0.0), (-13.0, 7.0), (13.0, 8.0), (-27.0, 15.0), (28.0, 16.0)];
      for (final (i, (dx, dy)) in v.indexed) {
        _bird(g, Offset(-60 + k * (w + 120) + dx, yH * 0.62 - k * yH * 0.22 + dy), 5.2, t * 7 + i * 0.7, c);
      }
    } else if (mo == SkyMoment.sunset) {
      final k = (t / 38) % 1;
      const v = [(0.0, 0.0), (20.0, 9.0), (46.0, 3.0)];
      for (final (i, (dx, dy)) in v.indexed) {
        _bird(g, Offset(w + 40 - k * (w + 130) + dx, yH * 0.55 - k * 26 + dy), 5.8, t * 6.4 + i, c);
      }
    }
  }
  if ((mo == SkyMoment.night || mo == SkyMoment.dusk) && info.rain <= 0) {
    for (var i = 0; i < 12; i++) {
      final a = math.max(0.0, math.sin(t * (0.7 + hash01(i + 40)) + i * 2.1)) * (mo == SkyMoment.night ? 0.8 : 0.45);
      if (a < 0.03) continue;
      final right = hash01(i + 810) > 0.5;
      final o = Offset(
        (right ? w * 0.86 : w * 0.02) + hash01(i + 820) * w * 0.12 + math.sin(t * 0.7 + i) * 9,
        yH + 14 + hash01(i + 840) * (s.height - yH) * 0.5 + math.cos(t * 0.9 + i) * 7,
      );
      g.drawCircle(o, 5, Paint()..color = const Color(0xFFE9FF9A).withValues(alpha: 0.18 * a));
      g.drawCircle(o, 1.5, Paint()..color = const Color(0xFFF4FFC4).withValues(alpha: a));
    }
  }
}

void _bird(Canvas g, Offset c, double size, double flap, Color col) {
  final up = math.sin(flap) * size * 0.45;
  g.drawPath(
    Path()
      ..moveTo(c.dx - size, c.dy - up)
      ..quadraticBezierTo(c.dx - size * 0.4, c.dy - size * 0.35 - up * 0.3, c.dx, c.dy)
      ..quadraticBezierTo(c.dx + size * 0.4, c.dy - size * 0.35 - up * 0.3, c.dx + size, c.dy - up),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color = col,
  );
}

/// Neblina, chuva com respingos no chão e relâmpago.
void paintWeather(Canvas g, Size s, double yH, SkyInfo info, double t) {
  final w = s.width, h = s.height;
  if (info.fog > 0) {
    for (var i = 0; i < 6; i++) {
      final span = w * 2.2, cw = w * (0.9 + 0.5 * hash01(i + 15));
      final x = (hash01(i + 25) * span + t * (5 + 4 * hash01(i + 35))) % span - w * 0.6;
      _softOval(g, Offset(x, yH * 0.86 + i * (h - yH) * 0.07), cw, cw * 0.24, const Color(0xFFEFF5F4), 0.42 * info.fog);
    }
  }
  if (info.weather?.kind == WeatherKind.storm) {
    final cyc = (t / 7).floor();
    final k = t % 7 - hash01(cyc + 500) * 5;
    if (k > 0 && k < 0.35) {
      final a = (k < 0.08 ? 1.0 : (k < 0.16 ? 0.3 : (k < 0.22 ? 0.8 : (0.35 - k) / 0.13))).clamp(0.0, 1.0);
      g.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white.withValues(alpha: 0.35 * a));
    }
  }
  if (info.rain > 0) {
    final heavy = info.rain >= 1;
    final drop = Paint()
      ..strokeWidth = heavy ? 1.3 : 0.9
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: heavy ? 0.42 : 0.34);
    final splash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.32);
    final n = (110 * info.rain.clamp(0.0, 1.4)).round().clamp(36, 150);
    final slant = 0.16 * info.wind;
    for (var i = 0; i < n; i++) {
      final speed = (heavy ? 780.0 : 320.0) * (0.75 + hash01(i + 3000) * 0.5);
      final len = (heavy ? 20.0 : 9.0) * (0.7 + hash01(i + 3100) * 0.6);
      final y = (hash01(i + 3200) * h + t * speed) % h;
      final x = (hash01(i + 3300) * (w + 80) + y * slant) % (w + 80) - 40;
      g.drawLine(Offset(x, y), Offset(x + len * slant, y + len), drop);
      final gy = yH + 20 + hash01(i + 3400) * (h - yH - 30);
      if ((y - gy).abs() < 7 && i.isEven) {
        final k = (gy - yH) / (h - yH);
        g.drawOval(Rect.fromCenter(center: Offset(x, gy + 4), width: 5 + 9 * k, height: 1.5 + 3 * k), splash);
      }
    }
  }
}
