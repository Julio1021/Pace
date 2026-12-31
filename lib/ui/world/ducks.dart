import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'noise.dart';
import 'sky.dart';

/// Os patos dos lagos. Não são figuras prontas: cada um é uma malha leve, modelada em
/// tool/cenarios/patos.py, que o app gira, ilumina com a luz da hora e reflete na água
/// a cada quadro. Por isso eles viram para qualquer lado sem salto nenhum.
enum Duck { white, drake, hen, duckling }

class _Mesh {
  /// Pontos (m, com a linha d'água em z = 0), para onde cada um olha, a cor (luz
  /// linear), a sombra das dobras e o quanto ele acompanha a cabeça.
  final Float32List v, n, c, shade, head;
  final Uint16List tris;
  final double bx, by, bz;
  _Mesh(this.v, this.n, this.c, this.shade, this.head, this.tris, this.bx, this.by, this.bz);

  int get points => shade.length;

  static const _turns = 24;
  final _orders = List<Uint16List?>.filled(_turns * 2, null);

  /// Os triângulos do mais longe para o mais perto de quem olha, para o lado [angle] em
  /// que o pato está virado. [tipped]: de cabeça na água, com a cauda para cima.
  Uint16List order(double angle, bool tipped) {
    final q = (angle / (2 * math.pi) * _turns).round() % _turns, k = tipped ? _turns + q : q;
    return _orders[k] ??= _sorted(q / _turns * 2 * math.pi, tipped);
  }

  Uint16List _sorted(double a, bool tipped) {
    // De onde se olha, no sistema do próprio pato: um pouco de cima.
    var dx = math.cos(a), dz = -0.24;
    final dy = math.sin(a);
    if (tipped) {
      final x = dx * math.cos(_dip) - dz * math.sin(_dip), z = dx * math.sin(_dip) + dz * math.cos(_dip);
      dx = x;
      dz = z;
    }
    final m = tris.length ~/ 3, far = Float64List(m);
    for (var t = 0; t < m; t++) {
      var s = 0.0;
      for (var e = 0; e < 3; e++) {
        final i = tris[t * 3 + e] * 3;
        s += v[i] * dx + v[i + 1] * dy + v[i + 2] * dz;
      }
      far[t] = s;
    }
    final by = List<int>.generate(m, (i) => i)..sort((i, j) => far[j].compareTo(far[i]));
    final out = Uint16List(m * 3);
    for (var t = 0; t < m; t++) {
      out[t * 3] = tris[by[t] * 3];
      out[t * 3 + 1] = tris[by[t] * 3 + 1];
      out[t * 3 + 2] = tris[by[t] * 3 + 2];
    }
    return out;
  }
}

/// Quanto ele se inclina para comer no fundo.
const _dip = 1.28;

/// As malhas de assets/cenas/patos.bin.
class Ducks {
  static const asset = 'patos.bin';
  final List<_Mesh> _all;
  Ducks._(this._all);

  static Future<Ducks> load() async => Ducks.read(await rootBundle.load('assets/cenas/$asset'));

  factory Ducks.read(ByteData b) {
    var o = 0;
    int u16() => b.getUint16((o += 2) - 2, Endian.little);
    double tenth() => b.getInt16((o += 2) - 2, Endian.little) / 1e4;
    double u8() => b.getUint8(o++) / 255;
    double linear(double s) => s <= 0.04045 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
    Float32List fill(int k, double Function() next) {
      final l = Float32List(k);
      for (var i = 0; i < k; i++) {
        l[i] = next();
      }
      return l;
    }

    return Ducks._([
      for (var m = u16(); m > 0; m--)
        () {
          final nv = u16(), nt = u16(), bx = tenth(), by = tenth(), bz = tenth();
          final v = fill(nv * 3, tenth), n = fill(nv * 3, () => b.getInt8(o++) / 127), c = fill(nv * 3, () => linear(u8()));
          final shade = fill(nv, u8), head = fill(nv, u8);
          final t = Uint16List(nt * 3);
          for (var i = 0; i < t.length; i++) {
            t[i] = u16();
          }
          return _Mesh(v, n, c, shade, head, t, bx, by, bz);
        }(),
    ]);
  }
}

