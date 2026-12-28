import 'dart:math' as math;
import 'dart:ui';

/// O Guará articulado.
///
/// Lobo-guará corredor: orelhas grandes, focinho escuro, crina e "meias" pretas,
/// faixa na testa, camiseta, shorts e a cauda peluda caída para trás. O corpo tem
/// juntas (quadril, joelho, tornozelo, ombro e cotovelo), então toda pose é só um
/// conjunto de ângulos, e uma pose pode virar outra aos poucos.
///
/// Unidades do desenho: o chão é y = 0, para cima é negativo, e ele mede
/// cerca de 185 da sola à ponta da orelha.

const _tau = math.pi * 2;
const _deg = math.pi / 180;

enum GuaraFace { calm, happy, sleep }

/// Ângulos em graus. Pernas: (quadril, joelho, pé). Braços: (ombro, cotovelo,
/// alongamento). Zero aponta para baixo; positivo, para a frente.
///
/// Cauda: [tail] é para onde ela sai (0 = reta para trás, negativo = caída) e
/// [curl] quanto a ponta sobe até o fim. Ela sai sempre caída, nunca de pé.
class GuaraState {
  final double lean, air, tail, curl, wag, head, ear, flutter;
  final (double, double, double) nearLeg, farLeg, nearArm, farArm;
  final GuaraFace face;

  /// [open]: mão da frente aberta (aceno).
  final bool blink, medal, open;

  const GuaraState({
    this.lean = 2,
    this.air = 0,
    this.nearLeg = (5, 6, 0),
    this.farLeg = (-8, 6, 0),
    this.nearArm = (-54, 104, 1),
    this.farArm = (-30, 70, 1),
    this.tail = -74,
    this.curl = 96,
    this.wag = 0,
    this.head = 0,
    this.ear = 0,
    this.flutter = 0,
    this.face = GuaraFace.calm,
    this.blink = false,
    this.medal = false,
    this.open = false,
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
      curl: d(a.curl, b.curl),
      wag: d(a.wag, b.wag),
      head: d(a.head, b.head),
      ear: d(a.ear, b.ear),
      flutter: d(a.flutter, b.flutter),
      face: late ? b.face : a.face,
      blink: late ? b.blink : a.blink,
      medal: late ? b.medal : a.medal,
      open: late ? b.open : a.open,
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
      lean: 13,
      air: math.max(0, math.sin((t * 2 - 0.72) * _tau)) * 9,
      nearLeg: (_cycle(_hip, t), _cycle(_knee, t), _cycle(_foot, t)),
      farLeg: (_cycle(_hip, o), _cycle(_knee, o), _cycle(_foot, o)),
      nearArm: (-_cycle(_hip, t) * 0.95 + 6, 82 + 14 * math.sin(t * _tau), 1),
      farArm: (-_cycle(_hip, o) * 0.95 + 6, 82 + 14 * math.sin(o * _tau), 1),
      tail: -20 + 4 * math.sin(t * 2 * _tau + 0.6),
      curl: 26 + 10 * s,
      wag: s,
      head: s * 1.6,
      ear: -7 + 5 * math.sin(t * 2 * _tau + 0.8),
      flutter: s,
    );
  }

  /// Parado, mãos na cintura, respirando e piscando de vez em quando.
  factory GuaraState.idle(double t) {
    final s = math.sin(t * _tau), s2 = math.sin(t * 2 * _tau);
    final f = t - t.floorToDouble();
    return GuaraState(
      nearArm: (-54 + 1.5 * s, 104, 1),
      farArm: (-30 - 1.5 * s, 70, 1),
      tail: -74 + 3 * s,
      curl: 96 + 8 * math.sin(t * _tau + 1),
      wag: 0.35 * math.sin(t * 2 * _tau + 1),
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
      lean: 1,
      nearArm: (-146 + 3 * s, -10 - 24 * s, 1.12),
      farArm: i.farArm,
      tail: i.tail,
      curl: i.curl,
      wag: i.wag,
      head: 4,
      flutter: i.flutter,
      face: GuaraFace.happy,
      open: true,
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
      nearArm: (-150 + 8 * h, -14, 1.14),
      farArm: (134 - 6 * h, 10, 1.55),
      tail: -40 + 10 * h,
      curl: 70 + 16 * h,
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
      lean: 38,
      nearLeg: const (56, 86, -2),
      farLeg: const (-24, 46, 30),
      nearArm: (-52 + 2 * s, 84, 1),
      farArm: (58 - 2 * s, 78, 1),
      tail: -26,
      curl: 40,
      wag: 0.5 * s,
      head: 20 + 1.5 * s,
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
      tail: -70,
      curl: 88,
      wag: 0.3 * s,
      head: -2,
      face: GuaraFace.happy,
    );
  }
}

