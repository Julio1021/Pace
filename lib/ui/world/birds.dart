import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'noise.dart';
import 'sky.dart';
import 'world_paint.dart';

/// Aves do cenário. Cada uma é um corpo com duas asas de duas partes (braço e
/// mão), batidas em três dimensões e projetadas na tela.
enum Bird {
  /// Garça-branca: batida lenta e larga, pescoço recolhido, pernas para trás.
  egret(1.75, 0.52, 0.54),

  /// Guará-vermelho: pescoço esticado, bico curvo e ponta da asa preta.
  ibis(2.7, 0.50, 0.50),

  /// Andorinha: asa fina e recuada, rabo em forquilha.
  swallow(5.2, 0.62, 0.30),

  /// Maritaca: batida curta e ligeira, corpo cheio.
  parakeet(7.4, 0.50, 0.46);

  /// Batidas por segundo, amplitude (radianos) e corda da asa.
  final double beat, lift, chord;
  const Bird(this.beat, this.lift, this.chord);
}

class _Tint {
  final Color top, under, body, bill, leg;
  const _Tint(this.top, this.under, this.body, this.bill, this.leg);
}

_Tint _tint(Bird b, SkyInfo info) {
  final l = info.look;
  Color t(Color c) => Color.from(alpha: 1, red: c.r * l.light.r, green: c.g * l.light.g, blue: c.b * l.light.b);
  // Contra o céu baixo do amanhecer e do pôr do sol elas ficam mais escuras; o
  // vermelho do guará resiste.
  final against = switch (info.moment) { SkyMoment.sunset || SkyMoment.sunrise => 0.30, SkyMoment.dusk || SkyMoment.aurora => 0.55, _ => 0.0 } * (b == Bird.ibis ? 0.40 : 1.0);
  Color s(Color c) => mixC(t(c), mixC(l.ridge, const Color(0xFF101A24), 0.4), against);
  return switch (b) {
    Bird.ibis => _Tint(s(const Color(0xFFEB3426)), s(const Color(0xFFFF7054)), s(const Color(0xFFF03E2C)), s(const Color(0xFF3A1E1C)), s(const Color(0xFFB03C36))),
    Bird.egret => _Tint(s(Colors.white), s(const Color(0xFFA3B6C6)), s(const Color(0xFFF3F6F8)), s(const Color(0xFFF0A92E)), s(const Color(0xFF2B2A2C))),
    Bird.swallow => _Tint(s(const Color(0xFF22344A)), s(const Color(0xFF3B4D61)), s(const Color(0xFF1C2B3E)), s(const Color(0xFF1C2B3E)), s(const Color(0xFF1C2B3E))),
    Bird.parakeet => _Tint(s(const Color(0xFF2F8F4A)), s(const Color(0xFFB9C83A)), s(const Color(0xFF3FA654)), s(const Color(0xFFEBD9B4)), s(const Color(0xFF2F8F4A))),
  };
}

final _fill = Paint();
final _line = Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round;

