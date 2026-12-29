import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';

import '../../core/theme.dart';
import '../../domain/route_profile.dart';
import '../widgets/pace_ui.dart';
import 'guara_rig.dart';
import 'noise.dart';

/// Cor do ritmo, de 0 (o mais lento) a 1 (o mais rápido), na escala [Greens.ramp].
Color effortColor(double t, List<Color> ramp) {
  final x = t.clamp(0.0, 1.0) * (ramp.length - 1);
  final i = math.min(x.floor(), ramp.length - 2);
  return Color.lerp(ramp[i], ramp[i + 1], x - i)!;
}

/// O percurso como uma maquete sobre um pedestal: a parede sobe com a
/// altitude (ou o ritmo), a cor é o ritmo, e dá para girar com o dedo.
class RouteSculpture extends StatefulWidget {
  final RouteProfile profile;

  /// Onde o Guará está, de 0 (largada) a 1 (chegada).
  final ValueListenable<double> cursor;

  /// Ele está correndo (replay)?
  final ValueListenable<bool> running;
  final bool celebrate;

  /// Desenha o Guará sobre o percurso.
  final bool guara;
  const RouteSculpture({super.key, required this.profile, required this.cursor, required this.running, this.celebrate = false, this.guara = true});

  @override
  State<RouteSculpture> createState() => _RouteSculptureState();
}

class _RouteSculptureState extends State<RouteSculpture> with TickerProviderStateMixin {
  late final AnimationController _rise = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final AnimationController _yaw = AnimationController.unbounded(vsync: this);
  late final Ticker _ticker = createTicker((d) => _sec.value = d.inMicroseconds / 1e6);
  final _sec = ValueNotifier<double>(0);
  late _Mesh _mesh;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    widget.running.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ramp = Pal.of(context).greens.ramp;
    if (_started) {
      if (ramp != _mesh.ramp) _mesh = _Mesh(widget.profile, ramp);
      return;
    }
    _started = true;
    _mesh = _Mesh(widget.profile, ramp);
    final best = _mesh.bestYaw;
    if (motionOn(context)) {
      _yaw.value = best - 0.9;
      _rise.forward();
      _yaw.animateTo(best, duration: const Duration(milliseconds: 1900), curve: Curves.easeOutCubic);
    } else {
      _yaw.value = best;
      _rise.value = 1;
    }
    _sync();
  }

  @override
  void didUpdateWidget(RouteSculpture old) {
    super.didUpdateWidget(old);
    if (old.running != widget.running) {
      old.running.removeListener(_sync);
      widget.running.addListener(_sync);
    }
    if (old.profile != widget.profile) _mesh = _Mesh(widget.profile, _mesh.ramp);
  }

  /// O corpo do Guará só se mexe enquanto corre (ou comemora).
  void _sync() {
    final on = (widget.running.value || widget.celebrate) && motionOn(context);
    if (on && !_ticker.isActive) _ticker.start();
    if (!on && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    widget.running.removeListener(_sync);
    _rise.dispose();
    _yaw.dispose();
    _ticker.dispose();
    _sec.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final what = switch (widget.profile.height) {
      RouteHeight.altitude => 'a altitude',
      RouteHeight.pace => 'o ritmo',
      RouteHeight.laps => 'o avanço nas voltas',
    };
    return Semantics(
      label: 'Maquete do percurso. A altura mostra $what e a cor mostra o ritmo. Arraste para girar.',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _yaw.stop(),
        onHorizontalDragUpdate: (d) => _yaw.value -= d.delta.dx * 0.011,
        onHorizontalDragEnd: (d) {
          final v = -(d.primaryVelocity ?? 0) * 0.011;
          if (v.abs() > 0.2 && motionOn(context)) _yaw.animateWith(FrictionSimulation(0.08, _yaw.value, v.clamp(-9.0, 9.0)));
        },
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _SculpturePainter(_mesh, _yaw, _rise, widget.cursor, widget.running, widget.celebrate, widget.guara, _sec),
          ),
        ),
      ),
    );
  }
}

/// Geometria pronta: posições normalizadas (raio 1), alturas e cores.
class _Mesh {
  final RouteProfile p;
  final List<Color> ramp;
  late final Float64List x, y, h;

  /// Pé da parede (0 = chão). Com voltas repetidas, cada volta é uma faixa
  /// que começa onde a anterior terminou.
  late final Float64List foot;
  late final List<Color> color, dark;
  late final List<(int, String)> marks;
  final Map<String, TextPainter> _labels = {}, _halos = {};