/// Cores do Guará; o lado de lá do corpo usa os tons "Far".
abstract final class _C {
  static const fur = Color(0xFFEE7D33);
  static const furLo = Color(0xFFDB6620);
  static const furFar = Color(0xFFC65A1C);
  static const cream = Color(0xFFFFF5E8);
  static const black = Color(0xFF2A201D);
  static const blackFar = Color(0xFF443530);
  static const thumb = Color(0xFF382B27);
  static const thumbFar = Color(0xFF4F3E38);
  static const line = Color(0xFF1F1512);
  static const mint = Color(0xFF22CB98);
  static const mintLo = Color(0xFF14A87B);
  static const mintFar = Color(0xFF119A70);
  static const mintHi = Color(0xFF4FE0B5);
  static const shirt = Color(0xFF18B688);
  static const shirtLo = Color(0xFF119B72);
  static const short = Color(0xFF14463B);
  static const shortHi = Color(0xFF1B5748);
  static const shortFar = Color(0xFF0E342C);
  static const ear = Color(0xFFF9D3B4);
  static const earLo = Color(0xFFEDB188);
  static const white = Color(0xFFFFFFFF);
}

const _thigh = 30.0, _shin = 31.0;

double _legReach((double, double, double) l) {
  final a = l.$1 * _deg, b = a - l.$2 * _deg, r = l.$3 * _deg;
  final ankle = math.cos(a) * _thigh + math.cos(b) * _shin;
  final heel = -10 * math.sin(r) + 9.2 * math.cos(r);
  final toe = 19 * math.sin(r) + 9.2 * math.cos(r);
  return ankle + 0.4 + math.max(heel, toe);
}

Paint _fill(Color c) => Paint()..color = c;

Paint _line(Color c, double w) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

/// Lê um traçado com M, C, L e Z absolutos.
Path _svg(String d) {
  final path = Path();
  final it = RegExp(r'[MCLZ]|-?\d*\.?\d+').allMatches(d).map((m) => m[0]!).iterator;
  double n() {
    it.moveNext();
    return double.parse(it.current);
  }

  while (it.moveNext()) {
    switch (it.current) {
      case 'M':
        path.moveTo(n(), n());
      case 'L':
        path.lineTo(n(), n());
      case 'C':
        path.cubicTo(n(), n(), n(), n(), n(), n());
      default:
        path.close();
    }
  }
  return path;
}

/// Ponto a [l] de ([x], [y]) na direção [a] (0 = para baixo).
Offset _at(double x, double y, double a, double l) => Offset(x + math.sin(a) * l, y + math.cos(a) * l);

/// Membro arredondado que afina de um raio para o outro.
void _limb(Canvas g, Offset p, double r0, Offset q, double r1, Color c) {
  final v = q - p, d = v.distance;
  if (d < 0.01) {
    g.drawCircle(p, math.max(r0, r1), _fill(c));
    return;
  }
  final a = v.direction, b = math.acos(((r0 - r1) / d).clamp(-1.0, 1.0));
  g.drawPath(
    Path()
      ..arcTo(Rect.fromCircle(center: p, radius: r0), a + b, _tau - 2 * b, true)
      ..arcTo(Rect.fromCircle(center: q, radius: r1), a - b, 2 * b, false)
      ..close(),
    _fill(c),
  );
}

/// Desenha com o osso em pé: x para a frente e y descendo por ele.
void _along(Canvas g, Offset p, double a, void Function() f) {
  g.save();
  g.translate(p.dx, p.dy);
  g.rotate(-a);
  f();
  g.restore();
}

// ---------------------------------------------------------------------------
// Tênis, pernas e braços
// ---------------------------------------------------------------------------

final _shoeSole = _svg('M-10 2.4 C-11.6 5.4 -11 9 -7.6 9.2 L14.6 9.2 C19.6 9.2 22 7.2 21.4 4.4 L16 2 Z');
final _shoeUpper = _svg(
  'M-8.6 -7.4 C-10.6 -5 -10.8 0.6 -10 4.2 C-2 6 12 5.8 21 5 C22.2 1.6 18.4 -0.8 14 -1.8 C9.6 -2.8 6.8 -5 4.6 -8 '
  'C0.4 -6.2 -4.6 -6 -8.6 -7.4 Z',
);
final _shoeToe = _svg('M13 -2 C17.6 -1 21.6 1.4 21 5 C18 5.4 15 5.6 12 5.7 C14 3.4 14.2 0.8 13 -2 Z');
final _shoeStripe = _svg('M-4.6 3.2 C0.2 2.67 4 0.47 6.8 -3.4');