/// Uma ave em [c], com [span] de ponta a ponta. [phase] é a batida (0 a 1),
/// [turn] o quanto ela vem de frente (radianos), [climb] a inclinação do voo e
/// [glide] de 0 (batendo) a 1 (planando). [left]: voa para a esquerda.
void paintBird(Canvas g, Bird kind, Offset c, double span, double phase, SkyInfo info,
    {double turn = 0.42, double climb = 0, double glide = 0, bool left = false, double alpha = 1}) {
  final tint = _tint(kind, info);
  final r = span / 2, a = phase * 2 * math.pi;
  final amp = kind.lift * (1 - glide * 0.92);
  final inner = 0.10 + glide * 0.10 + amp * math.sin(a), outer = inner * 0.45 + amp * 1.05 * math.sin(a - 1.05) - glide * 0.05;
  final cy = math.cos(turn), sy = math.sin(turn);
  const see = 0.20; // vista um pouco de baixo
  final bob = -0.07 * amp * math.sin(a - 0.4);

  Offset at(double x, double y, double z) => Offset(x * cy + y * sy, -(z + bob) + (y * cy - x * sy) * see);

  Color o(Color k) => alpha >= 1 ? k : k.withValues(alpha: k.a * alpha);
  g.save();
  g.translate(c.dx, c.dy);
  if (left) g.scale(-1, 1);
  if (climb != 0) g.rotate(-climb);
  g.scale(r);

  final swept = switch (kind) { Bird.egret => 0.16, Bird.ibis => 0.22, Bird.swallow => 0.62, Bird.parakeet => 0.34 };
  final ch = kind.chord;
  const l1 = 0.46, l2 = 0.56;
  Path? tip;
  Path wing(double side) {
    Offset w(double x, double d, {double tip = 0}) {
      final y = 0.05 + d * math.cos(inner) + tip * math.cos(outer), z = d * math.sin(inner) + tip * math.sin(outer);
      return at(x, side * y, z);
    }

    final wristX = 0.13, tipX = 0.13 - swept;
    final p = Path()..moveTo(w(0.10, 0).dx, w(0.10, 0).dy);
    final b = w(wristX, l1), e = w(tipX, l1, tip: l2);
    final m1 = w(0.17, l1 * 0.55), m2 = w(wristX - swept * 0.10 + 0.03, l1, tip: l2 * 0.5);
    p.quadraticBezierTo(m1.dx, m1.dy, b.dx, b.dy);
    p.quadraticBezierTo(m2.dx, m2.dy, e.dx, e.dy);
    final n1 = w(tipX - ch * 0.42, l1, tip: l2 * 0.55), n2 = w(wristX - ch * 0.86, l1);
    p.quadraticBezierTo(n1.dx, n1.dy, n2.dx, n2.dy);
    final n3 = w(0.10 - ch * 0.95, l1 * 0.5), n4 = w(0.08 - ch * 0.72, 0);
    p.quadraticBezierTo(n3.dx, n3.dy, n4.dx, n4.dy);
    if (kind == Bird.ibis) {
      // As penas pretas da ponta, entre as duas bordas da asa.
      const t0 = 0.70, t1 = 0.26;
      final from = _along(b, m2, e, t0), to = _along(e, n1, n2, t1), c0 = Offset.lerp(m2, e, t0)!, c1 = Offset.lerp(e, n1, t1)!;
      tip = Path()
        ..moveTo(from.dx, from.dy)
        ..quadraticBezierTo(c0.dx, c0.dy, e.dx, e.dy)
        ..quadraticBezierTo(c1.dx, c1.dy, to.dx, to.dy)
        ..close();
    }
    return p..close();
  }

  void draw(double side, double under) {
    g.drawPath(wing(side), _fill..color = o(mixC(tint.top, tint.under, under)));
    if (tip != null) g.drawPath(tip!, _fill..color = o(const Color(0xFF231418)));
  }

  // Asa de trás primeiro. Erguida, mostra o lado de baixo.
  draw(1, 0.55 + 0.35 * math.sin(a));

  switch (kind) {
    case Bird.egret:
      _line
        ..color = o(tint.leg)
        ..strokeWidth = 0.028;
      g.drawLine(at(-0.20, 0, -0.02), at(-0.66, 0, -0.05), _line);
      final body = Path();
      final tail = at(-0.30, 0, 0.0), back = at(-0.02, 0, 0.085), neck = at(0.24, 0, 0.055), head = at(0.36, 0, 0.075), chin = at(0.34, 0, 0.0), belly = at(0.04, 0, -0.085);
      body
        ..moveTo(tail.dx, tail.dy)
        ..quadraticBezierTo(back.dx, back.dy, neck.dx, neck.dy)
        ..quadraticBezierTo(head.dx - 0.03, head.dy - 0.035, head.dx + 0.02, head.dy + 0.01)
        ..quadraticBezierTo(chin.dx + 0.02, chin.dy, chin.dx - 0.05, chin.dy + 0.03)
        ..quadraticBezierTo(belly.dx, belly.dy, tail.dx, tail.dy)
        ..close();
      g.drawPath(body, _fill..color = o(tint.body));
      final q = at(0.53, 0, 0.045);
      g.drawPath(
        Path()
          ..moveTo(head.dx + 0.01, head.dy - 0.015)
          ..lineTo(q.dx, q.dy)
          ..lineTo(head.dx + 0.01, head.dy + 0.022)
          ..close(),
        _fill..color = o(tint.bill),
      );
    case Bird.ibis:
      _line
        ..color = o(tint.leg)
        ..strokeWidth = 0.026;
      g.drawLine(at(-0.18, 0, -0.02), at(-0.50, 0, -0.04), _line);
      final tail = at(-0.29, 0, 0.01), back = at(-0.04, 0, 0.10), neck = at(0.22, 0, 0.045), head = at(0.45, 0, 0.035), belly = at(0.02, 0, -0.10), throat = at(0.24, 0, -0.03);
      g.drawPath(
        Path()
          ..moveTo(tail.dx, tail.dy)
          ..quadraticBezierTo(back.dx, back.dy, neck.dx, neck.dy)
          ..quadraticBezierTo(head.dx - 0.10, head.dy - 0.012, head.dx, head.dy - 0.036)
          ..lineTo(head.dx, head.dy + 0.036)
          ..quadraticBezierTo(head.dx - 0.10, head.dy + 0.03, throat.dx, throat.dy)
          ..quadraticBezierTo(belly.dx, belly.dy, tail.dx, tail.dy)
          ..close(),
        _fill..color = o(tint.body),
      );
      g.drawCircle(head, 0.044, _fill);
      final q = at(0.64, 0, 0.055), end = at(0.72, 0, -0.055);
      g.drawPath(
        Path()
          ..moveTo(head.dx + 0.03, head.dy)
          ..quadraticBezierTo(q.dx, q.dy, end.dx, end.dy),
        _line
          ..color = o(tint.bill)
          ..strokeWidth = 0.022,
      );
    case Bird.swallow:
      final n = at(0.22, 0, 0.01), t = at(-0.24, 0, 0), u = at(0.0, 0, 0.075), d = at(0.0, 0, -0.075);
      g.drawPath(
        Path()
          ..moveTo(n.dx, n.dy)
          ..quadraticBezierTo(u.dx, u.dy, t.dx, t.dy)
          ..lineTo(t.dx - 0.26, t.dy - 0.09)
          ..lineTo(t.dx - 0.10, t.dy + 0.01)
          ..lineTo(t.dx - 0.25, t.dy + 0.09)
          ..lineTo(t.dx, t.dy + 0.03)
          ..quadraticBezierTo(d.dx, d.dy, n.dx, n.dy)
          ..close(),
        _fill..color = o(tint.body),
      );
    case Bird.parakeet:
      final n = at(0.26, 0, 0.0), t = at(-0.56, 0, 0.0), u = at(0.06, 0, 0.14), d = at(0.04, 0, -0.14);
      g.drawPath(
        Path()
          ..moveTo(n.dx, n.dy)
          ..quadraticBezierTo(u.dx, u.dy, t.dx, t.dy)
          ..quadraticBezierTo(d.dx, d.dy, n.dx, n.dy)
          ..close(),
        _fill..color = o(tint.body),
      );
      g.drawCircle(at(0.20, 0, 0.015), 0.075, _fill);
  }
  draw(-1, 0.25 - 0.25 * math.sin(a));
  g.restore();
}

