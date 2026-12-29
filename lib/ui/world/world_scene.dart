import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../widgets/pace_ui.dart';
import 'birds.dart';
import 'scene_rise.dart';
import 'scenery.dart';
import 'sky.dart';
import 'world_paint.dart';

typedef ScenePaint = void Function(Canvas canvas, Size size);

/// Pinta um cenário parado uma vez só e guarda como imagem: rolar a tela ou
/// animar o que está por cima não custa redesenhar a paisagem.
class StillScene extends StatefulWidget {
  /// Mude para repintar (hora, clima, dados).
  final Object sceneKey;
  final ScenePaint paint;
  const StillScene({super.key, required this.sceneKey, required this.paint});

  @override
  State<StillScene> createState() => _StillSceneState();
}

class _StillSceneState extends State<StillScene> {
  ui.Image? _image;
  Object? _key;
  Size _size = Size.zero;
  double _dpr = 0;
  int _job = 0;

  Future<void> _render(Object key, Size size, double dpr) async {
    final job = ++_job;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(dpr);
    canvas.clipRect(Offset.zero & size);
    widget.paint(canvas, size);
    final pic = rec.endRecording();
    ui.Image? img;
    try {
      img = await pic.toImage((size.width * dpr).ceil(), (size.height * dpr).ceil());
    } catch (_) {
      // Sem imagem, continua pintando direto.
    } finally {
      pic.dispose();
    }
    if (!mounted || job != _job) {
      img?.dispose();
      return;
    }
    setState(() {
      _image?.dispose();
      _image = img;
      _key = key;
      _size = size;
      _dpr = dpr;
    });
  }

  @override
  void dispose() {
    _job++;
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    return LayoutBuilder(builder: (context, c) {
      final size = c.biggest;
      final fresh = _image != null && _key == widget.sceneKey && _size == size && _dpr == dpr;
      if (!fresh && size.isFinite && !size.isEmpty) {
        final key = widget.sceneKey;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && key == widget.sceneKey) unawaited(_render(key, size, dpr));
        });
      }
      return RepaintBoundary(
        child: CustomPaint(size: size, painter: _StillPainter(fresh ? _image : null, widget.paint, widget.sceneKey), isComplex: true),
      );
    });
  }
}

class _StillPainter extends CustomPainter {
  final ui.Image? image;
  final ScenePaint direct;
  final Object sceneKey;
  _StillPainter(this.image, this.direct, this.sceneKey);

  @override
  void paint(Canvas canvas, Size size) {
    final i = image;
    if (i == null) {
      canvas.save();
      canvas.clipRect(Offset.zero & size);
      direct(canvas, size);
      canvas.restore();
      return;
    }
    canvas.drawImageRect(
      i,
      Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_StillPainter o) => o.image != image || o.sceneKey != sceneKey;
}

/// O relógio do lago: quando só sobra a água por trás do vidro, metade dos quadros
/// basta, porque as ondas dali são largas e lentas.
class LakeClock extends StatelessWidget {
  final bool running;
  final Widget Function(BuildContext context, ValueListenable<double> seconds) builder;
  const LakeClock({super.key, this.running = true, required this.builder});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: SceneRise.of(context)?.gone ?? const AlwaysStoppedAnimation(false),
        builder: (context, gone, _) => SceneClock(running: running, every: gone ? 66 : 33, builder: builder),
      );
}

/// Relógio de animação a ~30 quadros por segundo (basta para nuvens e chuva,
/// e poupa bateria). Fica parado com "remover animações" ou fora da tela.
class SceneClock extends StatefulWidget {
  final bool running;

  /// De quantos em quantos milésimos de segundo ele anda.
  final int every;
  final Widget Function(BuildContext context, ValueListenable<double> seconds) builder;
  const SceneClock({super.key, this.running = true, this.every = 33, required this.builder});

  @override
  State<SceneClock> createState() => _SceneClockState();
}

class _SceneClockState extends State<SceneClock> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((d) {
    if ((d - _last).inMilliseconds < widget.every) return;
    _last = d;
    _sec.value = _base + d.inMicroseconds / 1e6;
  });
  final _sec = ValueNotifier<double>(6.5);
  Duration _last = Duration.zero;
  double _base = 6.5;

  void _sync() {
    final run = widget.running && motionOn(context);
    if (run && !_ticker.isActive) {
      _last = Duration.zero;
      _base = _sec.value;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SceneClock old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sec.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _sec);
}

/// Parte viva do céu: [back] fica atrás da paisagem (nuvens, estrelas, aves);
/// [front], na frente de tudo (chuva, neblina, vaga-lumes).
enum SkyPart { all, back, front }

/// Camada viva sobre o cenário parado: nuvens, estrelas, aves, chuva.
class LivingSky extends StatelessWidget {
  final SkyInfo info;
  final double horizon;
  final bool running;

  /// Revoadas: desligadas onde há texto na faixa em que elas passam.
  final bool birds;

  /// Nuvens grandes (sem elas, ficam só os véus altos).
  final bool puffs;
  final SkyPart part;

  /// Onde termina o texto sobre o céu: nuvens e aves ficam abaixo disso.
  final double? top;
  const LivingSky({super.key, required this.info, required this.horizon, this.running = true, this.birds = true, this.puffs = true, this.part = SkyPart.all, this.top});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: SceneryBuilder(
          names: [...Scenery.clouds, if (info.overcast > 0.25) 'manto'],
          builder: (context, ready) => SceneClock(
            running: running,
            builder: (context, sec) => RepaintBoundary(
              child: CustomPaint(size: Size.infinite, painter: _LivingPainter(info, horizon, birds, puffs, part, top, ready, sec)),
            ),
          ),
        ),
      );
}

class _LivingPainter extends CustomPainter {
  final SkyInfo info;
  final double horizon;
  final bool birds, puffs, ready;
  final SkyPart part;
  final double? top;
  final ValueListenable<double> sec;
  _LivingPainter(this.info, this.horizon, this.birds, this.puffs, this.part, this.top, this.ready, this.sec) : super(repaint: sec);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (part != SkyPart.front) {
      paintSkyLife(canvas, size, horizon, info, sec.value);
      if (ready) paintClouds(canvas, size, horizon, info, sec.value, top: top, puffs: puffs);
      if (birds) paintFlocks(canvas, size, info, sec.value, top: top ?? horizon * 0.34, bottom: horizon * 0.86);
    }
    if (part != SkyPart.back) {
      paintFireflies(canvas, size, horizon, info, sec.value);
      paintWeather(canvas, size, horizon, info, sec.value);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LivingPainter o) => o.info.look != info.look || o.info.moment != info.moment || o.info.weather != info.weather || o.horizon != horizon || o.birds != birds || o.part != part || o.top != top || o.ready != ready;
}

/// Chave de repintura do céu: muda a cada 5 minutos, com o clima ou quando a
/// imagem da lua chega.
Object skyKey(SkyInfo i) => (i.now.millisecondsSinceEpoch ~/ 300000, i.moment, i.weather?.kind, i.weather?.hot, Scenery.instance.settled('lua'));