/// A luz de cada hora, com os mesmos números com que as paisagens foram acesas
/// (tool/cenarios/acabamento.py): céu, horizonte, clarão baixo e sol (ou lua).
class _Hour {
  final double exposure, vivid;
  final List<double> dome, band, glow, sun;

  /// Lado do clarão (1 = direita) e a direção do sol: azimute e altura, em graus.
  final double side, az, up;
  const _Hour(this.exposure, this.vivid, this.dome, this.band, {this.glow = _none, this.side = 1, this.sun = _none, this.az = 0, this.up = 0});
  static const _none = [0.0, 0.0, 0.0];
}

const _hours = {
  'aurora': _Hour(1.85, 1.10, [0.20, 0.25, 0.46], [0.62, 0.38, 0.40], glow: [1.05, 0.50, 0.28]),
  'nascer': _Hour(1.25, 1.10, [0.26, 0.38, 0.58], [0.62, 0.52, 0.42], glow: [0.95, 0.62, 0.32], sun: [1.55, 0.98, 0.48], az: 15, up: 17),
  'dia': _Hour(1.12, 1.12, [0.36, 0.52, 0.80], [0.50, 0.58, 0.64], sun: [1.18, 1.06, 0.86], az: 38, up: 56),
  'por': _Hour(1.15, 1.12, [0.26, 0.26, 0.46], [0.66, 0.36, 0.34], glow: [1.25, 0.56, 0.24], side: -1, sun: [1.55, 0.72, 0.26], az: -13.5, up: 15),
  'anoitecer': _Hour(1.65, 1.10, [0.12, 0.13, 0.32], [0.34, 0.17, 0.26], glow: [0.95, 0.34, 0.20], side: -1),
  'noite': _Hour(2.35, 1.0, [0.045, 0.085, 0.165], [0.040, 0.085, 0.115], sun: [0.20, 0.29, 0.42], az: 26, up: 34),
  'nublado': _Hour(1.75, 0.92, [0.62, 0.70, 0.80], [0.50, 0.56, 0.62]),
};

final Uint8List _toScreen = () {
  final l = Uint8List(1025);
  for (var i = 0; i <= 1024; i++) {
    final x = i / 1024;
    l[i] = ((x <= 0.0031308 ? x * 12.92 : 1.055 * math.pow(x, 1 / 2.4) - 0.055) * 255).round();
  }
  return l;
}();

/// Quem nada em cada lago, e por onde: em volta de ([x], [y]), em metros a partir de quem
/// olha, com voltas de [rx] por [ry]. [tail]: filhotes que o seguem em fila.
class Swimmer {
  final Duck kind;
  final double x, y, rx, ry, turn, start;
  final int tail;
  const Swimmer(this.kind, this.x, this.y, this.rx, this.ry, {this.turn = 62, this.start = 0, this.tail = 0});

  bool get dips => tail == 0 && kind != Duck.duckling;

  static const _lap = 29.0, _meal = 5.2;

  /// O relógio do passeio: ele para enquanto o pato come.
  double _along(double t) {
    if (!dips) return t;
    final q = t + start * 7.7, n = (q / _lap).floor(), k = q - n * _lap, swim = _lap - _meal;
    // Freia antes de parar e sai devagar.
    double ease(double u) => u - 1.6 * (1 - math.exp(-u / 1.6));
    final all = swim - 2 * 1.6 * (1 - math.exp(-swim / 3.2));
    final done = k >= swim ? all : (k < swim / 2 ? ease(k) : all - ease(swim - k));
    return n * all + done;
  }

  /// Quanto ele está de cabeça na água (0 a 1).
  double meal(double t) {
    if (!dips) return 0;
    final q = t + start * 7.7, k = q - (q / _lap).floor() * _lap - (_lap - _meal);
    return k <= 0 ? 0 : smooth(0.25, 1.0, k) * (1 - smooth(_meal - 0.95, _meal - 0.15, k));
  }

  Offset at(double t) {
    final a = _along(t) * 2 * math.pi / turn + start;
    return Offset(x + rx * (math.sin(a) + 0.16 * math.sin(2.7 * a + start)), y + ry * (math.sin(1.7 * a + 1.1) + 0.18 * math.cos(3.1 * a)));
  }
}

/// Medidas da câmera das paisagens (tool/cenarios/estudio.py).
const _focal = 1083.05, _middle = 540.0, _line = 760.0;