/// Ponto [t] da curva de [a] a [b] com o controle [c].
Offset _along(Offset a, Offset c, Offset b, double t) => a * ((1 - t) * (1 - t)) + c * (2 * t * (1 - t)) + b * (t * t);

/// O céu tem aves agora? (Nem à noite nem com chuva.)
bool birdsOut(SkyInfo i) => i.rain <= 0 && i.overcast < 0.7 && i.moment != SkyMoment.night;

/// As revoadas de um céu, entre [top] e [bottom]. [size] menor que 1: passam mais longe.
class FlockPainter extends CustomPainter {
  final SkyInfo sky;
  final double top, bottom, size;
  final ValueListenable<double> sec;
  FlockPainter(this.sky, this.top, this.bottom, this.sec, {this.size = 1}) : super(repaint: sec);

  @override
  void paint(Canvas g, Size s) {
    g.save();
    g.clipRect(Offset.zero & s);
    paintFlocks(g, s, sky, sec.value, top: top, bottom: bottom, size: size);
    g.restore();
  }

  @override
  bool shouldRepaint(FlockPainter o) => o.sky != sky || o.top != top || o.bottom != bottom || o.size != size;
}

const _cycle = 41.0;

/// O sol está baixo? É a hora em que os guarás voltam para dormir.
bool _lowSun(SkyInfo i) => i.moment != SkyMoment.day;