  _Mesh(this.p, this.ramp) {
    final n = p.s.length;
    final r = p.radius;
    x = Float64List(n);
    y = Float64List(n);
    h = Float64List(n);
    foot = Float64List(n);
    color = List.filled(n, Colors.white);
    dark = List.filled(n, Colors.white);
    // Desloca um pouco para a direita de quem corre: ida e volta pela mesma
    // rua viram duas paredes lado a lado.
    final off = p.height == RouteHeight.laps ? 0.0 : 0.016;
    for (var i = 0; i < n; i++) {
      final a = p.s[math.max(0, i - 2)], b = p.s[math.min(n - 1, i + 2)];
      final dx = b.x - a.x, dy = b.y - a.y, len = math.sqrt(dx * dx + dy * dy);
      final nx = len == 0 ? 0.0 : -dy / len, ny = len == 0 ? 0.0 : dx / len;
      x[i] = p.s[i].x / r + nx * off;
      y[i] = p.s[i].y / r + ny * off;
      h[i] = p.lift(i);
      if (p.height == RouteHeight.laps) foot[i] = math.max(0.0, h[i] - 0.94 / p.passes);
      color[i] = effortColor(p.effort(p.s[i].pace), ramp);
      dark[i] = Color.lerp(const Color(0xFF0B2A20), color[i], 0.30)!;
    }
    final step = p.km <= 14 ? 1 : (p.km <= 32 ? 5 : 10);
    marks = [
      // A chegada já tem a bandeira: o último número só entra se couber.
      for (var k = step; k < p.km - math.max(0.3, p.km * 0.03); k += step) ((k / p.km * (n - 1)).round(), '$k'),
    ];
  }

  TextPainter label(String t) => _labels.putIfAbsent(
        t,
        () => TextPainter(
          text: TextSpan(text: t, style: numStyle(17, color: Colors.white)),
          textDirection: TextDirection.ltr,
        )..layout(),
      );