class DuckPainter extends CustomPainter {
  final Ducks ducks;
  final List<Swimmer> who;

  /// Altura dos olhos de quem vê, acima da água (m).
  final double eye;
  final SkyInfo sky;

  /// Onde a imagem do lugar está na tela.
  final Rect Function(Size) frame;
  final ValueListenable<double> sec;
  DuckPainter(this.ducks, this.who, this.eye, this.sky, this.frame, this.sec) : super(repaint: sec);

  @override
  bool shouldRepaint(DuckPainter o) => o.sky != sky || o.who != who || o.eye != eye;

  @override
  void paint(Canvas g, Size s) {
    final f = frame(s), k = f.width / (_middle * 2), t = sec.value;
    g.save();
    g.clipRect(Offset.zero & s);
    g.translate(f.left, f.top);
    g.scale(k);
    final all = <_One>[];
    for (final (i, w) in who.indexed) {
      final now = w.at(t), next = w.at(t + 0.12);
      final m = w.meal(t);
      all.add(_One(w, w.kind, now, _way(w, t, now, next), (next - now).distance / 0.12, m, 1, i * 3.7));
      for (var c = 1; c <= w.tail; c++) {
        // Em fila, cada um um pouco para o lado.
        final late = t - 0.75 - c * 0.78, p = w.at(late), q = w.at(late + 0.12);
        final a = _way(w, late, p, q), off = 0.055 * math.sin(c * 2.4 + t * 0.7);
        all.add(_One(w, Duck.duckling, p + Offset(-math.sin(a), math.cos(a)) * off, a + 0.16 * math.sin(t * 1.3 + c * 1.9), (q - p).distance / 0.12, 0, 0.98 + 0.05 * (c % 2), i * 3.7 + c * 1.3, t - late));
      }
    }
    // Os de longe primeiro.
    all.sort((a, b) => b.at.dy.compareTo(a.at.dy));
    final water = _Strips();
    for (final d in all) {
      _ripples(water, d, t);
    }
    water.draw(g);
    for (final d in all) {
      _paint(g, d, t);
    }
    g.restore();
  }

  /// Para onde ele aponta; parado, guarda o rumo com que chegou.
  static double _way(Swimmer w, double t, Offset now, Offset next) {
    var d = next - now;
    for (var back = 0.4; d.distance < 0.004 && back < 6; back += 0.6) {
      d = w.at(t - back + 0.12) - w.at(t - back);
    }
    return math.atan2(d.dy, d.dx);
  }

  Offset _screen(double x, double y, [double z = 0]) => Offset(_middle + _focal * x / y, _line + _focal * (eye - z) / y);

  /// O rastro em V, a sombra na água e os anéis de quem come no fundo.
  void _ripples(_Strips o, _One d, double t) {
    final l = sky.look, small = d.kind == Duck.duckling, size = (small ? 0.30 : 1.0);
    final light = l.glint.withValues(alpha: 1), dark = l.water.withValues(alpha: 1), force = (0.35 + 0.65 * l.glint.a) * (1 - 0.35 * sky.overcast);
    // Sombra e reflexo escuro onde o corpo toca a água.
    final c = math.cos(d.way), s = math.sin(d.way), lean = 1 - 0.45 * d.meal;
    Offset around(double a, double r) {
      final u = math.cos(a) * 0.255 * size * r * lean, v = math.sin(a) * 0.135 * size * r;
      return _screen(d.at.dx + u * c - v * s, d.at.dy + u * s + v * c);
    }

    o.fan(_screen(d.at.dx, d.at.dy), [for (var i = 0; i <= 18; i++) around(i / 18 * 2 * math.pi, 1.55)], dark.withValues(alpha: 0.62), dark.withValues(alpha: 0));

    if (d.meal > 0.02) {
      for (var i = 0; i < 3; i++) {
        final u = (t * 0.55 + i / 3) % 1.0, r = 0.16 + 0.85 * u;
        final a = d.meal * (1 - u) * (1 - u) * 0.55 * force;
        final inner = [for (var q = 0; q <= 26; q++) _ring(d, q / 26 * 2 * math.pi, r)], outer = [for (var q = 0; q <= 26; q++) _ring(d, q / 26 * 2 * math.pi, r + 0.035 + 0.05 * u)];
        o.band(inner, outer, (_) => light.withValues(alpha: a));
      }
    }
    // O V que abre atrás de quem nada.
    final go = ((d.speed - 0.05) / 0.16).clamp(0.0, 1.0);
    if (go <= 0.02) return;
    const n = 11;
    for (final side in const [-1.0, 1.0]) {
      final a = <Offset>[], b = <Offset>[], e = <Offset>[];
      for (var i = 0; i < n; i++) {
        final ago = i * 0.30, p = d.past(t - ago), q = d.past(t - ago + 0.1), w = math.atan2(q.dy - p.dy, q.dx - p.dx);
        final open = size * 0.115 + 0.34 * d.speed * ago, wide = size * (0.012 + 0.0055 * i);
        // A ponta do V nasce no peito, à frente do corpo.
        final fx = p.dx + math.cos(w) * 0.17 * size, fy = p.dy + math.sin(w) * 0.17 * size;
        Offset out(double r) => _screen(fx - math.sin(w) * side * r, fy + math.cos(w) * side * r);
        a.add(out(open));
        b.add(out(open + wide));
        e.add(out(open + wide * 2.3));
      }
      double fade(int i) => math.pow(1 - i / (n - 1), 1.35) * go * force;
      o.band(a, b, (i) => light.withValues(alpha: 0.60 * fade(i)));
      o.band(b, e, (i) => dark.withValues(alpha: 0.42 * fade(i)));
    }
  }

