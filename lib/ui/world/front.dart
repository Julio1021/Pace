import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'hood.dart';
import 'brush.dart';
import 'noise.dart';
import 'world_paint.dart';

/// Chão em perspectiva: [z] = 1 no pé da tela, crescendo até o horizonte;
/// [u] = 1 é meia tela para o lado, no pé.
class _Ground {
  final double w, h, vy;
  _Ground(this.w, this.h, this.vy);
  late final double s = w / 360;

  double x(double u, double z) => w / 2 + u * w * 0.98 / z;
  double y(double z) => vy + (h - vy) / z;

  /// Faixa que vai do pé da tela até sumir.
  List<double> strip(double a, double b) => [x(a, 1), y(1), x(a, 60), y(60), x(b, 60), y(60), x(b, 1), y(1)];
  List<double> tile(double a, double b, double z0, double z1) => [x(a, z0), y(z0), x(a, z1), y(z1), x(b, z1), y(z1), x(b, z0), y(z0)];

  double far(double z, double span, double most) => ((z - 3) / span).clamp(0.0, most);
}

const _white = Color(0xFFFFFFFF);

/// Desenha [f] em pé no ponto ([u], [z]) do chão, na escala [k] (1 = 360 de largura).
void _stand(Canvas g, _Ground p, double u, double z, double k, void Function() f, {bool flip = false}) {
  g.save();
  g.translate(p.x(u, z), p.y(z));
  g.scale(flip ? -k : k, k);
  f();
  g.restore();
}

/// A rua à frente de quem vai correr: casario, calçadas, ipês e postes até a
/// Serra. [yH] é o horizonte.
void paintStreetFront(Canvas g, Size size, double yH, Brush k) {
  final l = k.l, p = _Ground(size.width, size.height, yH), s = p.s;
  const fronts = [
    (Color(0xFFF08F78), Color(0xFF8E4636)),
    (Color(0xFFF9D27A), Color(0xFFB5523A)),
    (Color(0xFF8CBFDD), Color(0xFFA8472F)),
    (Color(0xFFF8E9C6), Color(0xFFC75E40)),
    (Color(0xFF93D6BB), Color(0xFF8E4636)),
    (Color(0xFFF4ABA6), Color(0xFFC75E40)),
  ];
  const doors = [Color(0xFF36546B), Color(0xFF2E9C7C), Color(0xFFE8762E), Color(0xFF7A4A32)];
  // Casario, do longe para o perto.
  const depth = [2.9, 3.75, 4.8, 6.2, 8.2, 11.2, 16.0, 26.0];
  for (var i = depth.length - 2; i >= 0; i--) {
    for (final d in const [-1.0, 1.0]) {
      final j = i * 2 + (d > 0 ? 3 : 0), c = fronts[j % 6];
      final tall = (i + (d > 0 ? 1 : 0)) % 3 == 0;
      _facade(k, p, d, depth[i] * (d > 0 ? 1.10 : 1), depth[i + 1] * (d > 0 ? 1.08 : 0.985),
          height: tall ? 560 : 360 + 40 * hash01(j), wall: c.$1, roof: c.$2, tiled: !tall, door: doors[j % 4]);
    }
  }
  // Calçadas.
  final joint = k.t(const Color(0xFFCBC1AB));
  for (final d in const [-1.0, 1.0]) {
    k.poly(p.strip(d * 0.80, d * 1.66), k.t(const Color(0xFFE3DAC7)));
    for (var i = 0; i < 29; i++) {
      final z = 1 + i * 0.42, y = p.y(z);
      k.line(p.x(d * 0.84, z), y, p.x(d * 1.66, z), y, math.max(0.4, 1.3 / z), joint);
    }
    for (final u in const [1.12, 1.40]) {
      k.line(p.x(d * u, 1), p.y(1), p.x(d * u, 40), p.y(40), 0.7, joint);
    }
    k.poly(p.strip(d * 0.775, d * 0.83), k.t(const Color(0xFFF6F1E4)));
    k.poly(p.strip(d * 0.765, d * 0.782), k.t(const Color(0xFF9A958A)));
  }
  // Asfalto, faixa central e faixa de pedestres.
  k.fade(_path(p.strip(-0.77, 0.77)), yH, size.height,
      [mixC(k.t(const Color(0xFF7D8B90)), l.mist, 0.35), k.t(const Color(0xFF66757D)), k.t(const Color(0xFF4C5A62))], const [0, 0.3, 1]);
  for (var i = 0; i < 16; i++) {
    final z = 1 + i * 0.72;
    k.poly(p.tile(-0.018, 0.018, z, z + 0.40), Colors.white.withValues(alpha: 0.95));
  }
  for (var i = 0; i < 9; i++) {
    final u = -0.70 + i * 0.1625;
    k.poly(p.tile(u, u + 0.09, 2.35, 2.75), Colors.white.withValues(alpha: 0.88));
  }
  // Árvores na calçada e postes entre elas.
  for (final (z, d, kind) in const [(12.5, -1.0, 2), (9.6, 1.0, 1), (7.6, -1.0, 0), (5.9, 1.0, 2), (4.6, -1.0, 1), (3.3, 1.0, 0)]) {
    final sc = 4.7 / z * s, far = p.far(z, 18, 0.5);
    _stand(g, p, d * 1.20, z, 1, () {
      switch (kind) {
        case 0:
          Hood.ipe(k, 0, sc, 17 + z * 3, Hood.yellow, far: far * 0.6);
        case 1:
          Hood.tree(k, 0, sc, 31 + z * 2, far: far);
        default:
          Hood.ipe(k, 0, sc, 23 + z * 3, Hood.pink, far: far * 0.6);
      }
    });
  }
  for (var i = 5; i >= 0; i--) {
    final d = i.isOdd ? 1.0 : -1.0, z = 2.72 * math.pow(1.40, i);
    _stand(g, p, d * 0.93, z, 4.9 / z * s, () => _lamp(k), flip: d > 0);
  }
}