  TextPainter halo(String t) => _halos.putIfAbsent(
        t,
        () => TextPainter(
          text: TextSpan(
            text: t,
            style: numStyle(17, color: Colors.white).copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 4
                ..strokeJoin = StrokeJoin.round
                ..color = const Color(0xD90A2A20),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
      );

  /// Alcance do ponto mais alto acima do centro, em raios, na pior rotação.
  double reach(double rel, double sp, double cp) {
    var top = 0.0;
    for (var i = 0; i < x.length; i++) {
      top = math.max(top, math.sqrt(x[i] * x[i] + y[i] * y[i]) * sp + (0.10 + h[i] * rel) * cp);
    }
    return top;
  }

  /// Giro em que os trechos altos ficam atrás e não escondem o resto.
  double get bestYaw {
    var best = 0.5, score = -double.infinity;
    for (var k = 0; k < 24; k++) {
      final a = k / 24 * 2 * math.pi;
      var s = 0.0, wide = 0.0, lo = 9.0, hi = -9.0;
      for (var i = 0; i < x.length; i++) {
        final u = x[i] * math.cos(a) - y[i] * math.sin(a), v = x[i] * math.sin(a) + y[i] * math.cos(a);
        s -= v * (h[i] - 0.5);
        lo = math.min(lo, u);
        hi = math.max(hi, u);
      }
      wide = hi - lo;
      final t = s / x.length * 1.6 + wide * 0.35;
      if (t > score) {
        score = t;
        best = a;
      }
    }
    return best;
  }
}

class _SculpturePainter extends CustomPainter {
  final _Mesh m;
  final Animation<double> yaw, rise;
  final ValueListenable<double> cursor;
  final ValueListenable<bool> running;
  final bool celebrate, guara;
  final ValueListenable<double> sec;
  _SculpturePainter(this.m, this.yaw, this.rise, this.cursor, this.running, this.celebrate, this.guara, this.sec)
      : super(repaint: Listenable.merge([yaw, rise, cursor, running, sec]));

  static const _pitch = 0.86;

  @override
  void paint(Canvas g, Size size) {
    final cx = size.width / 2, cy = size.height * 0.552;
    final c = math.cos(yaw.value), s = math.sin(yaw.value);
    final sp = math.sin(_pitch), cp = math.cos(_pitch);
    // Cabe inteiro na altura, com o Guará em pé no ponto mais alto lá atrás.
    final rel = m.p.height == RouteHeight.laps ? 0.74 : 0.44;
    final scale = math.min(size.width * 0.358, (cy + 12) / (m.reach(rel, sp, cp) * 0.94 + 0.46));
    final tall = scale * rel;
    final up = Curves.easeOutCubic.transform(rise.value);

    // Projeta um ponto do plano (raio 1) na altura z (em pixels).
    Offset pr(double x, double y, double z) {
      final u = (x * c - y * s) * scale, v = (x * s + y * c) * scale;
      final f = 1 / (1 - v * cp / 980);
      return Offset(cx + u * f, cy + (v * sp - z * cp) * f);
    }

    double z(int i) => (scale * 0.10 + m.h[i] * tall) * up;
    double z0(int i) => m.foot[i] <= 0 ? 0 : (scale * 0.10 + m.foot[i] * tall) * up;

    // Pedestal.
    Path disc(double r, double dz) {
      final p = Path();
      for (var i = 0; i <= 90; i++) {
        final a = i / 90 * 2 * math.pi;
        final o = pr(math.cos(a) * r, math.sin(a) * r, dz);
        i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
      }
      return p..close();
    }

    const rim = 1.26;
    g.drawPath(disc(rim, -scale * 0.115), Paint()..color = const Color(0xFF05100C));
    g.drawPath(disc(rim, -scale * 0.06), Paint()..color = const Color(0xFF0E2A20));
    g.drawPath(
      disc(rim, 0),
      Paint()..shader = ui.Gradient.radial(Offset(cx, cy - scale * 0.15), scale * 1.35, const [Color(0xFF1F5140), Color(0xFF133528)]),
    );
    for (final r in const [rim, 1.0, 0.75, 0.5, 0.25]) {
      g.drawPath(
        disc(r, 0),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r == rim ? 1.3 : 0.8
          ..color = const Color(0xFFB4EBD4).withValues(alpha: r == rim ? 0.5 : 0.10),
      );
    }

    final n = m.x.length;
    // Sombra do traçado no chão.
    final sh = Path();
    for (var i = 0; i < n; i++) {
      final o = pr(m.x[i] + 0.03, m.y[i] + 0.05, 0);
      i == 0 ? sh.moveTo(o.dx, o.dy) : sh.lineTo(o.dx, o.dy);
    }
    g.drawPath(
      sh,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = scale * 0.055
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0x59020C08),
    );

    // Paredes de trás para a frente, em faixas de profundidade.
    final depth = Float64List(n - 1);
    final order = List<int>.generate(n - 1, (i) => i);
    for (var i = 0; i < n - 1; i++) {
      final mx = (m.x[i] + m.x[i + 1]) / 2, my = (m.y[i] + m.y[i + 1]) / 2;
      depth[i] = mx * s + my * c;
    }
    order.sort((a, b) => depth[a].compareTo(depth[b]));

    // O Guará entra na fila de profundidade, para passar atrás das paredes.
    final at = cursor.value.clamp(0.0, 1.0) * (n - 1);
    final gi = math.min(at.floor(), n - 2);
    final gDepth = depth[gi] + 0.02;
    var drawn = false;

    const bins = 26;
    final per = (order.length / bins).ceil();
    final wall = Paint()..color = Colors.white;
    for (var b = 0; b < order.length; b += per) {
      final end = math.min(order.length, b + per);
      final k = end - b;
      final pos = Float32List(k * 12);
      final col = Int32List(k * 6);
      for (var q = 0; q < k; q++) {
        final i = order[b + q];
        final a0 = pr(m.x[i], m.y[i], z0(i)), b0 = pr(m.x[i + 1], m.y[i + 1], z0(i + 1));
        final a1 = pr(m.x[i], m.y[i], z(i)), b1 = pr(m.x[i + 1], m.y[i + 1], z(i + 1));
        final ang = math.atan2(b0.dy - a0.dy, b0.dx - a0.dx);
        final lit = 0.70 + 0.30 * math.cos(ang).abs();
        final top = Color.lerp(const Color(0xFF06231A), m.color[i], lit)!.toARGB32(), low = m.dark[i].withValues(alpha: m.foot[i] > 0 ? 0.94 : 0.78).toARGB32();
        final v = [a0, b0, b1, a0, b1, a1];
        final cc = [low, low, top, low, top, top];
        for (var t = 0; t < 6; t++) {
          pos[q * 12 + t * 2] = v[t].dx;
          pos[q * 12 + t * 2 + 1] = v[t].dy;
          col[q * 6 + t] = cc[t];
        }
      }
      final verts = ui.Vertices.raw(ui.VertexMode.triangles, pos, colors: col);
      g.drawVertices(verts, BlendMode.modulate, wall);
      verts.dispose();
      for (var q = 0; q < k; q++) {
        final i = order[b + q];
        g.drawLine(
          pr(m.x[i], m.y[i], z(i)),
          pr(m.x[i + 1], m.y[i + 1], z(i + 1)),
          Paint()
            ..color = Color.lerp(m.color[i], Colors.white, 0.32)!
            ..strokeWidth = scale * 0.026
            ..strokeCap = StrokeCap.round,
        );
      }
      if (!drawn && depth[order[end - 1]] >= gDepth) {
        drawn = true;
        _guara(g, pr, at, gi, z, scale);
      }
    }

    if (rise.value > 0.6) {
      final fade = ((rise.value - 0.6) / 0.4).clamp(0.0, 1.0);
      for (final (i, t) in m.marks) {
        final o = pr(m.x[i], m.y[i], z(i));
        // O número fica ao lado da fita, na perpendicular: para cima quando dá,
        // para fora quando a fita sobe reta na tela.
        final i0 = math.max(0, i - 3), i1 = math.min(n - 1, i + 3);
        final d = pr(m.x[i1], m.y[i1], z(i1)) - pr(m.x[i0], m.y[i0], z(i0));
        var nv = d.distance == 0 ? const Offset(0, -1) : Offset(-d.dy, d.dx) / d.distance;
        if (nv.dy.abs() < 0.35 ? (nv.dx * (o.dx - cx) < 0) : nv.dy > 0) nv = -nv;
        final l = m.label(t);
        final far = nv.dx.abs() * l.width / 2 + nv.dy.abs() * l.height * 0.36 + 7;
        g.save();
        g.translate(o.dx + nv.dx * far, o.dy + nv.dy * far);
        g.scale(fade);
        final at0 = Offset(-l.width / 2, -l.height / 2);
        m.halo(t).paint(g, at0);
        l.paint(g, at0);
        g.restore();
      }
      // O mastro fica ao lado, para o Guará não parar em cima dele.
      final side = Offset(scale * 0.10, 0);
      _flag(g, pr(m.x[n - 1], m.y[n - 1], z0(n - 1)) + side, pr(m.x[n - 1], m.y[n - 1], z(n - 1)) + side, scale * fade);
    }
    if (!drawn) _guara(g, pr, at, gi, z, scale);
  }

  void _flag(Canvas g, Offset foot, Offset top, double scale) {
    final h = scale * 0.30, c = scale * 0.045;
    final tip = top - Offset(0, h);
    g.drawLine(foot, tip, Paint()
      ..color = Colors.white
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round);
    for (var i = 0; i < 3; i++) {
      for (var k = 0; k < 4; k++) {
        g.drawRect(Rect.fromLTWH(tip.dx + k * c, tip.dy + i * c, c, c), Paint()..color = (i + k).isEven ? Colors.white : const Color(0xFF0B1D17));
      }
    }
  }

  void _guara(Canvas g, Offset Function(double, double, double) pr, double at, int i, double Function(int) z, double scale) {
    if (!guara || rise.value < 0.5) return;
    final t = at - i;
    final o = pr(lerpD(m.x[i], m.x[i + 1], t), lerpD(m.y[i], m.y[i + 1], t), lerpD(z(i), z(i + 1), t));
    final a = pr(m.x[math.max(0, i - 3)], m.y[math.max(0, i - 3)], 0), b = pr(m.x[math.min(m.x.length - 1, i + 4)], m.y[math.min(m.x.length - 1, i + 4)], 0);
    final d = b - a;
    final f = d.distance == 0 ? 1.0 : d.dx / d.distance;
    final run = running.value;
    final turn = (f >= 0 ? 1.0 : -1.0) * math.max(f.abs(), run ? 0.25 : 0.7);
    final k = scale * 0.0030 * smooth(0.5, 0.8, rise.value);
    g.save();
    g.translate(o.dx, o.dy - 1);
    g.scale(k * turn, k);
    paintGuara(
      g,
      run
          ? GuaraState.run(sec.value / 0.54)
          : celebrate
              ? GuaraState.celebrate(sec.value / 1.5)
              : GuaraState.idle(0.2),
      shadow: null,
    );
    g.restore();
  }

  @override
  bool shouldRepaint(_SculpturePainter o) => o.m != m || o.celebrate != celebrate || o.guara != guara;
}
