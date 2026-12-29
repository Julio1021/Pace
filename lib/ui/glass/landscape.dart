import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../widgets/pace_ui.dart';
import '../world/birds.dart';
import '../world/place_scene.dart';
import '../world/scenery.dart';
import '../world/sky.dart';
import '../world/world_scene.dart';
import 'backdrop.dart';

/// Uma página de vidro translúcido com a paisagem atrás. Enquanto a lista rola, a
/// paisagem descansa: sobra força para a rolagem.
class LandscapePage extends StatefulWidget {
  final HourBackdrop back;
  final Widget child;

  /// A paisagem está à vista (quando algo opaco pode cobrir a tela toda).
  final ValueListenable<bool>? seen;
  const LandscapePage({super.key, required this.back, required this.child, this.seen});

  @override
  State<LandscapePage> createState() => _LandscapePageState();
}

class _LandscapePageState extends State<LandscapePage> {
  final _still = ValueNotifier<bool>(false);
  Timer? _wake;

  bool _scrolled(ScrollNotification n) {
    if (n is ScrollStartNotification) {
      _wake?.cancel();
      _still.value = true;
    } else if (n is ScrollEndNotification) {
      _wake?.cancel();
      _wake = Timer(const Duration(milliseconds: 260), () => _still.value = false);
    }
    return false;
  }

  @override
  void dispose() {
    _wake?.cancel();
    _still.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
        onNotification: _scrolled,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.seen == null)
              Landscape(back: widget.back, still: _still)
            else
              ValueListenableBuilder<bool>(
                valueListenable: widget.seen!,
                builder: (context, on, child) => Offstage(offstage: !on, child: TickerMode(enabled: on, child: child!)),
                child: Landscape(back: widget.back, still: _still),
              ),
            widget.child,
          ],
        ),
      );
}

/// A paisagem de verdade: a foto pronta de [HourBackdrop] e, por cima dela, o que se
/// mexe (o lago, as aves, a chuva). Ela anda um pouco quando o celular inclina.
class Landscape extends StatefulWidget {
  final HourBackdrop back;

  /// Parada agora (a lista está rolando).
  final ValueListenable<bool> still;
  const Landscape({super.key, required this.back, required this.still});

  @override
  State<Landscape> createState() => _LandscapeState();
}

class _LandscapeState extends State<Landscape> {
  /// A última foto que já entrou por inteiro: por baixo dela não há o que desenhar.
  int? _full, _coming;
  Timer? _in;

  void _enters(int turn) {
    if (_coming == turn || Backdrop.testing) return;
    _coming = turn;
    _in?.cancel();
    _in = Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _full = turn);
    });
  }

  @override
  void dispose() {
    _in?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ClipRect(
          child: ValueListenableBuilder<Offset>(
            valueListenable: Glass.tilt,
            builder: (context, _, child) => Transform.translate(offset: HourBackdrop.sway, child: child),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  left: -HourBackdrop.slack,
                  top: -HourBackdrop.slack,
                  right: -HourBackdrop.slack,
                  bottom: -HourBackdrop.slack,
                  child: ListenableBuilder(listenable: widget.back, builder: _scene),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _scene(BuildContext context, Widget? _) {
    final back = widget.back, photo = back.photo, sky = back.sky;
    if (photo != null) _enters(back.turn);
    return Stack(
      fit: StackFit.expand,
      children: [
        // As cores da hora, enquanto a foto não chega.
        if (photo != null && _full == back.turn) const SizedBox.expand() else RepaintBoundary(child: CustomPaint(painter: _Far(back.veil))),
        AnimatedSwitcher(
          duration: Duration(milliseconds: motionOn(context) ? 420 : 0),
          layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, if (now != null) now]),
          child: photo == null || sky == null ? const SizedBox.expand() : _Near(key: ValueKey(back.turn), back: back, sky: sky, still: widget.still),
        ),
      ],
    );
  }
}

/// A paisagem desfocada, esticada até a tela inteira.
class _Far extends CustomPainter {
  final ui.Image veil;
  _Far(this.veil);