void _shoe(Canvas g, Offset p, double rot, bool far) {
  g.save();
  g.translate(p.dx, p.dy);
  g.rotate(rot);
  g.drawPath(_shoeSole, _fill(far ? const Color(0xFFD5E3DE) : _C.white));
  g.drawPath(_shoeUpper, _fill(far ? _C.mintFar : _C.mint));
  g.drawPath(_shoeToe, _fill(far ? const Color(0xFF0C7D5A) : _C.mintLo));
  g.drawPath(_shoeStripe, _line(const Color(0xEBFFFFFF), 1.9));
  g.restore();
}

final _shank = _svg('M5.2 -0.6 C5.4 7 4.6 20 3.4 31 L-3.4 31 C-3.4 25 -6.6 18 -6.9 10.4 C-7 6 -6.2 2 -5.4 -0.6 Z');
final _sock = _svg(
  'M-7.8 19.6 C-6.4 21.6 -4.4 22.4 -2.6 22.2 C-2.2 20.2 -1.4 18.6 0.4 17.2 C1.2 19.8 2.8 21.4 4.6 22 C5.4 20.8 6.4 '
  '19.8 7.6 19 C7.1 23 6 27 5.45 30.6 L-5.45 30.6 C-6.2 27 -7.3 23 -7.8 19.6 Z',
);
final _shortLeg = _svg('M-11 -5 L11 -5 C12 3 11.6 9 11 14 C4 16.4 -4 16.4 -11 14 C-11.8 9 -12 3 -11 -5 Z');
final _shortHem = _svg('M-11 14 C-4 16.4 4 16.4 11 14 L10.8 11.8 C4 14.2 -4 14.2 -10.8 11.8 Z');

void _leg(Canvas g, double x, double y, (double, double, double) l, bool far) {
  final a = l.$1 * _deg, b = a - l.$2 * _deg, hip = Offset(x, y);
  final knee = _at(x, y, a, _thigh), foot = _at(knee.dx, knee.dy, b, _shin);
  final black = far ? _C.blackFar : _C.black;
  _along(g, knee, b, () => g.drawPath(_shank, _fill(black)));
  // Coxa laranja que vira "meia" preta antes do joelho.
  _limb(g, hip, 9.8, _at(x, y, a, _thigh * 0.8), 6.3, far ? _C.furFar : _C.fur);
  g.drawCircle(knee, 5.45, _fill(black));
  _along(g, hip, a, () => g.drawPath(_sock, _fill(black)));
  _shoe(g, foot + const Offset(0, 0.4), l.$3 * _deg, far);
  _along(g, hip, a, () {
    final p = _fill(far ? _C.shortFar : _C.short);
    g.drawCircle(Offset.zero, 11.2, p);
    g.drawPath(_shortLeg, p);
    if (!far) g.drawPath(_shortHem, _fill(_C.mint));
  });
}

final _fist = _svg('M-4.6 0 C-6.4 3 -6 8.6 -3 10.2 C0 11.8 4.6 11 5.8 7.6 C6.6 5 5.6 1.4 4.4 -0.4 Z');
final _thumb = _svg('M3.6 1 C6.6 1.6 8.4 4.2 7.6 6.6 C6.8 8.4 4.4 8 3.4 6.2 C2.6 4.6 2.6 2.6 3.6 1 Z');
final _palm = _svg(
  'M-4 -1 C-6 2 -7.6 5 -8.4 8.4 C-8.8 10.6 -6 11.4 -5 9.4 L-3.6 6.8 C-4 9.6 -4 12 -3.4 14.4 C-2.8 16.4 0 16.2 0.2 '
  '14 L0.8 8.6 C1.8 10.6 3 12.4 4.6 13.8 C6.2 15 8 13.2 7 11.4 C5.8 9 5 6.6 4.8 4.2 C6 4.6 7.6 4.6 8.8 4 C10.4 3 '
  '9.4 0.8 7.6 0.8 C6 0.8 4.8 -0.2 4 -1.4 Z',
);
final _glove = _svg(
  'M-6.6 8 C-5 9.4 -3.4 9.6 -2 9 C-1.6 7.4 -0.8 6.2 0.6 5.2 C1.2 7.4 2.4 8.8 4 9.2 C4.8 8.4 5.6 7.8 6.6 7.4 C6.2 12 '
  '5.4 16 4.9 19.6 L-4.9 19.6 C-5.6 16 -6.2 12 -6.6 8 Z',
);