Path _path(List<double> p) {
  final path = Path()..moveTo(p[0], p[1]);
  for (var i = 2; i < p.length; i += 2) {
    path.lineTo(p[i], p[i + 1]);
  }
  return path..close();
}

/// Fachada vista de esguelha, entre as profundidades [z0] e [z1].
void _facade(Brush k, _Ground p, double side, double z0, double z1,
    {required double height, required Color wall, required Color roof, required bool tiled, required Color door}) {
  final u = side * 1.66, far = p.far(z0, 20, 0.45), hh = height * p.s;
  // t ao longo da rua (0 perto, 1 longe); v altura (0 chão, 1 topo).
  Offset q(double t, double v) {
    final z = 1 / (1 / z0 + (1 / z1 - 1 / z0) * t);
    return Offset(p.x(u, z), p.y(z) - hh / z * v);
  }

  List<double> flat(List<Offset> o) => [for (final e in o) ...[e.dx, e.dy]];
  void quad(double t0, double v0, double t1, double v1, Color c) => k.poly(flat([q(t0, v0), q(t1, v0), q(t1, v1), q(t0, v1)]), c);

  // Empena virada para a câmera.
  final foot = q(0, 0), top = q(0, 1), back = p.x(u + side * 0.5, z0);
  k.poly([foot.dx, foot.dy, top.dx, top.dy, back, top.dy, back, foot.dy], k.t(mixC(wall, const Color(0xFF40505A), 0.26), far));
  quad(0, 0, 1, 1, k.t(wall, far));
  quad(0, 0, 1, 0.10, k.t(mixC(wall, const Color(0xFF6A4638), 0.45), far));
  if (tiled) {
    final d = q(0.05, 1.26);
    k.poly(flat([q(-0.02, 1), q(1.01, 1), q(0.97, 1.26), d]), k.t(roof, far));
    k.poly([top.dx, top.dy, back, top.dy, (d.dx + back) / 2, d.dy - 2, d.dx, d.dy], k.t(mixC(roof, const Color(0xFF3A2A2A), 0.22), far));
    quad(-0.02, 0.965, 1.01, 1, k.t(mixC(roof, Colors.white, 0.35), far));
  } else {
    quad(-0.015, 0.955, 1.015, 1, k.t(const Color(0xFFFBF3E4), far));
    quad(0, 0.90, 1, 0.955, k.t(mixC(wall, Colors.white, 0.18), far));
  }
  final glass = k.lit ? mixC(const Color(0xFFFFE3A0), k.l.mist, far * 0.5) : mixC(k.t(const Color(0xFF8FC3DB)), k.l.mid, 0.3);
  void window(double t0, double v0, double t1, double v1) {
    quad(t0 - 0.022, v0 - 0.018, t1 + 0.022, v1 + 0.018, k.t(_white, far));
    quad(t0, v0, t1, v1, glass);
  }

  if (tiled) {
    window(0.10, 0.38, 0.30, 0.74);
    window(0.70, 0.38, 0.90, 0.74);
  } else {
    window(0.10, 0.17, 0.30, 0.38);
    window(0.72, 0.17, 0.90, 0.38);
    for (final t in const [0.08, 0.40, 0.72]) {
      window(t, 0.56, t + 0.19, 0.80);
    }
  }
  quad(0.42, 0, 0.58, tiled ? 0.68 : 0.40, k.t(door, far));
}

