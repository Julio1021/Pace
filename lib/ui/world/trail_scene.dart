import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../widgets/pace_ui.dart';
import 'birds.dart';
import 'brush.dart';
import 'scene_rise.dart';
import 'scenery.dart';
import 'sky.dart';
import 'trail.dart';
import 'world_paint.dart';
import 'world_scene.dart';

/// Pinta um trecho da trilha sem animação (cartões e imagens salvas). [ground] é
/// a altura da trilha, [scale] quantos pontos vale uma unidade e [cam] o ponto
/// da trilha na borda esquerda. As imagens precisam já ter chegado.
void paintTrail(Canvas g, Size s, SkyInfo sky, {required double ground, required double scale, required double cam, double? still}) {
  final w = s.width / scale;
  void units(void Function() f) {
    g.save();
    g.translate(0, ground);
    g.scale(scale);
    f();
    g.restore();
  }

  units(() => Trail.paintBack(g, sky, cam));
  final shore = ground + Trail.shore * scale;
  if (shore < s.height) {
    final im = _snapshot(s, ground, 1, (c) {
      paintSky(c, s, ground - 50 * scale, sky);
      c.translate(0, ground);
      c.scale(scale);
      Trail.paintBack(c, sky, cam);
      Trail.paintNear(c, sky, cam, w);
    });
    paintMirror(g, Rect.fromLTRB(0, shore - 4 * scale, s.width, s.height), im, sky, still ?? 6.5, unit: scale);
    im.dispose();
  }
  units(() {
    Trail.paintNear(g, sky, cam, w);
    Trail.paintFront(g, sky, cam, w);
    if (still != null) {
      g.translate(-cam, 0);
      Trail.paintLife(Brush(g, sky.look), cam, w, still);
    }
  });
}

/// Foto do que fica acima da água, para o reflexo.
ui.Image _snapshot(Size s, double ground, double k, void Function(Canvas g) paint) {
  final rec = ui.PictureRecorder();
  final g = Canvas(rec)..scale(k);
  g.clipRect(Rect.fromLTWH(0, 0, s.width, ground));
  paint(g);
  final pic = rec.endRecording();
  final im = pic.toImageSync(math.max(1, (s.width * k).ceil()), math.max(1, (ground * k).ceil()));
  pic.dispose();
  return im;
}

/// Assusta as aves da margem: cada toque levanta uma revoada.
class FlockCall extends ChangeNotifier {
  Offset? _from;
  int _turn = -1;

  /// Levanta voo a partir de [from], em pontos da cena.
  void takeOff(Offset from) {
    _from = from;
    _turn++;
    notifyListeners();
  }
}

/// Luz da hora sobre uma figura da cena.
class SceneLight extends StatelessWidget {
  final SkyLook look;
  final Widget child;
  const SceneLight({super.key, required this.look, required this.child});

  @override
  Widget build(BuildContext context) => ColorFiltered(colorFilter: ColorFilter.mode(look.onBody, BlendMode.modulate), child: child);
}

/// A trilha do lago como cenário: céu parado, nuvens atrás da serra, a paisagem
/// (guardada como imagem quando a câmera para), o lago com o reflexo vivo e, por
/// cima, pétalas, aves e a chuva.
class TrailScene extends StatefulWidget {
  final SkyInfo sky;

  /// Horizonte e trilha, em pontos da tela, e a escala da cena.
  final double horizon, ground, scale;

  /// Ponto da trilha na borda esquerda, agora.
  final double Function() cam;

  /// Avisa quando a câmera anda. Com [moving], a paisagem é pintada quadro a
  /// quadro.
  final Listenable? tick;
  final bool moving;

  /// Por onde a câmera ainda vai passar (menor e maior ponto): essas imagens
  /// são abertas antes.
  final (double, double)? span;

  /// Texto do pórtico de chegada (null = sem pórtico).
  final String? arch;

  /// Sol ou lua num lugar fixo (frações da largura e do horizonte) e reforço
  /// do alto do céu para apoiar um texto.
  final Offset? body;
  final double weight;

  /// Onde termina o texto sobre o céu: nuvens e aves ficam abaixo disso.
  final double? clear;
  final bool birds, running;
  final FlockCall? call;

  /// Quem corre na trilha, entre a paisagem e as plantas da margem.
  final Widget? runner;

  /// Altura da cena sem o lago fundo. No vidro translúcido a cena é mais alta que isso:
  /// daí para baixo só há água, que aparece por trás da folha, com as [pads].
  final double? shallow;
  final List<Pad> pads;

  const TrailScene({
    super.key,
    required this.sky,
    required this.horizon,
    required this.ground,
    required this.scale,
    required this.cam,
    this.tick,
    this.moving = false,
    this.span,
    this.arch,
    this.body,
    this.weight = 0,
    this.clear,
    this.birds = true,
    this.running = true,
    this.call,
    this.runner,
    this.shallow,
    this.pads = const [],
  });

