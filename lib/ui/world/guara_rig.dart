import 'dart:math' as math;
import 'dart:ui';

/// O Guará articulado.
///
/// O rosto é o do desenho aprovado do mascote; o corpo tem juntas (quadril,
/// joelho, tornozelo, ombro e cotovelo), então toda pose é só um conjunto de
/// ângulos, e uma pose pode virar outra aos poucos.
///
/// Unidades do desenho: o chão é y = 0, para cima é negativo, e ele mede
/// cerca de 160 da sola à ponta da orelha.

const _tau = math.pi * 2;
const _deg = math.pi / 180;

enum GuaraFace { calm, happy, sleep }

/// Ângulos em graus. Pernas: (quadril, joelho, pé). Braços: (ombro, cotovelo,
/// alongamento). Zero aponta para baixo; positivo, para a frente.
class GuaraState {
  final double lean, air, tail, wag, head, ear, flutter;
  final (double, double, double) nearLeg, farLeg, nearArm, farArm;
  final GuaraFace face;
  final bool blink, medal;

  const GuaraState({
    this.lean = 4,
    this.air = 0,
    this.nearLeg = (7, 8, 0),
    this.farLeg = (-9, 8, 0),
    this.nearArm = (-2, 22, 1),
    this.farArm = (10, 20, 1),
    this.tail = 18,
    this.wag = 0,
    this.head = 0,
    this.ear = 0,
    this.flutter = 0,
    this.face = GuaraFace.calm,
    this.blink = false,
    this.medal = false,
  });

  static GuaraState lerp(GuaraState a, GuaraState b, double t) {
    double d(double x, double y) => x + (y - x) * t;
    (double, double, double) v((double, double, double) x, (double, double, double) y) =>
        (d(x.$1, y.$1), d(x.$2, y.$2), d(x.$3, y.$3));
    final late = t >= 0.5;
    return GuaraState(
      lean: d(a.lean, b.lean),
      air: d(a.air, b.air),
      nearLeg: v(a.nearLeg, b.nearLeg),
      farLeg: v(a.farLeg, b.farLeg),
      nearArm: v(a.nearArm, b.nearArm),
      farArm: v(a.farArm, b.farArm),
      tail: d(a.tail, b.tail),
      wag: d(a.wag, b.wag),
      head: d(a.head, b.head),
      ear: d(a.ear, b.ear),
      flutter: d(a.flutter, b.flutter),
      face: late ? b.face : a.face,
      blink: late ? b.blink : a.blink,
      medal: late ? b.medal : a.medal,
    );
  }

  // Ciclo da corrida: (fração do ciclo, graus). 0 é o pé tocando o chão.
  static const _hip = [(0.0, 30.0), (0.15, 6.0), (0.34, -26.0), (0.48, -16.0), (0.66, 24.0), (0.84, 48.0)];
  static const _knee = [(0.0, 14.0), (0.14, 36.0), (0.34, 10.0), (0.50, 80.0), (0.64, 116.0), (0.80, 78.0), (0.92, 22.0)];
  static const _foot = [(0.0, -10.0), (0.10, 0.0), (0.24, 8.0), (0.34, 42.0), (0.50, 52.0), (0.72, 16.0), (0.90, -16.0)];

  /// Interpola uma curva que se repete a cada ciclo.
  static double _cycle(List<(double, double)> k, double t0) {
    final t = t0 - t0.floorToDouble();
    final n = k.length;
    var i = -1;
    for (var j = 0; j < n; j++) {
      if (t >= k[j].$1) i = j;
    }
    (double, double) at(int q) {
      final w = (q / n).floor();
      final p = k[q - w * n];
      return (p.$1 + w, p.$2);
    }

    final a = at(i - 1), b = at(i), c = at(i + 1), d = at(i + 2);
    final h = c.$1 - b.$1, u = (t - b.$1) / h;
    final m1 = (c.$2 - a.$2) / (c.$1 - a.$1) * h, m2 = (d.$2 - b.$2) / (d.$1 - b.$1) * h;
    final u2 = u * u, u3 = u2 * u;
    return (2 * u3 - 3 * u2 + 1) * b.$2 + (u3 - 2 * u2 + u) * m1 + (-2 * u3 + 3 * u2) * c.$2 + (u3 - u2) * m2;
  }

