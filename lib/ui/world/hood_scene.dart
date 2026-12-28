import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'hood.dart';
import 'brush.dart';
import 'sky.dart';
import 'world_paint.dart';
import 'world_scene.dart';

/// Pinta um trecho do bairro: [ground] é a altura do chão na tela, [scale]
/// quantos pontos vale uma unidade e [cam] o ponto do bairro na borda esquerda.
void paintHoodStretch(
  Canvas g,
  Size s,
  SkyLook look, {
  required double ground,
  required double scale,
  required double cam,
  String? arch,
  bool dashes = true,
  double? still,
}) {
  final k = Brush(g, look), w = s.width / scale;
  g.save();
  g.translate(0, ground);
  g.scale(scale);
  Hood.paintBackdrop(k, cam, w);
  g.translate(-cam, 0);
  Hood.paintGround(k, cam, w, (s.height - ground) / scale + 1);
  if (dashes) Hood.paintDashes(k, cam, w);
  Hood.paint(k, cam, w);
  if (still != null) Hood.paintLife(k, cam, w, still);
  if (arch != null && Hood.arch - cam < w + 90) Hood.paintArch(k, Hood.arch, arch);
  g.restore();
}

/// O bairro como cenário: céu parado, nuvens atrás das casas, a rua (guardada
/// como imagem quando a câmera para) e, por cima, o que se mexe e a chuva.
class HoodScene extends StatelessWidget {
  final SkyInfo sky;

  /// Horizonte e chão, em pontos da tela, e a escala do bairro.
  final double horizon, ground, scale;

  /// Ponto do bairro na borda esquerda, agora.
  final double Function() cam;

  /// Avisa quando a câmera anda. Com [moving], a rua é pintada quadro a quadro.
  final Listenable? tick;
  final bool moving;

  /// Texto do pórtico de chegada (null = sem pórtico).
  final String? arch;
  final bool dashes;

  /// Sol ou lua num lugar fixo (frações da largura e do horizonte) e reforço
  /// do alto do céu para apoiar um texto.
  final Offset? body;
  final double weight;
  final bool birds, running;

  const HoodScene({
    super.key,
    required this.sky,
    required this.horizon,
    required this.ground,
    required this.scale,
    required this.cam,
    this.tick,
    this.moving = false,
    this.arch,
    this.dashes = true,
    this.body,
    this.weight = 0,
    this.birds = true,
    this.running = true,
  });

  @override
  Widget build(BuildContext context) {
    void street(Canvas g, Size s) => paintHoodStretch(g, s, sky.look, ground: ground, scale: scale, cam: cam(), arch: arch, dashes: dashes);
    final at = body;
    return Stack(
      children: [
        Positioned.fill(
          child: StillScene(
            sceneKey: (skyKey(sky), horizon.round(), at, weight),
            paint: (g, s) {
              paintSky(g, s, horizon, sky, body: at == null ? null : Offset(s.width * at.dx, horizon * at.dy), weight: weight);
              paintSerra(g, s, horizon, sky);
              paintField(g, s, horizon + 6, sky.look);
            },
          ),
        ),
        Positioned.fill(child: LivingSky(info: sky, horizon: horizon, running: running, birds: birds, part: SkyPart.back)),
        Positioned.fill(
          child: moving
              ? RepaintBoundary(child: CustomPaint(painter: _StreetPainter(street, tick)))
              : StillScene(sceneKey: (skyKey(sky), ground.round(), scale, arch, dashes, (cam() * 4).round()), paint: street),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: SceneClock(
              running: running,
              builder: (context, sec) => RepaintBoundary(child: CustomPaint(painter: _HoodLifePainter(sky.look, ground, scale, cam, sec, moving ? tick : null))),
            ),
          ),
        ),
        Positioned.fill(child: LivingSky(info: sky, horizon: horizon, running: running, part: SkyPart.front)),
      ],
    );
  }
}

class _StreetPainter extends CustomPainter {
  final ScenePaint street;
  _StreetPainter(this.street, Listenable? tick) : super(repaint: tick);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    street(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StreetPainter o) => true;
}

class _HoodLifePainter extends CustomPainter {
  final SkyLook look;
  final double ground, scale;
  final double Function() cam;
  final ValueListenable<double> sec;

  /// Onde a câmera estava na montagem: parada, ela só muda com a tela.
  final double _at;
  _HoodLifePainter(this.look, this.ground, this.scale, this.cam, this.sec, Listenable? tick)
      : _at = cam(),
        super(repaint: tick == null ? sec : Listenable.merge([sec, tick]));

  @override
  void paint(Canvas g, Size s) {
    final x = cam();
    g.save();
    g.clipRect(Offset.zero & s);
    g.translate(0, ground);
    g.scale(scale);
    g.translate(-x, 0);
    Hood.paintLife(Brush(g, look), x, s.width / scale, sec.value);
    g.restore();
  }

  @override
  bool shouldRepaint(_HoodLifePainter o) => o.look != look || o.ground != ground || o.scale != scale || o._at != _at;
}