/// Poste com o braço para o lado da rua.
void _lamp(Brush k) {
  final c = k.t(const Color(0xFF59686A)), n = k.l.lights;
  k.oval(0, 1, 12, 3, const Color(0x33061816));
  k.poly(const [-1.8, 0, -1.1, -104, 1.1, -104, 1.8, 0], c);
  k.sag(0, -103, 20, -108, -2, 1.8, c);
  k.rr(16, -110, 14, 3.6, 1.8, c);
  if (n < 0.1) return;
  k.glow(23, -106, 20, const Color(0xFFFFEFC4), 0.85 * n);
  k.rr(18, -107, 10, 2.2, 1, const Color(0xFFFFFAE8).withValues(alpha: 0.5 + 0.5 * n));
}

/// O parque à frente de quem vai correr: o caminho de terra contorna o lago das
/// capivaras, com o coreto do lado de fora da curva.
void paintParkFront(Canvas g, Size size, double yH, Brush k) {
  final l = k.l, p = _Ground(size.width, size.height, yH), s = p.s;
  // O caminho no chão: reto até [z0] e depois um arco de raio [r] para a direita.
  const z0 = 3.3, r = 8.2, sweep = 1.38, near = 0.86, half = 0.62;
  double mid(double z) {
    if (z <= z0) return 0;
    final d = math.min(z - z0, r * 0.985);
    return r - math.sqrt(r * r - d * d);
  }

  Path trail(double o) {
    const n = 90, start = z0 - near;
    final left = <Offset>[], right = <Offset>[];
    for (var i = 0; i <= n; i++) {
      final t = (start + r * sweep) * math.pow(i / n, 1.5);
      final a = t < start ? 0.0 : math.min((t - start) / r, sweep);
      final cx = r * (1 - math.cos(a)), cz = t < start ? near + t : z0 + r * math.sin(a);
      final nx = math.cos(a) * half * o, nz = -math.sin(a) * half * o;
      left.add(Offset(p.x(cx - nx, cz - nz), p.y(cz - nz)));
      right.add(Offset(p.x(cx + nx, cz + nz), p.y(cz + nz)));
    }
    return Path()..addPolygon([...left, ...right.reversed], true);
  }

  // Bosque do fundo.
  for (var i = 0; i < 15; i++) {
    final z = 15 + 7 * hash01(i + 60), u = -12 + i * 1.75 + hash01(i + 61);
    _stand(g, p, u, z, 1, () => Hood.tree(k, 0, (8.6 + 2.2 * hash01(i + 62)) / z * s, i * 7 + 3, pal: i % 3 == 0 ? Hood.leaf : Hood.deep, far: 0.46));
  }
  g.save();
  g.translate(p.x(1.62, 6.6), p.y(6.3) + 15 * s);
  g.scale(s, s * 1.15);
  Hood.pond(k, 0, 300);
  g.restore();
  _stand(g, p, 0.18, 9.4, 0.70 * s, () => Hood.bandstand(k, 0));

  k.path(trail(1.09), mixC(l.grass, k.t(const Color(0xFF6B5236)), 0.45));
  k.fade(trail(1), yH, size.height,
      [mixC(k.t(const Color(0xFFE6CFA4)), l.mist, 0.3), k.t(const Color(0xFFBFA07A)), k.t(const Color(0xFF7A6349))], const [0, 0.28, 0.84]);
  for (var i = 0; i < 120; i++) {
    final z = 1 / (1 - hash01(i + 400) * 0.86), u = (hash01(i + 500) * 2 - 1) * 0.52;
    k.oval(p.x(u + mid(z), z), p.y(z), (4 + 5 * hash01(i)) / z * s, 2.4 / z * s, k.t(i.isOdd ? const Color(0xFF6E5A42) : const Color(0xFFD9BE94)));
  }
  // Pétalas na beira do caminho.
  for (var i = 0; i < 26; i++) {
    final z = 1 / (1 - hash01(i + 700) * 0.8), u = (i.isOdd ? 1 : -1) * (0.40 + 0.24 * hash01(i + 800));
    k.oval(p.x(u + mid(z), z), p.y(z), 7 / z * s, 3.4 / z * s, k.t(i % 3 == 0 ? Hood.pink[1] : Hood.yellow[1]));
  }

  // Árvores que acompanham a curva, do longe para o perto.
  for (final (z, d, kind, seed) in const [
    (10.6, 1.35, 0, 107), (8.8, 1.50, 3, 95), (7.4, -2.15, 1, 58), (6.1, -1.80, 3, 49), (5.0, -1.72, 0, 37), //
    (4.1, -1.50, 1, 25), (3.35, -1.62, 2, 12), (3.0, 1.70, 0, 71), (2.75, -1.46, 0, 3),
  ]) {
    final sc = 6.6 / z * s, far = p.far(z, 16, 0.5);
    _stand(g, p, mid(z) + d, z, 1, () {
      kind > 1
          ? Hood.ipe(k, 0, sc * 0.95, seed, kind == 2 ? Hood.yellow : Hood.pink, far: far * 0.6)
          : Hood.tree(k, 0, sc * (1 + 0.18 * hash01(seed)), seed, pal: kind == 1 ? Hood.leaf : Hood.deep, far: far);
    });
  }
  for (final (z, u, m) in const [(4.95, 2.02, 0.60), (4.85, 1.60, 0.38)]) {
    _stand(g, p, mid(z) + u, z, 6.2 / z * s, () => Hood.capybara(k, 0, m));
  }
  for (final (z, d) in const [(6.9, 0.84), (4.7, -0.84), (3.35, 1.04)]) {
    _stand(g, p, mid(z) + d, z, 4.6 / z * s, () => Hood.globe(k, 0));
  }
  _stand(g, p, -1.02, 3.0, 4.2 / 3.0 * s, () => Hood.bench(k, 0));
}