  @override
  void paint(Canvas g, Size s) => g.drawImageRect(
        veil,
        Rect.fromLTWH(0, 0, veil.width / 2, veil.height.toDouble()),
        Offset.zero & s,
        Paint()..filterQuality = FilterQuality.low,
      );

  @override
  bool shouldRepaint(_Far o) => o.veil != veil;
}

/// A foto e o que se mexe nela. Guarda a sua cópia das imagens: quando a hora muda, a
/// antiga ainda aparece até a nova terminar de entrar.
class _Near extends StatefulWidget {
  final HourBackdrop back;
  final SkyInfo sky;
  final ValueListenable<bool> still;
  const _Near({super.key, required this.back, required this.sky, required this.still});

  @override
  State<_Near> createState() => _NearState();
}

class _NearState extends State<_Near> {
  late final ui.Image _photo = widget.back.photo!.clone();
  late final ui.Image? _waves = widget.back.waves?.clone();
  final _water = _Water();

  @override
  void dispose() {
    _photo.dispose();
    _waves?.dispose();
    _water.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: widget.still,
        child: RepaintBoundary(child: CustomPaint(painter: _PhotoPainter(_photo))),
        builder: (context, still, photo) => LayoutBuilder(builder: (context, c) {
          final horizon = c.maxHeight * HourBackdrop.horizon, sky = widget.sky, waves = _waves;
          return Stack(
            fit: StackFit.expand,
            children: [
              photo!,
              SceneClock(
                running: !still,
                builder: (context, sec) => Stack(
                  fit: StackFit.expand,
                  children: [
                    if (waves != null) RepaintBoundary(child: CustomPaint(painter: _WavePainter(_photo, waves, sky, horizon, sec, _water, MediaQuery.devicePixelRatioOf(context)))),
                    RepaintBoundary(child: CustomPaint(painter: FlockPainter(sky, horizon * 0.56, horizon - 22, sec, size: 0.6))),
                  ],
                ),
              ),
              LivingSky(info: sky, horizon: horizon, running: !still, part: SkyPart.front),
            ],
          );
        }),
      );
}

class _PhotoPainter extends CustomPainter {
  final ui.Image photo;
  _PhotoPainter(this.photo);

  @override
  void paint(Canvas g, Size s) => g.drawImageRect(photo, Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()), Offset.zero & s, Paint()..filterQuality = FilterQuality.low);

  @override
  bool shouldRepaint(_PhotoPainter o) => o.photo != photo;
}

/// O último quadro do lago, numa imagem: enquanto a lista rola as ondas estão paradas, e
/// não é preciso refazer a conta delas.
class _Water {
  ui.Image? image;
  Object? key;

  void dispose() {
    image?.dispose();
    image = null;
  }
}

class _WavePainter extends CustomPainter {
  final ui.Image photo, waves;
  final SkyInfo sky;
  final double horizon, dpr;
  final ValueListenable<double> sec;
  final _Water last;
  _WavePainter(this.photo, this.waves, this.sky, this.horizon, this.sec, this.last, this.dpr) : super(repaint: sec);

  @override
  void paint(Canvas g, Size s) {
    if (Scenery.instance.water == null) return;
    // Alinhada aos pontos da tela, para a emenda com a foto não aparecer.
    final a = placeAlive(s, Place.lake, horizon), k = dpr;
    final r = Rect.fromLTRB((a.left * k).floor() / k, (a.top * k).floor() / k, (a.right * k).ceil() / k, (a.bottom * k).ceil() / k);
    if (r.isEmpty) return;
    final key = (sec.value, s, horizon, k, sky);
    if (last.image == null || key != last.key) {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec)
        ..scale(k)
        ..translate(-r.left, -r.top);
      paintRipples(c, Offset.zero & s, photo, waves, sky, sec.value, horizon: horizon);
      final pic = rec.endRecording(), old = last.image;
      last
        ..image = pic.toImageSync((r.width * k).round(), (r.height * k).round())
        ..key = key;
      pic.dispose();
      old?.dispose();
    }
    final im = last.image!;
    g.drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()), r, Paint()..filterQuality = FilterQuality.low);
  }

  @override
  bool shouldRepaint(_WavePainter o) => o.photo != photo || o.sky != sky || o.horizon != horizon;
}