/// Revoadas que cruzam a tela entre [top] e [bottom]: guarás ou garças em V,
/// depois um bando ligeiro (maritacas de dia, andorinhas quando o sol está
/// baixo) e, ao longe, uma nuvem de aves sobre a serra.
void paintFlocks(Canvas g, Size s, SkyInfo info, double t, {required double top, required double bottom, double size = 1}) {
  if (!birdsOut(info) || bottom - top < 24) return;
  final w = s.width, h = bottom - top, unit = w / 360;
  // Numa faixa estreita os bandos se achatam, para não subir até o texto.
  final flat = math.min(1.0, h / (104 * unit));
  final round = (t / _cycle).floor(), k = t - round * _cycle;
  final even = round.isEven;

  _farFlock(g, w, top, h, unit, flat, info, t);

  // O V: sempre com alguém na tela quando ela abre.
  const along = 19.0;
  final u = (k + 1.4) / along;
  if (u < 1.10) {
    final kind = even || _lowSun(info) ? Bird.ibis : Bird.egret, span = 28.0 * unit * size;
    final lead = _veePath(u, w, top, h, even);
    final ahead = _veePath(u + 0.01, w, top, h, even);
    final climb = -math.atan2(ahead.dy - lead.dy, (ahead.dx - lead.dx).abs());
    for (var i = 10; i >= 0; i--) {
      final row = (i + 1) ~/ 2, side = i.isOdd ? -1.0 : 1.0;
      final jx = hash01(i + 40) - 0.5, jy = hash01(i + 70) - 0.5;
      final back = row * (1.02 + 0.16 * jx) * span, out = side * row * (0.29 + 0.08 * jy) * span * lerpD(0.55, 1, flat);
      final wob = Offset(2.4 * math.sin(t * 0.7 + i * 1.9), 1.8 * math.sin(t * 0.9 + i * 2.7)) * unit;
      final at = lead + Offset(even ? -back : back, out + row * 0.10 * span) + wob;
      // De vez em quando uma plana por um instante.
      final rest = smooth(0.80, 0.96, math.sin(t * 0.55 + i * 2.1));
      paintBird(g, kind, at, span * (1 - 0.030 * row) * (0.94 + 0.12 * hash01(i + 9)), t * kind.beat * (0.95 + 0.1 * hash01(i + 5)) - row * 0.13, info,
          left: !even, climb: climb * 0.8, glide: rest, turn: 0.40 + 0.10 * jx);
    }
  }

  // Bando ligeiro.
  const from = 21.5, last = 11.5;
  final v = (k - from) / last;
  if (v > -0.05 && v < 1.08) {
    final kind = info.moment == SkyMoment.day ? Bird.parakeet : Bird.swallow;
    final n = kind == Bird.parakeet ? 17 : 26, span = (kind == Bird.parakeet ? 12.5 : 10.5) * unit * math.sqrt(size);
    for (var i = 0; i < n; i++) {
      final lag = 0.13 * hash01(i + 11), x = v - lag;
      final a = _swarmPath(x, w, top, h, even), b = _swarmPath(x + 0.008, w, top, h, even);
      final sway = Offset(
        20 * math.sin(t * (0.9 + 0.5 * hash01(i + 21)) + i * 1.7) + 26 * (hash01(i + 31) - 0.5),
        (12 * math.sin(t * (1.2 + 0.7 * hash01(i + 41)) + i * 2.3) + 30 * (hash01(i + 51) - 0.5)) * flat,
      );
      final d = b - a;
      paintBird(g, kind, a + sway * unit, span * (0.78 + 0.44 * hash01(i + 61)), t * kind.beat * (0.9 + 0.2 * hash01(i + 71)) + hash01(i + 81), info,
          left: d.dx < 0, climb: -math.atan2(d.dy, d.dx.abs()) * 0.9, turn: 0.35 + 0.4 * hash01(i + 91), glide: kind == Bird.swallow ? smooth(0.55, 0.9, math.sin(t * 1.3 + i * 1.1)) : 0);
    }
  }
}

