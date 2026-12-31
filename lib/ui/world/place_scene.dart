import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../domain/models.dart';
import 'alive.dart';
import 'birds.dart';
import 'drifting.dart';
import 'ducks.dart';
import 'scenery.dart';
import 'sky.dart';
import 'world_paint.dart';
import 'world_scene.dart';

/// O que se mexe num lugar além do céu: a água do lago, o mar de nuvens no vale, a
/// água que cai, as ondas da praia ou o vento nas flores.
enum Motion { lake, mist, falls, sea, field }

/// Lugares vistos por quem vai correr ou pedalar. Sem escolha, muda um por dia.
/// [spot] é o trecho da trilha que aparece na contagem, escolhido para a linha de
/// largada não ficar atrás das taboas.
enum Place {
  lake('lago', 'Lago da serra', 880, Rect.fromLTRB(0, 0.36, 1, 0.56), Motion.lake),
  park('parque', 'Alameda dos ipês', 570, Rect.fromLTRB(0.45, 0.36, 1, 0.47), Motion.lake),
  hills('serra', 'Mar de nuvens', 2104, Rect.fromLTRB(0, 0.36, 1, 0.52), Motion.mist),
  veil('cachoeira', 'Véu da mata', 1310, Rect.fromLTRB(0, 0.10, 1, 0.66), Motion.falls, foot: Offset(0.376, 0.290), drift: Drift.morpho),
  steps('cascata', 'Cascata', 1125, Rect.fromLTRB(0, 0.24, 1, 0.68), Motion.falls, foot: Offset(0.561, 0.374), breath: 0.38, rush: 38),
  ducks('patos', 'Lago dos patos', 421, Rect.fromLTRB(0, 0.36, 1, 0.58), Motion.lake, eye: 2.665, swimmers: _duckLake),
  cherry('cerejeiras', 'Cerejeiras', 750, Rect.fromLTRB(0, 0.36, 1, 0.60), Motion.lake, eye: 3.161, swimmers: _cherryPond, drift: Drift.petals),
  lavender('lavanda', 'Lavandário', 1894, Rect.fromLTRB(0, 0.33, 1, 1), Motion.field, drift: Drift.butterflies),
  beach('praia', 'Praia dos coqueiros', 1556, Rect.fromLTRB(0, 0.36, 1, 0.66), Motion.sea),
  road('estrada', 'Estrada do lago', 1592, Rect.fromLTRB(0, 0.38, 0.55, 0.48), Motion.lake),
  sunflowers('girassois', 'Estrada dos girassóis', 606, Rect.fromLTRB(0, 0.33, 1, 0.72), Motion.field),
  coast('litoral', 'Estrada do mar', 1696, Rect.fromLTRB(0, 0.36, 0.72, 0.62), Motion.sea);

  final String image, title;
  final double spot;

  /// Onde há o que mexer na imagem, em frações dela.
  final Rect alive;
  final Motion motion;

  /// Na queda: de onde a névoa tira a cor (frações da imagem), em quantos segundos cada
  /// fio se renova e a pressa dele.
  final Offset foot;
  final double breath, rush;

  /// Altura de quem olha acima da água (m) e quem nada nela.
  final double eye;
  final List<Swimmer> swimmers;

  /// O que flutua na frente dele.
  final Drift drift;
  const Place(this.image, this.title, this.spot, this.alive, this.motion, {this.foot = Offset.zero, this.breath = 0.7, this.rush = 66, this.eye = 0, this.swimmers = const [], this.drift = Drift.none});

  /// Onde a imagem se mexe: a água (o alfa) nos lagos; nos outros, o mapa de vivo.frag.
  String get map => switch (motion) { Motion.lake || Motion.mist => '${image}_mapa', _ => '${image}_vivo' };

  /// Os lugares de cada modalidade, na ordem do rodízio: água, flor e serra se alternam.
  static const runs = [hills, steps, lake, park, veil, ducks, beach, lavender, cherry];
  static const rides = [road, coast, sunflowers];
  static List<Place> forSport(Sport sport) => sport == Sport.bike ? rides : runs;