  /// Correndo; [t] anda 1 por ciclo completo (duas passadas).
  factory GuaraState.run(double t) {
    final o = t + 0.5;
    final s = math.sin(t * 2 * _tau);
    return GuaraState(
      lean: 15,
      air: math.max(0, math.sin((t * 2 - 0.72) * _tau)) * 9,
      nearLeg: (_cycle(_hip, t), _cycle(_knee, t), _cycle(_foot, t)),
      farLeg: (_cycle(_hip, o), _cycle(_knee, o), _cycle(_foot, o)),
      nearArm: (-_cycle(_hip, t) * 0.95 + 6, 82 + 14 * math.sin(t * _tau), 1),
      farArm: (-_cycle(_hip, o) * 0.95 + 6, 82 + 14 * math.sin(o * _tau), 1),
      tail: -6,
      wag: s,
      head: s * 1.6,
      ear: -7 + 5 * math.sin(t * 2 * _tau + 0.8),
      flutter: s,
    );
  }

  /// Parado, respirando e piscando de vez em quando.
  factory GuaraState.idle(double t) {
    final s = math.sin(t * _tau), s2 = math.sin(t * 2 * _tau);
    final f = t - t.floorToDouble();
    return GuaraState(
      nearArm: (-2 + 2 * s, 22, 1),
      farArm: (10 - 1.5 * s, 20, 1),
      tail: 20 + 5 * s2,
      wag: 0.4 * math.sin(t * 2 * _tau + 1),
      head: 1.2 * s,
      flutter: 0.25 * s2,
      blink: f > 0.94,
    );
  }

  /// Acenando com o braço para o alto.
  factory GuaraState.wave(double t) {
    final s = math.sin(t * 2 * _tau);
    final i = GuaraState.idle(t);
    return GuaraState(
      lean: 3,
      nearArm: (-142 + 3 * s, -8 - 24 * s, 1.24),
      farArm: i.farArm,
      tail: i.tail,
      wag: i.wag,
      head: 4,
      flutter: i.flutter,
      face: GuaraFace.happy,
    );
  }

  /// Pulando de alegria, com a medalha no peito.
  factory GuaraState.celebrate(double t, {bool medal = true}) {
    final u = (t * 2) - (t * 2).floorToDouble();
    final h = math.sin(u * math.pi);
    return GuaraState(
      lean: 0,
      air: h * 20,
      nearLeg: (12 + 16 * h, 14 + 44 * h, 20 * h),
      farLeg: (-14 - 14 * h, 14 + 36 * h, 30 * h),
      nearArm: (-146 + 8 * h, -10, 1.26),
      farArm: (138 - 6 * h, 16, 1.62),
      tail: 24 + 14 * h,
      head: -4,
      ear: -10 * h,
      flutter: h,
      face: GuaraFace.happy,
      medal: medal,
    );
  }

  /// Agachado na linha de largada.
  factory GuaraState.ready(double t) {
    final s = math.sin(t * _tau);
    return GuaraState(
      lean: 44,
      nearLeg: const (58, 92, -6),
      farLeg: const (-18, 52, 34),
      nearArm: const (34, 30, 1),
      farArm: const (8, 10, 1),
      tail: -14,
      wag: 0.5 * s,
      head: 22 + 1.5 * s,
      ear: -4,
      flutter: 0.3 * s,
    );
  }

  /// Alongando a coxa, segurando o pé.
  factory GuaraState.stretch(double t) {
    final s = math.sin(t * _tau);
    return GuaraState(
      lean: 2,
      nearLeg: (-10, 138 + 3 * s, 96),
      farLeg: const (2, 4, 0),
      nearArm: const (-32, -6, 1),
      farArm: (84, 10 + 4 * s, 1),
      tail: 16,
      wag: 0.3 * s,
      head: -2,
      face: GuaraFace.happy,
    );
  }
}