/// Um bando grande e distante: risquinhos escuros que se abrem e se juntam.
void _farFlock(Canvas g, double w, double top, double h, double unit, double flat, SkyInfo info, double t) {
  const cross = 64.0;
  final u = ((t + 17) / cross) % 1, right = ((t + 17) / cross).floor().isEven;
  final p = Path();
  for (var i = 0; i < 48; i++) {
    final a = hash01(i + 201), b = hash01(i + 301), c = hash01(i + 401);
    final k = u - 0.11 * a, swell = 0.72 + 0.28 * math.sin(t * 0.35 + a * 2);
    var x = (-0.10 + k * 1.30) * w + ((b - 0.5) * 84 * swell + 6 * math.sin(t * 0.5 + b * 9)) * unit;
    if (!right) x = w - x;
    final y = top + h * (0.60 + 0.16 * math.sin(k * 8.5)) + ((c - 0.5) * 30 * swell + 4 * math.sin(t * 0.7 + b * 6 + k * 20)) * unit * flat;
    final r = (1.5 + 1.3 * c) * unit, lift = r * (0.10 + 0.60 * math.sin(t * 2 * math.pi * (3.1 + a) + b * 6.28));
    p
      ..moveTo(x - r, y - lift)
      ..quadraticBezierTo(x - r * 0.45, y - lift * 0.8 - r * 0.18, x, y)
      ..quadraticBezierTo(x + r * 0.45, y - lift * 0.8 - r * 0.18, x + r, y - lift);
  }
  g.drawPath(
    p,
    _line
      ..color = mixC(info.look.ridge, const Color(0xFF1A2536), 0.45).withValues(alpha: 0.78)
      ..strokeWidth = 0.68 * unit,
  );
}

Offset _veePath(double u, double w, double top, double h, bool right) {
  final x = -0.10 * w + u * 1.42 * w;
  final y = top + h * (0.60 - 0.42 * u + 0.10 * math.sin(u * 5.2));
  return Offset(right ? x : w - x, y);
}

Offset _swarmPath(double u, double w, double top, double h, bool right) {
  final x = -0.16 * w + u * 1.36 * w + 0.05 * w * math.sin(u * 9);
  final y = top + h * (0.50 + 0.30 * math.sin(u * 5.6 + 0.6) - 0.10 * u);
  return Offset(right ? w - x : x, y);
}

/// Revoada que levanta da margem, [age] segundos depois do susto. Sai de [from]
/// e se abre pelo céu até sumir por cima: guarás e garças se revezam a cada
/// [turn].
void paintTakeoff(Canvas g, Size s, SkyInfo info, Offset from, double age, {int count = 14, int turn = 0}) {
  if (age < 0 || age > 5.2) return;
  final unit = s.width / 360, right = from.dx < s.width * 0.55;
  final kind = turn.isEven || _lowSun(info) ? Bird.ibis : Bird.egret;
  for (var i = count - 1; i >= 0; i--) {
    final a = age - 0.55 * hash01(i + 3);
    if (a <= 0) continue;
    final k = a / 3.9;
    if (k > 1.15) continue;
    final spread = hash01(i + 17) - 0.5, up = 0.72 + 0.5 * hash01(i + 27);
    final e = k * k * (1.6 - 0.6 * k); // arranca devagar e embala
    final x = from.dx + (hash01(i + 7) - 0.5) * 70 * unit + (right ? 1 : -1) * e * s.width * (0.62 + 0.5 * hash01(i + 37)) + spread * 60 * unit * k;
    final y = from.dy - (hash01(i + 57)) * 10 * unit - (from.dy + 60) * up * (1 - math.pow(1 - k.clamp(0.0, 1.0), 1.7)) + 8 * unit * math.sin(a * 2 + i);
    final span = lerpD(34, 17, smooth(0, 1, k)) * unit * (0.86 + 0.28 * hash01(i + 47));
    final beat = kind.beat * lerpD(1.9, 1.15, smooth(0, 0.6, k));
    paintBird(g, kind, Offset(x, y), span, a * beat + hash01(i + 67), info,
        left: !right, climb: lerpD(0.75, 0.22, smooth(0, 0.8, k)), turn: 0.30 + 0.35 * hash01(i + 77), alpha: smooth(0, 0.10, k));
  }
}

