import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../domain/models.dart';
import 'birds.dart';
import 'scenery.dart';
import 'sky.dart';
import 'trail.dart';
import 'trail_scene.dart';
import 'world_paint.dart';
import 'world_scene.dart';

/// Lugares vistos por quem vai correr. O da corrida muda a cada dia; o pedal
/// tem a estrada. [spot] é o trecho da trilha que aparece na contagem.
enum Place {
  lake('lago', Trail.capybaras, Rect.fromLTRB(0, 0.36, 1, 0.56)),
  park('parque', Trail.ipe, Rect.fromLTRB(0.45, 0.36, 1, 0.47)),
  hills('serra', Trail.lookout, Rect.fromLTRB(0, 0.36, 1, 0.52)),
  road('estrada', Trail.palms, Rect.fromLTRB(0, 0.38, 0.55, 0.48));

  final String image;
  final double spot;

  /// Onde há água (ou névoa) na imagem, em frações dela.
  final Rect alive;
  const Place(this.image, this.spot, this.alive);

  static Place of(Sport sport, DateTime now) {
    if (sport == Sport.bike) return road;
    final day = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(2026)).inDays;
    return const [hills, lake, park][day % 3];
  }
}

/// Medidas das imagens (tool/cenarios): o horizonte fica a 760 pontos do alto.
const _width = 1080.0, _height = 2100.0, _horizon = 760.0;

Rect _frame(Size s, double horizon) {
  final k = s.width / _width;
  return Rect.fromLTWH(0, horizon - _horizon * k, s.width, _height * k);
}

/// Pinta o lugar parado, com o horizonte em [horizon]. As imagens precisam já
/// ter chegado.
void paintFront(Canvas g, Size s, SkyInfo sky, String image, double horizon) {
  final f = _frame(s, horizon);
  // Tela muito comprida: o chão perto da câmera continua até o pé.
  if (f.bottom < s.height) paintPlace(g, sky, image, Rect.fromLTRB(0, f.bottom - 1, s.width, s.height), part: const Rect.fromLTRB(0, 0.985, 1, 1));
  paintPlace(g, sky, image, f);
}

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
        names: [...scenesFor(sky, [place.image]), '${place.image}_mapa'],
        builder: (context, ready) => Stack(
          fit: StackFit.expand,
          children: [
            StillScene(sceneKey: (skyKey(sky), horizon.round(), body.dy.round()), paint: (g, s) => paintSky(g, s, horizon, sky, body: body)),
            LivingSky(info: sky, horizon: horizon, running: running, top: clear, birds: false, part: SkyPart.back),
            Rise(on: ready, child: _Land(key: ValueKey(place), sky: sky, place: place, horizon: horizon, running: running)),
            // Apoio do texto onde as copas chegam perto dele.
            IgnorePointer(
              child: CustomPaint(painter: _Shade(sky.look.top, clear)),
            ),
            IgnorePointer(
              child: SceneClock(
                running: running,
                builder: (context, sec) => RepaintBoundary(child: CustomPaint(painter: _FlockPainter(sky, clear + 6, horizon - 26, sec))),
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
      Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, h), [c.withValues(alpha: 0.42), c.withValues(alpha: 0.34), c.withValues(alpha: 0)], const [0, 0.62, 1]),
    );
  }

  @override
  bool shouldRepaint(_Shade o) => o.top != top || o.clear != clear;
}

class _FlockPainter extends CustomPainter {
  final SkyInfo sky;
  final double top, bottom;
  final ValueListenable<double> sec;
  _FlockPainter(this.sky, this.top, this.bottom, this.sec) : super(repaint: sec);

  @override
  void paint(Canvas g, Size s) {
    g.save();
    g.clipRect(Offset.zero & s);
    paintFlocks(g, s, sky, sec.value, top: top, bottom: bottom);
    g.restore();
  }

  @override
  bool shouldRepaint(_FlockPainter o) => o.sky != sky || o.top != top || o.bottom != bottom;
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
    final im = _scene();
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: CustomPaint(painter: _LandPainter(im, widget.horizon))),
        SceneClock(
          running: widget.running,
          builder: (context, sec) => RepaintBoundary(child: CustomPaint(painter: _RipplePainter(im, widget.sky, widget.place, widget.horizon, sec))),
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
    final f = _frame(s, horizon), p = Paint()..filterQuality = FilterQuality.medium;
    final w = image.width.toDouble(), h = image.height.toDouble();
    g.save();
    g.clipRect(Offset.zero & s);
    if (f.bottom < s.height) g.drawImageRect(image, Rect.fromLTRB(0, h * 0.985, w, h), Rect.fromLTRB(0, f.bottom - 1, s.width, s.height), p);
    g.drawImageRect(image, Rect.fromLTWH(0, 0, w, h), f, p);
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
    final map = Scenery.instance['${place.image}_mapa'];
    if (map == null) return;
    final f = _frame(s, horizon), a = place.alive;
    g.save();
    g.clipRect(Rect.fromLTRB(f.left + a.left * f.width, f.top + a.top * f.height, f.left + a.right * f.width, f.top + a.bottom * f.height).intersect(Offset.zero & s));
    paintRipples(g, f, image, map, sky, sec.value, horizon: horizon - f.top, mist: place == Place.hills);
    g.restore();
  }

  @override
  bool shouldRepaint(_RipplePainter o) => o.image != image || o.horizon != horizon || o.sky != sky;
}