void _arm(Canvas g, double x, double y, (double, double, double) v, bool far, {bool open = false}) {
  final s = v.$1 * _deg, k = v.$3, b = s + v.$2 * _deg, shoulder = Offset(x, y);
  final elbow = _at(x, y, s, 19 * k), wrist = _at(elbow.dx, elbow.dy, b, 16.4 * k);
  final black = far ? _C.blackFar : _C.black;
  _limb(g, shoulder, 6.1, _at(x, y, s, 19 * k * 0.72), 5.2, far ? _C.furFar : _C.fur);
  g.drawCircle(elbow, 4.9, _fill(black));
  _along(g, shoulder, s, () {
    g.scale(1, k);
    g.drawPath(_glove, _fill(black));
  });
  _limb(g, elbow, 4.9, wrist, 3.9, black);
  _along(g, wrist, b, () {
    if (open) {
      g.drawPath(_palm, _fill(black));
    } else {
      g.drawPath(_fist, _fill(black));
      g.drawPath(_thumb, _fill(far ? _C.thumbFar : _C.thumb));
    }
  });
}

// ---------------------------------------------------------------------------
// Cauda
// ---------------------------------------------------------------------------

/// Desenhada reta (x ao longo dela, y para baixo) e dobrada sobre um eixo
/// curvo: peluda, com mechas, mais larga no meio e de ponta branca e fina.
const _tailFur = <double>[
  0, -4, 8, -5.6, 15, -9.4, 24, -11, 26.6, -12.8, 30, -14, 33.6, -14.2, 32.8, -13.2, 32.6, -12.4, 32.8, -11.8, 40,
  -13.4, 48, -12.8, 55, -8.8, 60.4, -5.8, 64.6, -2, 69, 2.4, 62.6, 2.8, 57.4, 5, 51.4, 7.6, 46.6, 9.8, 42.6, 11,
  39, 11.2, 37.8, 13.2, 35.6, 14.8, 32, 15.6, 32.9, 14, 33, 12.8, 32.6, 11.6, 28, 11.8, 24, 11, 20.8, 9.8, 19.2,
  11.4, 16.8, 12.2, 13.8, 12.4, 14.7, 11, 14.8, 9.6, 14.2, 8, 9, 6.6, 4, 5.2, 0, 4.2,
];
const _tailLow = <double>[
  0, 1.4, 10, 2.6, 22, 4.6, 31, 4, 33, 3.8, 34.8, 3.4, 36, 3, 38.6, 4.4, 41.6, 5, 45, 4.6, 45, 6.8, 44.2, 8.6,
  42.4, 10.8, 41.2, 11.1, 40, 11.2, 39, 11.2, 37.8, 13.2, 35.6, 14.8, 32, 15.6, 32.9, 14, 33, 12.8, 32.6, 11.6, 28,
  11.8, 24, 11, 20.8, 9.8, 19.2, 11.4, 16.8, 12.2, 13.8, 12.4, 14.7, 11, 14.8, 9.6, 14.2, 8, 9, 6.6, 4, 5.2, 0,
  4.2,
];
const _tailTip = <double>[
  42.6, -12.8, 47.6, -12.4, 51.8, -10.6, 55, -8.8, 60.4, -5.8, 64.6, -2, 69, 2.4, 62.6, 2.8, 57.4, 5, 51.4, 7.6,
  48.4, 9, 45.4, 10.1, 42.4, 10.8, 44.2, 8.6, 45, 6.8, 45, 4.6, 41.6, 5, 38.6, 4.4, 36, 3, 39.4, 1.8, 41.8, 0, 43,
  -2.4, 40, -3, 37.4, -4.4, 35.6, -6.4, 39.2, -7, 41.8, -9.2, 42.6, -12.8,
];
const _tailLong = 69.0, _tailCuts = 24;

void _tail(Canvas g, double x, double y, double base, double curl, double wag) {
  final at = <Offset>[], dir = <double>[];
  var p = Offset(x, y);
  for (var i = 0; i <= _tailCuts; i++) {
    final u = i / _tailCuts;
    final a = (base + curl * u * u + wag * 20 * math.sin(u * 2.8) * u) * _deg;
    at.add(p);
    dir.add(a);
    p -= Offset(math.cos(a), math.sin(a)) * (_tailLong / _tailCuts);
  }
  Offset bend(double s, double out) {
    final f = (s / _tailLong * _tailCuts).clamp(0.0, _tailCuts - 1e-6);
    final i = f.floor(), t = f - i;
    final a = dir[i] + (dir[i + 1] - dir[i]) * t;
    return Offset.lerp(at[i], at[i + 1], t)! + Offset(-math.sin(a), math.cos(a)) * out;
  }

  void draw(List<double> v, Color c) {
    final o = bend(v[0], v[1]);
    final path = Path()..moveTo(o.dx, o.dy);
    for (var i = 2; i < v.length; i += 6) {
      final a = bend(v[i], v[i + 1]), b = bend(v[i + 2], v[i + 3]), e = bend(v[i + 4], v[i + 5]);
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, e.dx, e.dy);
    }
    g.drawPath(path..close(), _fill(c));
  }

  draw(_tailFur, _C.fur);
  draw(_tailLow, _C.furLo);
  draw(_tailTip, _C.cream);
}