class _C {
  static const fur = Color(0xFFE8762E);
  static const furFar = Color(0xFFC4591B);
  static const cream = Color(0xFFFDF3E7);
  static const black = Color(0xFF1F1A17);
  static const blackFar = Color(0xFF3D312A);
  static const mint = Color(0xFF2DD4A0);
  static const mintFar = Color(0xFF14A67A);
  static const mane = Color(0xFF2A211C);
  static const white = Color(0xFFFFFFFF);
}

const _thigh = 30.0, _shin = 31.0, _legW = 9.6;

double _legReach((double, double, double) l) {
  final a = l.$1 * _deg, b = a - l.$2 * _deg, r = l.$3 * _deg;
  final ankle = math.cos(a) * _thigh + math.cos(b) * _shin;
  final heel = -9.6 * math.sin(r) + 8 * math.cos(r);
  final toe = 18.4 * math.sin(r) + 8 * math.cos(r);
  return ankle + 1 + math.max(heel, toe);
}

Paint _fill(Color c) => Paint()..color = c;

Paint _line(Color c, double w) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

Offset _bone(Canvas g, double x0, double y0, double a1, double l1, double a2, double l2, double w, Color col, Color? top) {
  final s1 = math.sin(a1), c1 = math.cos(a1);
  final kx = x0 + s1 * l1, ky = y0 + c1 * l1;
  final ex = kx + math.sin(a2) * l2, ey = ky + math.cos(a2) * l2;
  g.drawPath(
    Path()
      ..moveTo(x0 + s1 * l1 * 0.25, y0 + c1 * l1 * 0.25)
      ..lineTo(kx, ky)
      ..lineTo(ex, ey),
    _line(col, w),
  );
  if (top != null) {
    // Coxa laranja afinando até o joelho; dali para baixo, a "meia" preta.
    final nx = c1, ny = -s1;
    final w0 = w * 0.9, w1 = w * 0.36, wm = w * 0.62;
    final mx = x0 + s1 * l1 * 0.64, my = y0 + c1 * l1 * 0.64;
    final tx = s1 * 5, ty = c1 * 5;
    final p = _fill(top);
    g.drawCircle(Offset(x0, y0), w0, p);
    g.drawPath(
      Path()
        ..moveTo(x0 + nx * w0, y0 + ny * w0)
        ..quadraticBezierTo(mx + nx * wm, my + ny * wm, mx + nx * w1 + tx, my + ny * w1 + ty)
        ..lineTo(mx - nx * w1 + tx, my - ny * w1 + ty)
        ..quadraticBezierTo(mx - nx * wm, my - ny * wm, x0 - nx * w0, y0 - ny * w0)
        ..close(),
      p,
    );
  }
  return Offset(ex, ey);
}

final _shoeUpper = Path()
  ..moveTo(-8, -6)
  ..quadraticBezierTo(-9.5, 2, -8.5, 5)
  ..lineTo(16, 5)
  ..quadraticBezierTo(18.5, 1, 14.5, -0.8)
  ..quadraticBezierTo(8, -2.4, 5.5, -7)
  ..quadraticBezierTo(0, -4.8, -8, -6)
  ..close();
final _shoeStripe = Path()
  ..moveTo(-3, 2)
  ..quadraticBezierTo(3, 1.6, 7.5, -2.6);

void _shoe(Canvas g, double x, double y, double rot, Color upper, Color sole) {
  g.save();
  g.translate(x, y);
  g.rotate(rot);
  g.drawPath(_shoeUpper, _fill(upper));
  g.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-9.6, 3.8, 28, 4.2), const Radius.circular(2.1)), _fill(sole));
  g.drawPath(_shoeStripe, _line(const Color(0xE6FFFFFF), 1.7));
  g.restore();
}

Path _poly(List<double> v) {
  final p = Path()..moveTo(v[0], v[1]);
  for (var i = 2; i < v.length; i += 2) {
    p.lineTo(v[i], v[i + 1]);
  }
  return p..close();
}