  /// O lugar de hoje, ou o que a pessoa escolheu ([picked] é o nome da imagem).
  static Place of(Sport sport, DateTime now, [String? picked]) {
    final all = forSport(sport);
    for (final p in all) {
      if (p.image == picked) return p;
    }
    final day = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(2026)).inDays;
    return all[day % all.length];
  }
}

const _duckLake = [
  Swimmer(Duck.white, -2.1, 9.4, 1.35, 0.55, turn: 58, start: 0.4),
  Swimmer(Duck.drake, -0.7, 11.4, 1.5, 0.7, turn: 66, start: 2.1),
  Swimmer(Duck.hen, -1.2, 14.4, 1.7, 0.8, turn: 74, start: 3.6, tail: 5),
  Swimmer(Duck.white, 0.4, 23.4, 2.3, 1.2, turn: 90, start: 5.2),
  Swimmer(Duck.drake, 3.6, 28.0, 2.2, 1.6, turn: 96, start: 1.2),
];

const _cherryPond = [
  Swimmer(Duck.white, -2.7, 9.6, 0.95, 0.45, turn: 54, start: 1.3),
  Swimmer(Duck.drake, -3.5, 11.6, 1.2, 0.45, turn: 62, start: 3.0),
  Swimmer(Duck.hen, -4.4, 14.2, 1.4, 0.6, turn: 70, start: 0.2, tail: 4),
  Swimmer(Duck.white, 5.2, 13.6, 1.1, 0.6, turn: 66, start: 4.4),
];

/// Medidas das imagens (tool/cenarios): o horizonte fica a 760 pontos do alto.
const _width = 1080.0, _height = 2100.0, _horizon = 760.0;

/// Quanto de chão a imagem tem abaixo do horizonte, em larguras dela.
const placeGround = (_height - _horizon) / _width;

/// Preenche a largura; numa tela muito comprida, aproxima até o chão chegar ao
/// pé dela.
Rect _frame(Size s, double horizon) {
  final k = math.max(s.width / _width, (s.height - horizon) / (_height - _horizon));
  return Rect.fromLTWH((s.width - _width * k) / 2, horizon - _horizon * k, _width * k, _height * k);
}

/// Pinta o lugar parado, com o horizonte em [horizon]. As imagens precisam já
/// ter chegado.
void paintFront(Canvas g, Size s, SkyInfo sky, String image, double horizon) => paintPlace(g, sky, image, _frame(s, horizon));

/// O lugar inteiro numa foto só, com o céu: o fundo das páginas de vidro translúcido.
/// [clear] é onde termina o título, escrito no céu.
void paintPlaceStill(Canvas g, Size s, SkyInfo sky, Place place, {required double horizon, required double clear}) {
  // O sol e a lua ficam à direita, abaixo do título e longe dos números.
  final at = sky.bodyAt, body = Offset(s.width * (0.72 + 0.16 * at.x), horizon * at.y.clamp(0.56, 0.90));
  paintSky(g, s, horizon, sky, body: body);
  // Uma névoa fina na frente deles: atrás de uma página, nada disputa com o texto.
  final l = sky.look, r = s.width * 0.115, haze = mixC(l.mid, l.top, 0.25 + 0.40 * l.night);
  g.drawCircle(
    body,
    r,
    Paint()..shader = ui.Gradient.radial(body, r, [haze.withValues(alpha: 0.34 + 0.36 * l.night), haze.withValues(alpha: 0)], [0.30, 1]),
  );
  paintGround(g, s, horizon, sky.look);
  paintSkyLife(g, s, horizon, sky, 6.5);
  paintClouds(g, s, horizon, sky, 6.5, top: clear, puffs: false);
  paintFront(g, s, sky, place.image, horizon);
  _Shade(sky.look.top, clear).paint(g, s);
}