  @override
  State<TrailScene> createState() => _TrailSceneState();
}

class _TrailSceneState extends State<TrailScene> {
  ui.Image? _mirror;
  Object? _mirrorKey;
  final _deep = DeepWater();

  @override
  void dispose() {
    _mirror?.dispose();
    _deep.dispose();
    super.dispose();
  }

  void _back(Canvas g, Size s) => _units(g, () => Trail.paintBack(g, widget.sky, widget.cam()));

  void _near(Canvas g, Size s) {
    final cam = widget.cam(), w = s.width / widget.scale;
    _units(g, () {
      Trail.paintNear(g, widget.sky, cam, w);
      if (widget.arch != null && Trail.arch - cam < w + 90) {
        g.translate(-cam, 0);
        Trail.paintArch(Brush(g, widget.sky.look), Trail.arch, widget.arch!);
      }
    });
  }

  void _front(Canvas g, Size s) => _units(g, () => Trail.paintFront(g, widget.sky, widget.cam(), s.width / widget.scale));

  void _units(Canvas g, VoidCallback f) {
    g.save();
    g.translate(0, widget.ground);
    g.scale(widget.scale);
    f();
    g.restore();
  }

  Offset? _bodyAt(Size s) => widget.body == null ? null : Offset(s.width * widget.body!.dx, widget.horizon * widget.body!.dy);

  /// Reflexo do que está acima da água; refeito quando algo muda de lugar.
  ui.Image _reflection(Size s, double sec) {
    final v = widget;
    final key = (skyKey(v.sky), v.arch, v.scale, v.ground, s.width, (v.cam() * 4).round(), Scenery.instance.settled('nuvem0'));
    if (_mirror == null || key != _mirrorKey) {
      final old = _mirror;
      _mirror = _snapshot(s, v.ground + 1, v.moving ? 0.75 : 1.25, (g) {
        paintSky(g, s, v.horizon, v.sky, body: _bodyAt(s), weight: v.weight * 0.5);
        paintClouds(g, s, v.horizon, v.sky, sec, top: v.clear);
        _back(g, s);
        _near(g, s);
        if (v.shallow != null) paintCalmTop(g, s.width, v.sky);
      });
      _mirrorKey = key;
      old?.dispose();
    }
    return _mirror!;
  }

  @override
  Widget build(BuildContext context) {
    final v = widget, sky = v.sky;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth / v.scale;
      final (a, b) = v.span ?? (v.cam(), v.cam());
      final names = scenesFor(sky, [...Trail.places(a, b - a + w), if (v.pads.isNotEmpty) 'regias']);
      final shallow = v.shallow;
      // Tudo o que não é água fica na parte de cima, e o que está longe ([lag]) fica
      // um pouco para trás quando ela sobe.
      Widget above(Widget child, {double lag = 0}) => shallow == null
          ? child
          : Positioned(top: 0, left: 0, right: 0, height: shallow, child: UpperScene(child: lag == 0 ? child : Lag(by: lag, child: child)));
      return SceneryBuilder(
        names: names,
        builder: (context, ready) {
          if (!ready) {
            _mirror?.dispose();
            _mirror = null;
          }
          final still = (skyKey(sky), v.ground.round(), v.scale, v.arch, (v.cam() * 4).round(), ready);
          Widget land(ScenePaint paint) => v.moving ? RepaintBoundary(child: CustomPaint(painter: _LivePainter(paint, v.tick), size: Size.infinite)) : StillScene(sceneKey: still, paint: paint);
          final top = v.clear ?? v.horizon * 0.34;
          return Stack(
            fit: StackFit.expand,
            children: [
              if (shallow != null) ColoredBox(color: sky.look.water),
              above(StillScene(
                sceneKey: (skyKey(sky), v.horizon.round(), v.body, v.weight),
                paint: (g, s) {
                  paintSky(g, s, v.horizon, sky, body: _bodyAt(s), weight: v.weight);
                  paintGround(g, s, v.horizon, sky.look, shore: v.ground + Trail.shore * v.scale);
                },
              ), lag: 0.34),
              above(LivingSky(info: sky, horizon: v.horizon, running: v.running, top: top, birds: false, part: SkyPart.back), lag: 0.30),
              above(Rise(on: ready, child: land(_back)), lag: 0.20),
              // As revoadas passam entre a serra e as copas da trilha.
              if (v.birds)
                above(IgnorePointer(
                  child: SceneClock(
                    running: v.running,
                    builder: (context, sec) => RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: FlockPainter(sky, top, v.ground - 104 * v.scale, sec))),
                  ),
                ), lag: 0.26),
              IgnorePointer(
                child: Rise(
                  on: ready,
                  child: LakeClock(
                    running: v.running,
                    builder: (context, sec) => RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _LakePainter(this, sec, v.moving ? v.tick : null))),
                  ),
                ),
              ),
              above(Rise(on: ready, child: land(_near))),
              if (v.runner != null) v.runner!,
              above(IgnorePointer(child: Rise(on: ready, child: land(_front)))),
              above(IgnorePointer(
                child: Rise(
                  on: ready,
                  child: SceneClock(
                    running: v.running,
                    builder: (context, sec) => RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _LifePainter(sky, v.ground, v.scale, v.cam, sec, v.moving ? v.tick : null))),
                  ),
                ),
              )),
              if (v.call != null) above(IgnorePointer(child: TakeoffLayer(sky: sky, call: v.call!))),
              above(LivingSky(info: sky, horizon: v.horizon, running: v.running, part: SkyPart.front)),
            ],
          );
        },
      );
    });
  }
}