// ---------------------------------------------------------------------------
// Cabeça
// ---------------------------------------------------------------------------

final _earL = _svg('M-11 22 C-18 7 -21 -11 -17 -25 C-16 -28.6 -12.6 -29 -10.4 -26.4 C-1 -15.6 9 -3 13 10 Z');
final _earLIn = _svg('M-8.4 16 C-13.6 4 -15.6 -8 -13.4 -19 C-5.6 -10.4 2.6 0.4 6.4 11 Z');
final _earLLow = _svg('M-8.4 16 C-13.6 4 -15.6 -8 -13.4 -19 C-11 -8 -7 4 -1.4 13.4 Z');
final _earR = _svg('M20 9 C23.4 -4 29.6 -16 35.6 -23.6 C37.8 -26.4 40.8 -25.6 41.4 -22.2 C43.6 -10 42.8 4 39 16 Z');
final _earRIn = _svg('M26.4 9 C28.8 -1 32.8 -9.4 37.4 -16 C39 -6.6 38.6 3.4 36 12.6 Z');
final _skull = _svg(
  'M-9 47 C-16.6 38 -16 21 -6 12.6 C3 5 21 3.4 31 8.4 C38 12 41 17.6 42.4 23.6 C43.8 29.4 48 32.6 55 35.6 C60.4 38 '
  '61.4 43.4 57.6 46.2 C54 50.4 49.6 54.6 42.6 57 C33.4 60.2 23 61.2 15.4 59 C13.4 61.6 10 63.6 6 64 C7.2 61.8 7.2 '
  '59.6 6.4 57.4 C3.4 59.4 -0.6 60.2 -4.6 59.4 C-2.4 57.4 -1.8 55 -2.4 52.4 C-5.4 53.4 -9 53 -12 51.4 C-10 50.4 '
  '-9.2 48.8 -9 47 Z',
);
final _mask = _svg(
  'M58 45.6 C52 41 44.6 39 37.6 40.2 C31 41.4 27.4 46.4 20.6 46.6 C13 46.8 4 43.6 -7.6 46.2 C-8.4 48.8 -10 50.4 -12 '
  '51.4 C-9 53 -5.4 53.4 -2.4 52.4 C-1.8 55 -2.4 57.4 -4.6 59.4 C-0.6 60.2 3.4 59.4 6.4 57.4 C7.2 59.6 7.2 61.8 6 '
  '64 C10 63.6 13.4 61.6 15.4 59 C23 61.2 33.4 60.2 42.6 57 C49.6 54.6 54 50.4 58 45.6 Z',
);
final _nose = _svg('M51.4 38.4 C52.8 34.4 60.6 34.4 62.4 38.4 C63.8 41.8 60.4 46 57 45.8 C53.6 45.6 50.4 41.6 51.4 38.4 Z');
final _band = _svg('M-9.6 19.4 C6.13 12.2 21.53 11.13 36.6 16.2');
final _bandShade = _svg('M-9 25 C6.33 17.93 22 16.8 38 21.6');
final _smile = _svg('M56 46.4 C53 51.6 44 53.6 37.4 49.6');
final _mouth = _svg('M53 48 C47 50.6 40.6 50.6 34.6 48.2 C35.4 55.6 40.6 60.6 45.8 59 C50.6 57.4 53 53 53 48 Z');
final _tongue = _svg('M38 55 C41 52.4 47.6 52.6 50.2 55 C48.6 57.6 47 58.7 45.4 59 C42.4 59.8 39.6 58 38 55 Z');

/// Focinho escurecendo até o nariz, marca do lobo-guará.
final _snout = Paint()
  ..shader = Gradient.linear(
    const Offset(59, 38),
    const Offset(41, 31),
    const [Color(0xEB3A221A), Color(0x8C542C1A), Color(0x00783816)],
    const [0, 0.45, 1],
  );

Path _arcEye(double x0, double y0, double x1, double y1, double h) => Path()
  ..moveTo(x0, y0)
  ..quadraticBezierTo((x0 + x1) / 2, y0 + h, x1, y1);