/// Onde há água nessa foto (o alfa), para as ondas.
void paintPlaceWater(Canvas g, Size s, Place place, {required double horizon}) {
  final map = Scenery.instance['${place.image}_mapa'];
  if (map == null) return;
  g.drawImageRect(map, Rect.fromLTWH(0, 0, map.width.toDouble(), map.height.toDouble()), _frame(s, horizon), Paint()..filterQuality = FilterQuality.medium);
}

/// O pedaço da foto em que ela se mexe.
Rect placeAlive(Size s, Place place, double horizon) {
  final f = _frame(s, horizon), a = place.alive;
  return Rect.fromLTRB(f.left + a.left * f.width, f.top + a.top * f.height, f.left + a.right * f.width, f.top + a.bottom * f.height).intersect(Offset.zero & s);
}

/// Gramado aberto à beira do lago, com o horizonte em [horizon]: o chão das telas
/// que desenham por cima dele. A imagem vai de 320 pontos acima do horizonte a
/// 940 abaixo.
void paintLawn(Canvas g, Size s, SkyInfo sky, double horizon) {
  final k = _lawn(s, horizon);
  paintPlace(g, sky, 'gramado', Rect.fromLTWH((s.width - _width * k) / 2, horizon - 320 * k, _width * k, 1260 * k));
}

double _lawn(Size s, double horizon) => math.max(s.width / _width, (s.height - horizon) / 940);

/// Até onde a imagem do gramado vai, abaixo do horizonte.
double lawnGround(Size s, double horizon) => 940 * _lawn(s, horizon);

/// Um lugar à frente de quem vai correr: céu com nuvens, a paisagem na luz de
/// agora, a água que se mexe e as revoadas.
class PlaceScene extends StatelessWidget {
  final SkyInfo sky;
  final Place place;
  final double horizon;

  /// Centro do sol ou da lua, em pontos.
  final Offset body;

  /// Onde termina o texto sobre o céu.
  final double clear;
  final bool running;
  const PlaceScene({super.key, required this.sky, required this.place, required this.horizon, required this.body, required this.clear, this.running = true});

  @override
  Widget build(BuildContext context) => SceneryBuilder(
        names: [...scenesFor(sky, [place.image]), place.map, if (place.motion.index > 1) 'vivo', if (place.swimmers.isNotEmpty) Ducks.asset],
        builder: (context, ready) => Stack(
          fit: StackFit.expand,
          children: [
            StillScene(
              sceneKey: (skyKey(sky), horizon.round(), body.dy.round()),
              paint: (g, s) {
                paintSky(g, s, horizon, sky, body: body);
                paintGround(g, s, horizon, sky.look);
              },
            ),
            LivingSky(info: sky, horizon: horizon, running: running, top: clear, birds: false, part: SkyPart.back),
            Rise(on: ready, child: _Land(key: ValueKey(place), sky: sky, place: place, horizon: horizon, running: running)),
            // Apoio do texto onde as copas chegam perto dele.
            IgnorePointer(
              child: CustomPaint(painter: _Shade(sky.look.top, clear)),
            ),
            IgnorePointer(
              child: SceneClock(
                running: running,
                builder: (context, sec) => RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: FlockPainter(sky, clear + 6, horizon - 26, sec))),
              ),
            ),
            if (place.drift != Drift.none && ready)
              IgnorePointer(
                child: SceneClock(
                  running: running,
                  builder: (context, sec) => RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: DriftPainter(place.drift, sky, horizon - 70, horizon + 210, sec))),
                ),
              ),
            LivingSky(info: sky, horizon: horizon, running: running, part: SkyPart.front),
          ],
        ),
      );
}

class _Shade extends CustomPainter {
  final Color top;
  final double clear;
  _Shade(this.top, this.clear);