final _earL = _poly([-6, 22, -14, -18, 8, 6]);
final _earLIn = _poly([-9, 14, -12, -8, 2, 6]);
final _earR = _poly([22, 20, 34, -16, 38, 14]);
final _earRIn = _poly([26, 14, 33, -6, 34, 12]);
final _muzzle = Path()
  ..moveTo(14, 40)
  ..quadraticBezierTo(34, 38, 50, 46)
  ..quadraticBezierTo(46, 56, 30, 56)
  ..quadraticBezierTo(16, 54, 14, 40)
  ..close();
final _jaw = Path()
  ..moveTo(-8, 46)
  ..quadraticBezierTo(14, 62, 34, 58)
  ..close();
final _smile = Path()
  ..moveTo(30, 52)
  ..quadraticBezierTo(36, 57, 42, 52);
final _mouth = Path()
  ..moveTo(28, 50)
  ..quadraticBezierTo(36, 62, 44, 50)
  ..close();
final _tongue = Path()
  ..moveTo(31, 54)
  ..quadraticBezierTo(36, 59, 41, 54)
  ..close();

Path _arcEye(double x, double y, double h) => Path()
  ..moveTo(x, y)
  ..relativeQuadraticBezierTo(5, h, 10, 0);

/// Só a cabeça, no sistema de coordenadas do desenho aprovado
/// (caixa de −26,−22 a 54,58).
void paintGuaraHead(Canvas g, {double ear = 0, double flutter = 0, GuaraFace face = GuaraFace.calm, bool blink = false}) {
  void drawEar(Path out, Path inn, double px, double py, double rot) {
    g.save();
    g.translate(px, py);
    g.rotate(rot * _deg);
    g.translate(-px, -py);
    g.drawPath(out, _fill(_C.fur));
    g.drawPath(inn, _fill(_C.cream.withValues(alpha: 0.85)));
    g.restore();
  }

  final f = flutter;
  g.drawPath(
    Path()
      ..moveTo(-10, 19)
      ..quadraticBezierTo(-22, 14 + f * 4, -34, 18 + f * 9)
      ..quadraticBezierTo(-24, 22 + f * 5, -10, 23)
      ..close(),
    _fill(_C.mintFar),
  );
  g.drawPath(
    Path()
      ..moveTo(-10, 18)
      ..quadraticBezierTo(-21, 20 - f * 4, -31, 29 - f * 8)
      ..quadraticBezierTo(-20, 27 - f * 3, -9, 23)
      ..close(),
    _fill(_C.mint),
  );
  drawEar(_earL, _earLIn, 0, 16, ear);
  drawEar(_earR, _earRIn, 30, 16, ear * 0.8);
  g.drawOval(const Rect.fromLTRB(-12, 12, 40, 56), _fill(_C.fur));
  g.drawPath(_muzzle, _fill(_C.cream));
  g.drawPath(_jaw, _fill(_C.cream));
  g.drawOval(const Rect.fromLTRB(45, 43, 55, 51), _fill(_C.black));
  g.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-12, 16, 52, 8), const Radius.circular(4)), _fill(_C.mint));
  switch (face) {
    case GuaraFace.happy:
      final p = _line(_C.black, 2.8);
      g.drawPath(_arcEye(5, 33, -6), p);
      g.drawPath(_arcEye(21, 33, -6), p);
      g.drawPath(_mouth, _fill(_C.black));
      g.drawPath(_tongue, _fill(const Color(0xFFFF7A8A)));
    case GuaraFace.sleep:
      final p = _line(_C.black, 2.8);
      g.drawPath(_arcEye(5, 32, 5), p);
      g.drawPath(_arcEye(21, 32, 5), p);
      g.drawPath(
        Path()
          ..moveTo(31, 52)
          ..quadraticBezierTo(36, 55, 41, 52),
        _line(_C.black, 2.3),
      );
    case GuaraFace.calm:
      for (final x in const [10.0, 26.0]) {
        g.drawOval(Rect.fromCenter(center: Offset(x, 32), width: 8, height: blink ? 1.6 : 11), _fill(_C.black));
        if (!blink) g.drawCircle(Offset(x + 1.5, 30), 1.6, _fill(_C.white));
      }
      g.drawPath(_smile, _line(_C.black, 2.5));
  }
}