/// Só a cabeça. Ocupa de −34 a 55 na horizontal e de −20 a 63 na vertical.
void paintGuaraHead(Canvas g, {double ear = 0, double flutter = 0, GuaraFace face = GuaraFace.calm, bool blink = false}) {
  g.save();
  g.translate(-1, 5.4);
  g.scale(0.9);

  // Pontas da faixa ao vento.
  final f = flutter;
  g.drawPath(
    Path()
      ..moveTo(-10, 18)
      ..cubicTo(-18, 12 + f * 4, -27, 15 + f * 7, -36, 11 + f * 10)
      ..cubicTo(-34, 17 + f * 9, -30, 21 + f * 8, -25, 22 + f * 6)
      ..cubicTo(-19, 23 + f * 4, -14, 23, -10, 23)
      ..close(),
    _fill(_C.mintFar),
  );
  g.drawPath(
    Path()
      ..moveTo(-10, 19)
      ..cubicTo(-17, 20 - f * 2, -24, 27 - f * 4, -31, 29 - f * 8)
      ..cubicTo(-28, 33 - f * 7, -23, 35 - f * 6, -19, 33 - f * 4)
      ..cubicTo(-14, 31 - f * 2, -11, 27, -8, 24)
      ..close(),
    _fill(_C.mintHi),
  );

  void drawEar(double px, double py, double rot, List<(Path, Color)> parts) {
    g.save();
    g.translate(px, py);
    g.rotate(rot * _deg);
    g.translate(-px, -py);
    for (final (p, c) in parts) {
      g.drawPath(p, _fill(c));
    }
    g.restore();
  }

  drawEar(30, 12, ear * 0.8, [(_earR, _C.fur), (_earRIn, _C.ear)]);
  drawEar(0, 14, ear, [(_earL, _C.fur), (_earLIn, _C.ear), (_earLLow, _C.earLo)]);
  g.drawPath(_skull, _fill(_C.fur));
  g.drawPath(_skull, _snout);
  g.drawPath(_mask, _fill(_C.cream));
  g.drawPath(_band, _line(_C.mint, 8));
  g.drawPath(_bandShade, _line(const Color(0x29782805), 2));
  g.drawOval(const Rect.fromLTRB(-14.4, 15.8, -6.4, 25), _fill(_C.mintLo));

  if (face == GuaraFace.calm) {
    for (final (x, y, a, b) in const [(19.0, 31.6, 4.7, 6.4), (36.0, 30.4, 3.8, 5.9)]) {
      g.drawOval(Rect.fromCenter(center: Offset(x, y), width: a * 2, height: blink ? 1.8 : b * 2), _fill(_C.line));
      if (blink) continue;
      g.drawCircle(Offset(x + 1.4, y - 2.5), 1.9, _fill(_C.white));
      g.drawCircle(Offset(x - 1.4, y + 2.8), 0.95, _fill(const Color(0xB3FFFFFF)));
    }
  } else {
    final h = face == GuaraFace.happy ? -8.0 : 6.2, p = _line(_C.line, 3);
    g.drawPath(_arcEye(13.6, 34, 24.6, 33.4, h), p);
    g.drawPath(_arcEye(32, 32.6, 40.4, 31.8, h), p);
  }
  if (face == GuaraFace.happy) {
    g.drawPath(_mouth, _fill(const Color(0xFF7A2424)));
    g.drawPath(_tongue, _fill(const Color(0xFFFF7F86)));
  } else {
    g.drawPath(_smile, _line(_C.line, face == GuaraFace.sleep ? 2 : 2.3));
  }
  g.drawPath(_nose, _fill(_C.line));
  g.save();
  g.translate(57.6, 37.8);
  g.rotate(0.25);
  g.drawOval(const Rect.fromLTRB(-2.3, -1.2, 2.3, 1.2), _fill(const Color(0xBFFFFFFF)));
  g.restore();
  g.restore();
}

// ---------------------------------------------------------------------------
// Corpo
// ---------------------------------------------------------------------------

