import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../services/weather.dart';
import 'noise.dart';
import 'sky.dart';

/// Peças do cenário do PACE: o céu da hora, a Serra no horizonte e o campo no
/// pé dela. Cada função pinta uma camada; as telas combinam as que precisam. A
/// rua e o parque ficam em hood.dart.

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

/// Estrelas que piscam, estrela cadente e aves.
void paintSkyLife(Canvas g, Size s, double yH, SkyInfo info, double t, {bool birds = true}) {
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
}

/// Vaga-lumes perto do chão, ao anoitecer.
void paintFireflies(Canvas g, Size s, double yH, SkyInfo info, double t) {
  final w = s.width, mo = info.moment;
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