final _torso = Path()
  ..moveTo(-14, 2)
  ..cubicTo(-19, -14, -18, -34, -10, -44)
  ..cubicTo(-4, -52, 12, -51, 16, -42)
  ..cubicTo(22, -28, 19, -6, 11, 5)
  ..cubicTo(4, 12, -9, 11, -14, 2)
  ..close();
final _chest = Path()
  ..moveTo(16.5, -41)
  ..cubicTo(22, -28, 19.5, -8, 12, 3)
  ..cubicTo(6, -4, 3, -26, 8, -42)
  ..close();
final _maneShape = Path()
  ..moveTo(-3, -54)
  ..cubicTo(-15, -50, -20, -36, -18.5, -24)
  ..lineTo(-14.6, -28)
  ..lineTo(-13.5, -20)
  ..lineTo(-9.6, -28.5)
  ..lineTo(-6, -23)
  ..cubicTo(-4, -32, 1, -42, 5, -50)
  ..close();

/// Desenha o Guará com os pés em (0, 0). [shadow] nulo tira a sombra.
void paintGuara(Canvas g, GuaraState p, {Color? shadow = const Color(0x3806201A)}) {
  final hy = -math.max(_legReach(p.nearLeg), _legReach(p.farLeg)) - p.air;
  final lean = p.lean * _deg;
  final sx = math.sin(lean) * 39, sy = hy - math.cos(lean) * 39;
  if (shadow != null) {
    g.drawOval(Rect.fromCenter(center: const Offset(4, 0), width: 60 - p.air * 1.4, height: 10 - p.air * 0.24), _fill(shadow));
  }

  void arm((double, double, double) a, Color col, double dx) {
    final s = a.$1 * _deg;
    final end = _bone(g, sx - 3 + dx, sy + 7, s, 19 * a.$3, s + a.$2 * _deg, 18 * a.$3, 8.2, col, null);
    g.drawCircle(end, 5.2, _fill(col));
  }

  void leg((double, double, double) l, Color col, Color top, Color upper, Color sole, double dx) {
    final a = l.$1 * _deg;
    final end = _bone(g, -1 + dx, hy, a, _thigh, a - l.$2 * _deg, _shin, _legW, col, top);
    _shoe(g, end.dx, end.dy + 1, l.$3 * _deg, upper, sole);
  }

  arm(p.farArm, _C.blackFar, 4);
  leg(p.farLeg, _C.blackFar, _C.furFar, _C.mintFar, const Color(0xFFD9E7E1), 3);

  // Cauda.
  final w = p.wag;
  g.save();
  g.translate(-9, hy - 9);
  g.rotate((p.tail + w * 7) * _deg);
  g.drawPath(
    Path()
      ..moveTo(4, -6)
      ..cubicTo(-14, -10, -28, -12 + w * 3, -44, -24 + w * 6)
      ..cubicTo(-42, -6 + w * 4, -26, 10, 2, 9)
      ..close(),
    _fill(_C.fur),
  );
  g.drawPath(
    Path()
      ..moveTo(-44, -24 + w * 6)
      ..cubicTo(-37, -20.5 + w * 5, -33, -17 + w * 4.5, -29.5, -15.6 + w * 4)
      ..quadraticBezierTo(-31, -8 + w * 3, -35.5, -4.6 + w * 3)
      ..cubicTo(-41, -10 + w * 4, -43, -16 + w * 5, -44, -24 + w * 6)
      ..close(),
    _fill(_C.white),
  );
  g.restore();

  // Tronco, peito e crina.
  g.save();
  g.translate(0, hy);
  g.rotate(lean);
  g.drawPath(_torso, _fill(_C.fur));
  g.drawPath(_chest, _fill(_C.cream));
  g.drawPath(_maneShape, _fill(_C.mane));
  if (p.medal) {
    g.drawPath(
      Path()
        ..moveTo(-2, -45)
        ..lineTo(11, -24)
        ..lineTo(16, -44),
      _line(const Color(0xFF0F9E76), 4.2)..strokeCap = StrokeCap.butt,
    );
    g.drawCircle(const Offset(11.5, -18), 8, _fill(const Color(0xFFFFC53D)));
    g.drawCircle(const Offset(11.5, -18), 5.6, _line(const Color(0xFFD99A00), 1.8));
  }
  g.restore();

  leg(p.nearLeg, _C.black, _C.fur, _C.mint, _C.white, 0);

  g.save();
  g.translate(sx + 3, sy - 6);
  g.rotate(p.head * _deg);
  g.translate(-8, -52);
  paintGuaraHead(g, ear: p.ear, flutter: p.flutter, face: p.face, blink: p.blink);
  g.restore();

  arm(p.nearArm, _C.black, 0);
}