final _mane = _svg(
  'M8 -60 C-4 -63 -14 -58 -19 -49 C-21 -45.6 -24.8 -44 -28.6 -43.6 C-26 -40 -23 -38.6 -20.6 -38.4 C-21.8 -35 -25 '
  '-32 -28 -30.8 C-24.4 -28.2 -20.8 -28 -18.2 -28.8 C-18.6 -25.4 -20.8 -22 -23.2 -19.8 C-17.2 -18.4 -12.2 -21.6 '
  '-10.2 -27.6 C-8 -36 -2 -44 8 -47 Z',
);
final _neck = _svg('M-9 -38 C-10 -50 -6 -60 2 -62 L16 -57 C15.6 -50 16.4 -44 18 -38 Z');
final _hips = _svg('M-14.4 -8 L14 -8 C15.4 0 14.4 7 10 11 L-9 11 C-13.6 7 -15.4 0 -14.4 -8 Z');
final _shirt = _svg(
  'M-10 -46 C-16.4 -38 -18.6 -18 -15.4 -1.4 C-6 1.8 6 1.8 15 -1.4 C15.4 -12 21.6 -23 19 -36.6 C18 -41.4 15.6 -44.6 '
  '13 -46 C7 -40.6 -3 -41 -10 -46 Z',
);
final _shirtLow = _svg(
  'M-10 -46 C-16.4 -38 -18.6 -18 -15.4 -1.4 C-13 -0.6 -10.6 0 -8 0.4 C-12 -15 -11.4 -32 -6 -43.8 C-7.4 -44.4 -8.8 '
  '-45.2 -10 -46 Z',
);
final _shirtStripe = _svg('M9 0.5 C9.6 -12 14.4 -22 12.4 -40 C13.6 -39.8 14.8 -39.6 15.8 -39 C17.8 -23 13 -12 12.4 -0.4 Z');
final _ruff = _svg(
  'M4 -60 C-1 -52 -0.6 -45 2.4 -40.6 C4 -41.4 5.4 -42.6 6.4 -44 C7 -40.6 8.4 -37.4 10.8 -35.2 C12 -37 12.8 -39 13 '
  '-41 C14.4 -39 16.2 -37.4 18.4 -36.6 C19.6 -43 19 -51 16.4 -57.6 Z',
);

/// Desenha o Guará com os pés em (0, 0). [shadow] nulo tira a sombra.
void paintGuara(Canvas g, GuaraState p, {Color? shadow = const Color(0x3806201A)}) {
  final hy = -math.max(_legReach(p.nearLeg), _legReach(p.farLeg)) - p.air;
  final lean = p.lean * _deg, sn = math.sin(lean), cs = math.cos(lean);
  final sx = sn * 39, sy = hy - cs * 39;
  if (shadow != null) {
    g.drawOval(Rect.fromCenter(center: const Offset(4, 0), width: 62 - p.air * 1.4, height: 10.4 - p.air * 0.24), _fill(shadow));
  }
  void torso(void Function() f) {
    g.save();
    g.translate(0, hy);
    g.rotate(lean);
    f();
    g.restore();
  }

  _arm(g, sx + 4, sy + 6, p.farArm, true);
  _leg(g, 3, hy, p.farLeg, true);
  _tail(g, -10 * cs + sn * 8, hy - 8 * cs - 10 * sn, p.tail, p.curl, p.wag);
  torso(() {
    g.drawPath(_mane, _fill(_C.black));
    g.drawPath(_neck, _fill(_C.fur));
    g.drawPath(_hips, _fill(_C.short));
  });
  _leg(g, -1, hy, p.nearLeg, false);
  // A barra da camiseta cai por cima do shorts.
  torso(() {
    g.drawPath(_shirt, _fill(_C.shirt));
    g.drawPath(_shirtLow, _fill(_C.shirtLo));
    g.drawPath(_shirtStripe, _fill(_C.white));
    g.drawPath(_ruff, _fill(_C.cream));
    if (p.medal) {
      g.drawPath(
        Path()
          ..moveTo(0, -43)
          ..lineTo(9.6, -24)
          ..lineTo(16, -41),
        _line(const Color(0xFF0B7F5B), 4)..strokeCap = StrokeCap.butt,
      );
      g.drawCircle(const Offset(10, -18), 8.2, _fill(const Color(0xFFFFC53D)));
      g.drawCircle(const Offset(10, -18), 5.6, _line(const Color(0xFFD99A00), 1.8));
    }
  });
  g.save();
  g.translate(sx + 3, sy - 6);
  g.rotate(p.head * _deg);
  g.translate(-8, -52);
  paintGuaraHead(g, ear: p.ear, flutter: p.flutter, face: p.face, blink: p.blink);
  g.restore();
  _arm(g, sx - 4, sy + 7, p.nearArm, false, open: p.open);
}

// ---------------------------------------------------------------------------
// Dormindo
// ---------------------------------------------------------------------------

