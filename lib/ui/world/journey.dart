import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import 'noise.dart';
import 'sky.dart';
import 'trail.dart';
import 'trail_scene.dart';
import 'world_scene.dart';

/// Um passeio pela trilha do lago com a câmera acompanhando o Guará: das
/// hortênsias às capivaras e à pontinha, e cada parada tem uma placa. A última
/// é a chegada.
class JourneyScene extends StatefulWidget {
  final SkyInfo sky;

  /// Parada atual (0 = largada).
  final int stop;
  final int stops;

  /// Pose do Guará em cada parada; no caminho ele corre.
  final GuaraPose Function(int stop) pose;

  /// Altura, na cena, em que o papel começa a cobrir a trilha.
  final double anchor;

  /// Ver [TrailScene.shallow].
  final double? shallow;

  /// Onde termina o que vai escrito no céu: nuvens e aves ficam abaixo disso.
  final double clear;
  const JourneyScene({super.key, required this.sky, required this.stop, required this.stops, required this.pose, required this.anchor, required this.clear, this.shallow});

  @override
  State<JourneyScene> createState() => _JourneySceneState();
}

class _JourneySceneState extends State<JourneyScene> with SingleTickerProviderStateMixin {
  late final AnimationController _cam = AnimationController.unbounded(vsync: this, value: widget.stop.toDouble());
  bool _moving = false;
  bool _back = false;

  @override
  void didUpdateWidget(JourneyScene old) {
    super.didUpdateWidget(old);
    if (old.stop == widget.stop) return;
    if (!motionOn(context)) {
      _cam.value = widget.stop.toDouble();
      return;
    }
    setState(() {
      _moving = true;
      _back = widget.stop < old.stop;
    });
    _cam.animateTo(widget.stop.toDouble(), duration: const Duration(milliseconds: 1150), curve: Curves.easeInOutCubic).whenComplete(() {
      if (mounted) setState(() => _moving = false);
    });
  }

  @override
  void dispose() {
    _cam.dispose();
    super.dispose();
  }

  /// Tamanho do Guará e pontos por unidade da trilha.
  static const _size = 158.0, _unit = _size / 99;

  /// Ponto da trilha na borda esquerda em cada parada (a chegada fica sobre o
  /// Guará, a 40% da largura).
  double _camAt(double v, double w) {
    final at = [Trail.home + 64, Trail.flowers + 30, Trail.ipe + 24, Trail.capybaras, Trail.bridge - 10, Trail.arch - w * 0.40 / _unit];
    final x = (v / widget.stops * (at.length - 1)).clamp(0.0, at.length - 1.0);
    final i = math.min(x.floor(), at.length - 2);
    return lerpD(at[i], at[i + 1], x - i);
  }

  @override
  Widget build(BuildContext context) {
    final sky = widget.sky, a = widget.anchor;
    final ground = a - 54 * _unit, horizon = ground - 40 * _unit;
    final finish = widget.stop == widget.stops && !_moving;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      return Stack(
        children: [
          Positioned.fill(
            child: TrailScene(
              sky: sky,
              horizon: horizon,
              ground: ground,
              scale: _unit,
              shallow: widget.shallow,
              cam: () => _camAt(_cam.value, w),
              tick: _cam,
              moving: _moving,
              // O trecho de agora e os vizinhos, para onde ele pode ir.
              span: (_camAt(math.max(0.0, widget.stop - 1.0), w), _camAt(math.min(widget.stops.toDouble(), widget.stop + 1.0), w)),
              arch: 'CHEGADA',
              // À direita do nome do app, nunca atrás dele.
              body: Offset(0.90, sky.bodyAt.y),
              clear: math.max(widget.clear, horizon * 0.20),
              runner: Positioned.fill(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: IgnorePointer(
                        child: RepaintBoundary(
                          child: CustomPaint(painter: _SignsPainter(_cam, ground, _unit, widget.stops, (v) => _camAt(v, w))),
                        ),
                      ),
                    ),
                    Positioned(
                      left: w * 0.40 - _size / 2,
                      top: ground + Trail.feet * _unit + _size * 0.045 - _size * 170 / 160,
                      child: SceneLight(
                        look: sky.look,
                        child: Transform.flip(flipX: _moving && _back, child: Guara(pose: _moving ? GuaraPose.run : widget.pose(widget.stop), size: _size)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (finish)
            Positioned.fill(
              child: IgnorePointer(
                child: SceneClock(builder: (context, sec) => CustomPaint(painter: _ConfettiPainter(sec, a))),
              ),
            ),
        ],
      );
    });
  }
}

/// Placas das paradas, na beira da trilha.
class _SignsPainter extends CustomPainter {
  final Animation<double> cam;
  final double ground, unit;
  final int stops;
  final double Function(double stop) at;
  _SignsPainter(this.cam, this.ground, this.unit, this.stops, this.at) : super(repaint: cam);

  @override
  void paint(Canvas g, Size s) {
    final x0 = at(cam.value);
    for (var i = 1; i < stops; i++) {
      _sign(g, Offset((at(i.toDouble()) - x0) * unit + s.width * 0.80, ground + 9 * unit), '$i');
    }
  }

  void _sign(Canvas g, Offset foot, String t) {
    if (foot.dx < -60 || foot.dx > 3000) return;
    final post = Paint()..color = const Color(0xFF0B2019);
    g.drawRect(Rect.fromLTWH(foot.dx - 2.5, foot.dy - 74, 5, 74), post);
    final board = Rect.fromCenter(center: foot - const Offset(0, 88), width: 52, height: 48);
    g.drawRRect(RRect.fromRectAndRadius(board, const Radius.circular(10)), Paint()..color = Colors.white);
    g.drawRRect(RRect.fromRectAndRadius(board.deflate(3.5), const Radius.circular(7)), Paint()..color = PaceColors.mintInk);
    final tp = TextPainter(text: TextSpan(text: t, style: numStyle(33, color: Colors.white, height: 1)), textDirection: TextDirection.ltr)..layout();
    tp.paint(g, board.center - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_SignsPainter o) => o.ground != ground || o.stops != stops;
}

/// Papel picado caindo na chegada.
class _ConfettiPainter extends CustomPainter {
  final ValueListenable<double> sec;
  final double ground;
  _ConfettiPainter(this.sec, this.ground) : super(repaint: sec);

  static const _colors = [PaceColors.gold, PaceColors.mintBright, Colors.white, PaceColors.youBright];

  @override
  void paint(Canvas g, Size s) {
    for (var i = 0; i < 64; i++) {
      final v = 62 + 58 * hash01(i + 3);
      final y = (hash01(i + 77) * ground + sec.value * v) % (ground - 30);
      final x = hash01(i + 11) * s.width + 16 * math.sin(sec.value * (1.2 + hash01(i)) + i);
      final turn = math.cos(sec.value * (3 + 3 * hash01(i + 5)) + i);
      g.save();
      g.translate(x, y);
      g.rotate(i + sec.value * 0.8);
      g.scale(1, turn.abs().clamp(0.15, 1.0));
      g.drawRect(const Rect.fromLTWH(-3.5, -5, 7, 10), Paint()..color = _colors[i % 4]);
      g.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter o) => o.ground != ground;
}