class _LivePainter extends CustomPainter {
  final ScenePaint paintScene;
  _LivePainter(this.paintScene, Listenable? tick) : super(repaint: tick);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    paintScene(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LivePainter o) => true;
}

class _LakePainter extends CustomPainter {
  final _TrailSceneState scene;
  final ValueListenable<double> sec;
  final Object _key;
  _LakePainter(this.scene, this.sec, Listenable? tick)
      : _key = (skyKey(scene.widget.sky), scene.widget.ground, scene.widget.scale, scene.widget.cam(), scene.widget.arch, scene.widget.shallow, Object.hashAll(scene.widget.pads)),
        super(repaint: tick == null ? sec : Listenable.merge([sec, tick]));

  @override
  void paint(Canvas g, Size s) {
    final v = scene.widget;
    // Começa um pouco atrás da margem, que é pintada por cima.
    final area = Rect.fromLTRB(0, v.ground + (Trail.shore - 4) * v.scale, s.width, s.height);
    if (area.height <= 0) return;
    final shallow = v.shallow, mirror = scene._reflection(s, sec.value);
    if (shallow == null) {
      paintMirror(g, area, mirror, v.sky, sec.value, unit: v.scale);
    } else {
      scene._deep.paint(g, area, mirror, v.sky, sec.value, unit: v.scale, deep: math.max(shallow - area.top, 60 * v.scale));
    }
    if (v.pads.isNotEmpty) Trail.paintPads(g, v.sky, v.pads, sec.value);
  }

  @override
  bool shouldRepaint(_LakePainter o) => o._key != _key;
}

class _LifePainter extends CustomPainter {
  final SkyInfo sky;
  final double ground, scale;
  final double Function() cam;
  final ValueListenable<double> sec;

  /// Onde a câmera estava na montagem: parada, ela só muda com a tela.
  final double _at;
  _LifePainter(this.sky, this.ground, this.scale, this.cam, this.sec, Listenable? tick)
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
    Trail.paintLife(Brush(g, sky.look), x, s.width / scale, sec.value);
    g.restore();
  }

  @override
  bool shouldRepaint(_LifePainter o) => o.sky.look != sky.look || o.sky.weather != sky.weather || o.ground != ground || o.scale != scale || o._at != _at;
}

/// A revoada que levanta quando alguém chama por [call].
class TakeoffLayer extends StatefulWidget {
  final SkyInfo sky;
  final FlockCall call;
  const TakeoffLayer({super.key, required this.sky, required this.call});

  @override
  State<TakeoffLayer> createState() => _TakeoffLayerState();
}

class _TakeoffLayerState extends State<TakeoffLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 5200));

  @override
  void initState() {
    super.initState();
    widget.call.addListener(_go);
  }

  @override
  void didUpdateWidget(TakeoffLayer old) {
    super.didUpdateWidget(old);
    if (old.call != widget.call) {
      old.call.removeListener(_go);
      widget.call.addListener(_go);
    }
  }

  void _go() {
    if (birdsOut(widget.sky) && motionOn(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    widget.call.removeListener(_go);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _TakeoffPainter(widget.sky, _c, widget.call)));
}

class _TakeoffPainter extends CustomPainter {
  final SkyInfo sky;
  final Animation<double> age;
  final FlockCall call;
  _TakeoffPainter(this.sky, this.age, this.call) : super(repaint: age);

  @override
  void paint(Canvas g, Size s) {
    final from = call._from;
    if (from == null || age.value <= 0 || age.value >= 1) return;
    g.save();
    g.clipRect(Offset.zero & s);
    paintTakeoff(g, s, sky, from, age.value * 5.2, turn: call._turn);
    g.restore();
  }

  @override
  bool shouldRepaint(_TakeoffPainter o) => o.sky != sky;
}