/// A estrada do pedal: asfalto entre campos, faixa amarela e árvores soltas.
void paintRoadFront(Canvas g, Size size, double yH, Brush k) {
  final l = k.l, p = _Ground(size.width, size.height, yH), s = p.s;
  k.poly(p.strip(-0.98, 0.98), mixC(l.grass, k.t(const Color(0xFFB79A6E)), 0.55));
  k.fade(_path(p.strip(-0.88, 0.88)), yH, size.height,
      [mixC(k.t(const Color(0xFF7D8B90)), l.mist, 0.35), k.t(const Color(0xFF5C6B73)), k.t(const Color(0xFF45535B))], const [0, 0.3, 1]);
  for (final (a, b) in const [(-0.84, -0.815), (0.815, 0.84)]) {
    k.poly(p.strip(a, b), Colors.white.withValues(alpha: 0.92));
  }
  for (var i = 0; i < 16; i++) {
    final z = 1 + i * 0.66;
    k.poly(p.tile(-0.017, 0.017, z, z + 0.36), const Color(0xFFFFC53D));
  }
  // Cerca de sítio e árvores.
  final wood = k.t(const Color(0xFF9A7650));
  for (final d in const [-1.0, 1.0]) {
    for (final h in const [58.0, 32.0]) {
      final path = Path()..moveTo(p.x(d * 1.30, 2), p.y(2) - h / 2 * s);
      for (var z = 2.4; z < 26; z *= 1.2) {
        path.lineTo(p.x(d * 1.30, z), p.y(z) - h / z * s);
      }
      k.stroke(path, 1.4, wood);
    }
    for (var i = 0; i < 12; i++) {
      final z = 2.45 * math.pow(1.22, i);
      k.line(p.x(d * 1.30, z), p.y(z), p.x(d * 1.30, z), p.y(z) - 72 / z * s, math.max(0.7, 9 / z), wood);
    }
  }
  for (final (z, u, kind) in const [(12.0, 2.0, 1), (10.5, -2.6, 0), (8.4, -1.9, 1), (6.8, 2.6, 2), (5.6, -2.3, 2), (4.4, 1.9, 1), (3.7, -1.8, 1)]) {
    final sc = 5.4 / z * s, far = p.far(z, 18, 0.5);
    _stand(g, p, u, z, 1, () {
      kind == 1
          ? Hood.tree(k, 0, sc * 1.1, 31 + z * 5, pal: z.floor().isEven ? Hood.leaf : Hood.deep, far: far)
          : Hood.ipe(k, 0, sc, 23 + z * 3, kind == 0 ? Hood.pink : Hood.yellow, far: far * 0.6);
    });
  }
}