final _restRump = _svg('M-60 -2 C-70 -20 -58 -44 -32 -46 C-18 -46 -10 -40 -8 -30 L-8 -1 Z');
final _restBack = _svg('M-38 -45.6 C-20 -53 8 -53 26 -45 C40 -38.4 46 -24 44 -2 L-30 -1 C-22 -14 -26 -34 -38 -45.6 Z');
final _restBackLow = _svg('M-31 -4 C-10 -9 20 -9 44.6 -8 L44 -2 L-30 -1 Z');
final _restStripe = _svg('M-24.6 -49.6 C-9 -37 -6 -18 -10 -1.4 L-4.6 -1.4 C-0.6 -19 -4.6 -38 -18.8 -50.6 Z');
final _restMane = _svg(
  'M-8 -51 C6 -60 26 -58 40 -48 C38.6 -43.6 36 -40.4 32 -38 C31 -41 29.4 -43 27 -44.4 C25.4 -40.4 22 -37.4 17.6 '
  '-36.2 C17.8 -39.6 16.6 -42.4 14 -44.6 C11 -41.6 7 -40 2.4 -40.2 C3.6 -43 3.4 -45.6 2 -48 C-1 -47 -4.6 -48 -8 -51 '
  'Z',
);
final _restThigh = _svg('M-54 -4 C-60 -22 -46 -35 -30 -33 C-14 -31 -6 -18 -12 -6 C-20 -1 -44 0 -54 -4 Z');
final _restTail = _svg(
  'M-50 -30 C-62 -30 -75 -20 -75 -8.4 C-75 -3 -71.6 1.2 -66 3 C-67.6 4 -69.4 4.4 -71.4 4.4 C-66 6.6 -60.4 6.6 -56 5 '
  'C-46 6.4 -34 6.6 -24 5.4 C-12 4 -2 1 8 -4.4 C0 -9.6 -8 -13.8 -18 -16 C-19.4 -17.8 -21.6 -19 -24.4 -19.4 C-24 '
  '-18.4 -24 -17.6 -24.4 -16.8 C-33 -18 -41 -16.8 -47 -13 C-46 -19 -46.6 -25 -50 -30 Z',
);
final _restTailLow = _svg(
  'M-75 -8.4 C-75 -3 -71.6 1.2 -66 3 C-67.6 4 -69.4 4.4 -71.4 4.4 C-66 6.6 -60.4 6.6 -56 5 C-46 6.4 -34 6.6 -24 5.4 '
  'L-22 0 C-36 1.4 -52 0.8 -62 -2 C-68 -3.6 -72.4 -6 -75 -8.4 Z',
);
final _restTailTip = _svg(
  'M-18 -16 C-8 -13.8 0 -9.6 8 -4.4 C-2 1 -12 4 -24 5.4 C-22 3.4 -21 1.4 -21 -0.6 C-24.4 -0.2 -27.6 -1 -30 -2.6 '
  'C-26.4 -3.4 -23.8 -5 -22.6 -7.2 C-25.6 -7.8 -28 -9.2 -29.4 -11 C-24.6 -11.4 -20.6 -13.2 -18 -16 Z',
);
final _restHem = _svg('M-13.4 -23 C-9.13 -17 -8.33 -11.2 -11 -5.6');

/// Guará dormindo, deitado com a cauda enrolada por cima dos pés. [t] anda 1
/// por respiração.
void paintGuaraAsleep(Canvas g, double t, {Color? shadow = const Color(0x3306201A), Color z = const Color(0xFF8AA39A)}) {
  final br = math.sin(t * _tau);
  void breathing(void Function() f) {
    g.save();
    g.scale(1, 1 + br * 0.018);
    f();
    g.restore();
  }

  if (shadow != null) g.drawOval(const Rect.fromLTRB(-74, -6.4, 82, 6.4), _fill(shadow));
  breathing(() {
    g.drawPath(_restRump, _fill(_C.short));
    g.drawPath(_restBack, _fill(_C.shirt));
    g.drawPath(_restBackLow, _fill(_C.shirtLo));
    g.drawPath(_restStripe, _fill(_C.white));
  });
  g.drawPath(_restThigh, _fill(_C.shortHi));
  g.drawPath(_restHem, _line(_C.mint, 2.2)..strokeCap = StrokeCap.butt);
  _limb(g, const Offset(-14, -9), 6, const Offset(6, -8), 4.6, _C.black);
  _shoe(g, const Offset(15, -9.4), 0, false);
  _limb(g, const Offset(34, -9), 5.4, const Offset(76, -5.4), 4, _C.blackFar);
  breathing(() => g.drawPath(_restMane, _fill(_C.black)));
  g.save();
  g.translate(36, -62 + br * 0.5);
  g.rotate(0.10);
  paintGuaraHead(g, ear: -16 + br * 2, flutter: -0.7, face: GuaraFace.sleep);
  g.restore();
  _limb(g, const Offset(30, -6.6), 5.8, const Offset(66, -5), 4.4, _C.black);
  g.drawOval(const Rect.fromLTRB(63, -10, 75, 0), _fill(_C.black));
  g.save();
  g.translate(-52, -14);
  g.rotate(br * 0.012);
  g.translate(52, 14);
  g.drawPath(_restTail, _fill(_C.fur));
  g.drawPath(_restTailLow, _fill(_C.furLo));
  g.drawPath(_restTailTip, _fill(_C.cream));
  g.restore();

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