/// Guará dormindo, enrolado no chão. [t] anda 1 por respiração.
void paintGuaraAsleep(Canvas g, double t, {Color? shadow = const Color(0x3306201A), Color z = const Color(0xFF8AA39A)}) {
  final br = math.sin(t * _tau) * 1.4;
  if (shadow != null) g.drawOval(const Rect.fromLTRB(-70, -6, 78, 6), _fill(shadow));
  g.drawPath(
    Path()
      ..moveTo(-46, -10)
      ..cubicTo(-82, -8, -86, -34, -66, -46)
      ..cubicTo(-66, -32, -58, -26, -40, -28)
      ..close(),
    _fill(_C.fur),
  );
  g.drawPath(
    Path()
      ..moveTo(-66, -46)
      ..cubicTo(-74, -41, -79, -34, -79.5, -26.5)
      ..quadraticBezierTo(-72, -30, -65.6, -34)
      ..quadraticBezierTo(-66, -40, -66, -46)
      ..close(),
    _fill(_C.white),
  );
  g.drawPath(
    Path()
      ..moveTo(-54, -4)
      ..cubicTo(-66, -30 - br, -40, -52 - br * 1.6, -8, -50 - br * 1.6)
      ..cubicTo(20, -49 - br, 42, -34, 44, -14)
      ..quadraticBezierTo(45, -3, 34, -2)
      ..lineTo(-46, -2)
      ..quadraticBezierTo(-52, -2, -54, -4)
      ..close(),
    _fill(_C.fur),
  );
  g.drawPath(
    Path()
      ..moveTo(-14, -50 - br * 1.6)
      ..cubicTo(4, -56 - br * 1.5, 26, -50 - br, 34, -38)
      ..lineTo(25, -37)
      ..lineTo(23, -31)
      ..lineTo(15, -37)
      ..lineTo(9, -32.5)
      ..lineTo(3, -40)
      ..lineTo(-4, -38)
      ..close(),
    _fill(_C.mane),
  );
  g.save();
  g.translate(-32, -15);
  g.rotate(-0.25);
  g.drawOval(const Rect.fromLTRB(-17, -14, 17, 14), _fill(_C.furFar));
  g.restore();
  g.drawLine(const Offset(-30, -7), const Offset(-8, -6), _line(_C.black, 9.6));
  _shoe(g, 2, -7.6, 0, _C.mint, _C.white);
  g.drawLine(const Offset(30, -9), const Offset(70, -5), _line(_C.blackFar, 8.6));
  g.save();
  g.translate(34, -60 + br * 0.3);
  g.rotate(0.10);
  paintGuaraHead(g, ear: -14 + br * 2, flutter: -0.6, face: GuaraFace.sleep);
  g.restore();
  g.drawLine(const Offset(26, -5), const Offset(60, -4), _line(_C.black, 8.6));

  // "zz" subindo devagar.
  for (var i = 0; i < 2; i++) {
    final k = (t + i * 0.5) - (t + i * 0.5).floorToDouble();
    final s = 5.0 + 5.0 * k;
    final o = Offset(88 + 8 * math.sin(k * 5), -78 - 34 * k);
    g.drawPath(
      Path()
        ..moveTo(o.dx, o.dy)
        ..relativeLineTo(s, 0)
        ..relativeLineTo(-s, s * 1.15)
        ..relativeLineTo(s, 0),
      _line(z.withValues(alpha: math.sin(k * math.pi).clamp(0.0, 1.0)), 2.4),
    );
  }
}