  Offset _ring(_One d, double a, double r) => _screen(d.at.dx + math.cos(a) * r, d.at.dy + math.sin(a) * r);

  // Reaproveitados entre um pato e outro, para não encher a memória a cada quadro.
  static final _pos = Float32List(3 * 1024), _nor = Float32List(3 * 1024);

  void _paint(Canvas g, _One d, double t) {
    final m = ducks._all[d.kind.index], n = m.points, small = d.kind == Duck.duckling;
    final beat = d.seed;
    // Balanço da água, a cabeça que olha em volta e, comendo, o corpo que vira.
    final tilt = _dip * d.meal + (0.020 * math.sin(t * 1.9 + beat) + 0.05 * d.meal * math.sin(t * 7.0 + beat)) * (small ? 1.6 : 1);
    final look = (0.62 * smooth(0.25, 0.80, math.sin(t * 0.31 + beat * 1.7)) - 0.62 * smooth(0.35, 0.85, math.sin(t * 0.27 + beat * 2.9 + 2))) * (1 - d.meal) + 0.05 * math.sin(t * 1.1 + beat);
    final nod = small ? 0.006 * math.sin(t * 5.2 + beat) : 0.010 * math.sin(t * 2.6 + beat) * (d.speed * 5).clamp(0.0, 1.0);
    final rise = (small ? 0.002 : 0.004) * math.sin(t * 1.7 + beat * 1.3) - 0.075 * d.meal;
    final cw = math.cos(d.way), sw = math.sin(d.way), cp = math.cos(tilt), sp = math.sin(tilt);
    final p = _pos, w = _nor;
    for (var i = 0; i < n; i++) {
      final j = i * 3, h = m.head[i];
      var x = m.v[j], y = m.v[j + 1], z = m.v[j + 2], nx = m.n[j], ny = m.n[j + 1];
      final nz = m.n[j + 2];
      if (h > 0) {
        final a = look * h, ca = math.cos(a), sa = math.sin(a), dx = x - m.bx, dy = y - m.by;
        x = m.bx + dx * ca - dy * sa + nod * h;
        y = m.by + dx * sa + dy * ca;
        final q = nx * ca - ny * sa;
        ny = nx * sa + ny * ca;
        nx = q;
      }
      final x1 = (x * cp + z * sp) * d.size, z1 = (-x * sp + z * cp) * d.size + rise, y1 = y * d.size;
      final u1 = nx * cp + nz * sp, w1 = -nx * sp + nz * cp;
      p[j] = d.at.dx + x1 * cw - y1 * sw;
      p[j + 1] = d.at.dy + x1 * sw + y1 * cw;
      p[j + 2] = z1;
      w[j] = u1 * cw - ny * sw;
      w[j + 1] = u1 * sw + ny * cw;
      w[j + 2] = w1;
    }
    final rgb = _light(m, n);
    // O lado que ele mostra, visto de quem olha.
    final seen = math.atan2(d.at.dy, d.at.dx) - d.way, order = m.order(seen < 0 ? seen + 2 * math.pi : seen, d.meal > 0.5);
    final l = sky.look, wr = l.water.r * 255, wg = l.water.g * 255, wb = l.water.b * 255;
    // O reflexo: o mesmo pato de cabeça para baixo, que treme e se perde no fundo.
    final flip = Float32List(n * 2), up = Float32List(n * 2), fc = Int32List(n), uc = Int32List(n);
    final base = _line + _focal * eye / d.at.dy, unit = _focal / d.at.dy;
    for (var i = 0; i < n; i++) {
      final j = i * 3, x = p[j], y = p[j + 1], z = math.max(p[j + 2], 0.0), q = _focal / y, sx = _middle + x * q;
      final r = rgb[j], gg = rgb[j + 1], b = rgb[j + 2];
      up[i * 2] = sx;
      up[i * 2 + 1] = _line + (eye - z) * q;
      uc[i] = 0xFF000000 | r.round() << 16 | gg.round() << 8 | b.round();
      final fy = _line + (eye + z * 0.92) * q, deep = ((fy - base) / unit).clamp(0.0, 1.0);
      flip[i * 2] = sx + math.sin(fy * 0.42 + t * 3.0 + beat) * unit * 0.045 * math.min(deep * 6, 1) + math.sin(fy * 0.95 - t * 4.3) * unit * 0.018 * math.min(deep * 6, 1);
      flip[i * 2 + 1] = fy;
      final a = (0.62 * math.exp(-z / 0.30) * 255).round();
      fc[i] = a << 24 | (r * 0.60 + wr * 0.40).round() << 16 | (gg * 0.60 + wg * 0.40).round() << 8 | (b * 0.60 + wb * 0.40).round();
    }
    g.drawVertices(ui.Vertices.raw(ui.VertexMode.triangles, flip, colors: fc, indices: _facing(order, flip, p, -1)), BlendMode.dst, _plain);
    g.drawVertices(ui.Vertices.raw(ui.VertexMode.triangles, up, colors: uc, indices: _facing(order, up, p, 1)), BlendMode.dst, _plain);
  }