/// Borboletas sobre as flores: azul-seda e amarelas, só com o dia claro.
void paintButterfly(Canvas g, Offset home, double unit, double t, int seed, SkyLook l) {
  if (l.night > 0.05) return;
  final blue = seed.isEven;
  final x = home.dx + unit * (17 * math.sin(t * 0.43 + seed) + 8 * math.sin(t * 1.1 + seed * 2.1));
  final y = home.dy + unit * (8 * math.sin(t * 0.71 + seed * 1.3) + 3.5 * math.sin(t * 2.3 + seed));
  final open = 0.18 + 0.82 * math.sin(t * (blue ? 7.5 : 11) + seed).abs();
  final c = blue ? const Color(0xFF2F8BE6) : const Color(0xFFFFC93C), edge = blue ? const Color(0xFF14213A) : const Color(0xFFB9781C);
  g.save();
  g.translate(x, y);
  g.rotate(0.35 * math.sin(t * 0.9 + seed));
  g.scale(unit * (blue ? 1.0 : 0.72));
  for (final d in const [-1.0, 1.0]) {
    g.save();
    g.scale(d * open, 1);
    final up = Path()
      ..moveTo(0, 0)
      ..cubicTo(1.5, -5.4, 6.4, -6.2, 6.6, -3.0)
      ..cubicTo(6.7, -0.8, 2.6, 0.6, 0, 0.4)
      ..close();
    final low = Path()
      ..moveTo(0, 0.2)
      ..cubicTo(3.4, 0.2, 5.4, 2.0, 4.0, 4.0)
      ..cubicTo(2.8, 5.4, 0.8, 3.0, 0, 1.2)
      ..close();
    for (final p in [low, up]) {
      g.drawPath(p, _fill..color = c);
      g.drawPath(
        p,
        _line
          ..color = edge
          ..strokeWidth = 0.7,
      );
    }
    g.restore();
  }
  g.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-0.45, -2.2, 0.9, 5), const Radius.circular(0.5)), _fill..color = edge);
  g.restore();
}

/// Reflexo de quem corre na trilha: [body] desenha a figura de pé em (0, 0);
/// ela aparece de cabeça para baixo na água, da linha [shore] para baixo,
/// partida pelas ondas. [size] é a altura da figura em pontos.
void paintBodyMirror(Canvas g, {required Offset feet, required double size, required double shore, required double depth, required double sec, required SkyLook look, required void Function(Canvas g) body}) {
  final w = size * 1.5, h = size * 1.12;
  if (depth <= 4 || w < 4) return;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..translate(w / 2, h);
  body(c);
  final pic = rec.endRecording();
  final ui.Image im;
  try {
    im = pic.toImageSync(w.ceil(), h.ceil());
  } catch (_) {
    return;
  } finally {
    pic.dispose();
  }
  final p = Paint()..filterQuality = FilterQuality.low;
  const step = 2.0;
  for (var y = 0.0; y < depth; y += step) {
    final up = shore + y - feet.dy; // altura refletida nesta linha
    if (up < 0) continue;
    if (up > h) break;
    final f = 1 - y / depth;
    p.color = Color.fromRGBO(0, 0, 0, 0.46 * f * f * (1 - 0.35 * look.night));
    final amp = 0.8 + 4.2 * y / depth;
    final dx = amp * (math.sin(y * 0.34 / (0.35 + y / depth) + sec * 2.3) + 0.5 * math.sin(y * 0.81 + sec * 3.4));
    final src = Rect.fromLTWH(0, h - up - step, im.width.toDouble(), step + 0.6);
    g.drawImageRect(im, src, Rect.fromLTWH(feet.dx - w / 2 + dx, shore + y, im.width.toDouble(), step + 0.6), p);
  }
  im.dispose();
}