  @override
  void paint(Canvas g, Size s) {
    final h = clear + 44, c = mixC(top, const Color(0xFF04141C), 0.35);
    g.drawRect(
      Rect.fromLTWH(0, 0, s.width, h),
      Paint()..shader = ui.Gradient.linear(Offset(0, h * 0.50), Offset(0, h), [c.withValues(alpha: 0.40), c.withValues(alpha: 0)]),
    );
  }

  @override
  bool shouldRepaint(_Shade o) => o.top != top || o.clear != clear;
}

/// A paisagem (uma imagem só, com as horas já misturadas) e as ondas por cima.
class _Land extends StatefulWidget {
  final SkyInfo sky;
  final Place place;
  final double horizon;
  final bool running;
  const _Land({super.key, required this.sky, required this.place, required this.horizon, required this.running});

  @override
  State<_Land> createState() => _LandState();
}

class _LandState extends State<_Land> {
  ui.Image? _mixed;
  Object? _key;

  /// As horas misturadas numa imagem do tamanho da original.
  ui.Image _scene() {
    final key = (skyKey(widget.sky), widget.place), old = _mixed;
    if (old != null && key == _key) return old;
    final rec = ui.PictureRecorder();
    paintPlace(Canvas(rec), widget.sky, widget.place.image, const Rect.fromLTWH(0, 0, _width, _height));
    final pic = rec.endRecording();
    final im = pic.toImageSync(_width.toInt(), _height.toInt());
    pic.dispose();
    old?.dispose();
    _mixed = im;
    _key = key;
    return im;
  }

  @override
  void dispose() {
    _mixed?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final im = _scene(), ducks = Scenery.instance.ducks;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: CustomPaint(painter: _LandPainter(im, widget.horizon))),
        SceneClock(
          running: widget.running,
          builder: (context, sec) => Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(child: CustomPaint(painter: _RipplePainter(im, widget.sky, widget.place, widget.horizon, sec))),
              if (ducks != null && widget.place.swimmers.isNotEmpty)
                RepaintBoundary(child: CustomPaint(painter: DuckPainter(ducks, widget.place.swimmers, widget.place.eye, widget.sky, (s) => _frame(s, widget.horizon), sec))),
            ],
          ),
        ),
      ],
    );
  }
}

class _LandPainter extends CustomPainter {
  final ui.Image image;
  final double horizon;
  _LandPainter(this.image, this.horizon);

  @override
  void paint(Canvas g, Size s) {
    g.save();
    g.clipRect(Offset.zero & s);
    g.drawImageRect(image, Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()), _frame(s, horizon), Paint()..filterQuality = FilterQuality.medium);
    g.restore();
  }

  @override
  bool shouldRepaint(_LandPainter o) => o.image != image || o.horizon != horizon;
}

class _RipplePainter extends CustomPainter {
  final ui.Image image;
  final SkyInfo sky;
  final Place place;
  final double horizon;
  final ValueListenable<double> sec;
  _RipplePainter(this.image, this.sky, this.place, this.horizon, this.sec) : super(repaint: sec);

  @override
  void paint(Canvas g, Size s) {
    final map = Scenery.instance[place.map];
    if (map == null) return;
    final f = _frame(s, horizon), a = place.alive;
    g.save();
    g.clipRect(Rect.fromLTRB(f.left + a.left * f.width, f.top + a.top * f.height, f.left + a.right * f.width, f.top + a.bottom * f.height).intersect(Offset.zero & s));
    switch (place.motion) {
      case Motion.lake || Motion.mist:
        paintRipples(g, f, image, map, sky, sec.value, horizon: horizon - f.top, mist: place.motion == Motion.mist);
      case Motion.falls || Motion.sea || Motion.field:
        paintLife(g, f, image, map, sky, sec.value, horizon: horizon - f.top, kind: place.motion.index - Motion.falls.index + 1, parts: aliveParts[place.image]!, foot: place.foot, breath: place.breath, rush: place.rush);
    }
    g.restore();
  }

  @override
  bool shouldRepaint(_RipplePainter o) => o.image != image || o.horizon != horizon || o.sky != sky;
}