  static final _plain = Paint();

  /// Só os triângulos virados para quem olha e fora d'água.
  static Uint16List _facing(Uint16List order, Float32List at, Float32List p, double side) {
    final out = Uint16List(order.length);
    var k = 0;
    for (var i = 0; i < order.length; i += 3) {
      final a = order[i], b = order[i + 1], c = order[i + 2];
      if (p[a * 3 + 2] <= 0 && p[b * 3 + 2] <= 0 && p[c * 3 + 2] <= 0) continue;
      final ax = at[a * 2], ay = at[a * 2 + 1];
      if (((at[b * 2] - ax) * (at[c * 2 + 1] - ay) - (at[b * 2 + 1] - ay) * (at[c * 2] - ax)) * side >= 0) continue;
      out[k++] = a;
      out[k++] = b;
      out[k++] = c;
    }
    return Uint16List.sublistView(out, 0, k);
  }

  static final _rgb = Float32List(3 * 1024);

  /// A curva de filme das paisagens, e a passagem para os tons da tela.
  static double _film(double x) => math.min(x * (2.51 * x + 0.03) / (x * (2.43 * x + 0.59) + 0.14), 1.0);
  static double _shown(double v) => _toScreen[(v <= 0 ? 0 : (v >= 1 ? 1024 : v * 1024)).round()].toDouble();

  /// A cor de cada ponto na luz de agora (0 a 255), misturando as horas como a paisagem.
  Float32List _light(_Mesh m, int n) {
    final out = _rgb, w = _nor;
    var first = true;
    for (final (name, weight) in sky.lights) {
      final h = _hours[name]!, dim = name == SkyInfo.cloudy ? sky.dim : const Color(0xFFFFFFFF);
      final a = h.az * math.pi / 180, u = h.up * math.pi / 180;
      final sx = math.sin(a) * math.cos(u), sy = math.cos(a) * math.cos(u), sz = math.sin(u);
      final lit = h.up > 0, glows = h.glow[0] > 0, e = h.exposure * 0.72, mix = first ? 1.0 : weight;
      final d0 = h.dome[0], d1 = h.dome[1], d2 = h.dome[2], b0 = h.band[0], b1 = h.band[1], b2 = h.band[2];
      final g0 = h.glow[0], g1 = h.glow[1], g2 = h.glow[2], s0 = h.sun[0], s1 = h.sun[1], s2 = h.sun[2];
      for (var i = 0; i < n; i++) {
        final j = i * 3, nx = w[j], ny = w[j + 1], nz = w[j + 2], z2 = nz * nz, ao = m.shade[i];
        // Quanto o céu e o horizonte clareiam uma face virada para cá, mais o que a
        // água devolve por baixo.
        final dome = (math.max(0.4073 + 0.4710 * nz + 0.0543 * z2, 0.0) + 0.10 * (1 - nz)) * ao, band = math.max(0.1244 + 0.0384 * nz - 0.0733 * z2, 0.0) * ao;
        final glow = glows ? math.max(0.0348 + 0.0121 * nx * h.side + 0.0473 * ny + 0.0092 * nz - 0.0211 * z2, 0.0) * ao : 0.0;
        var sun = 0.0;
        if (lit) {
          sun = math.max(nx * sx + ny * sy + nz * sz, 0.0) * 1.0186;
          sun *= (1 - 0.2273 * sun + 0.0344 * sun * sun) * (0.35 + 0.65 * ao);
        }
        final r = _film(m.c[j] * e * (dome * d0 + band * b0 + glow * g0 + sun * s0));
        final v = _film(m.c[j + 1] * e * (dome * d1 + band * b1 + glow * g1 + sun * s1));
        final b = _film(m.c[j + 2] * e * (dome * d2 + band * b2 + glow * g2 + sun * s2));
        final y = r * 0.2126 + v * 0.7152 + b * 0.0722;
        out[j] += (_shown(y + (r - y) * h.vivid) * dim.r - out[j]) * mix;
        out[j + 1] += (_shown(y + (v - y) * h.vivid) * dim.g - out[j + 1]) * mix;
        out[j + 2] += (_shown(y + (b - y) * h.vivid) * dim.b - out[j + 2]) * mix;
      }
      first = false;
    }
    return out;
  }
}

/// Um pato neste instante.
class _One {
  final Swimmer path;
  final Duck kind;
  final Offset at;
  final double way, speed, meal, size, seed;

  /// Quantos segundos atrás da mãe ele vem.
  final double late;
  const _One(this.path, this.kind, this.at, this.way, this.speed, this.meal, this.size, this.seed, [this.late = 0]);

  /// Por onde ele passou.
  Offset past(double t) => path.at(t - late);
}

/// Faixas e manchas na água, juntas num desenho só.
class _Strips {
  final _at = <double>[];
  final _colors = <int>[];
  final _index = <int>[];

  int _add(Offset p, Color c) {
    _at
      ..add(p.dx)
      ..add(p.dy);
    _colors.add(c.toARGB32());
    return _colors.length - 1;
  }

  void fan(Offset center, List<Offset> edge, Color inside, Color outside) {
    final c = _add(center, inside);
    final k = [for (final p in edge) _add(p, outside)];
    for (var i = 0; i + 1 < k.length; i++) {
      _index.addAll([c, k[i], k[i + 1]]);
    }
  }

  /// Uma faixa entre as linhas [a] e [b], com as bordas sumindo.
  void band(List<Offset> a, List<Offset> b, Color Function(int i) color) {
    int? p0, p1, p2;
    for (var i = 0; i < a.length; i++) {
      final c = color(i), soft = c.withValues(alpha: 0);
      final q0 = _add(a[i], soft), q1 = _add(Offset.lerp(a[i], b[i], 0.5)!, c), q2 = _add(b[i], soft);
      if (p0 != null) _index.addAll([p0, q0, p1!, p1, q0, q1, p1, q1, p2!, p2, q1, q2]);
      p0 = q0;
      p1 = q1;
      p2 = q2;
    }
  }

  void draw(Canvas g) {
    if (_index.isEmpty) return;
    g.drawVertices(ui.Vertices.raw(ui.VertexMode.triangles, Float32List.fromList(_at), colors: Int32List.fromList(_colors), indices: Uint16List.fromList(_index)), BlendMode.dst, Paint());
  }
}
