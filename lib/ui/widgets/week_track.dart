import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../world/guara_rig.dart';
import '../world/noise.dart';
import '../world/sky.dart';
import '../world/track.dart';
import '../world/world_paint.dart';
import '../world/world_scene.dart';
import 'guara.dart';
import 'pace_ui.dart';

/// Medidas da cena do Início para uma largura de tela.
class WeekTrackLayout {
  final double width, topPad;
  const WeekTrackLayout(this.width, this.topPad);

  double get horizon => topPad + width * 0.545;
  double get trackTop => horizon + width * 0.030;
  double get trackBottom => trackTop + width * 0.505;

  /// Onde o papel começa por cima da cena.
  double get sheetTop => trackBottom + width * 0.036;
  double get height => sheetTop + 46;
}

/// A meta da semana como uma volta na pista: o Guará larga da linha de
/// chegada e corre até o ponto em que você está; cada treino da semana é uma
/// bandeirinha.
class WeekTrack extends StatefulWidget {
  final SkyInfo sky;
  final WeekTrackLayout layout;

  /// km feitos e meta da semana (0 = sem meta: a volta vale 10 km).
  final double km, goalKm;

  /// km acumulados ao fim de cada treino da semana.
  final List<double> marks;

  /// Pose do Guará ao chegar.
  final GuaraPose pose;
  final String Function(double km) format;

  /// Texto ao lado do número no gramado ("de 20 km").
  final String caption;

  /// O que ele diz quando é tocado, uma frase por toque.
  final List<String> lines;
  final String? action;
  final VoidCallback? onAction;
  final bool running;

  const WeekTrack({
    super.key,
    required this.sky,
    required this.layout,
    required this.km,
    required this.goalKm,
    required this.marks,
    required this.pose,
    required this.format,
    required this.caption,
    this.lines = const [],
    this.action,
    this.onAction,
    this.running = true,
  });

  @override
  State<WeekTrack> createState() => WeekTrackState();
}

class WeekTrackState extends State<WeekTrack> with TickerProviderStateMixin {
  late final AnimationController _run = AnimationController(vsync: this);
  late final Ticker _ticker = createTicker((d) => _sec.value = d.inMicroseconds / 1e6);
  final _sec = ValueNotifier<double>(0);
  late Track _track = _build();
  double _from = 0;
  bool _started = false;
  double _hopAt = -10;
  String? _line;
  int _next = 0;
  Timer? _hide;

  Track _build() => Track(width: widget.layout.width, top: widget.layout.trackTop, bottom: widget.layout.trackBottom);

  double get _lap => widget.goalKm > 0 ? widget.goalKm : 10;
  double get _target => widget.km / _lap;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!motionOn(context)) {
      _run.value = 1;
      _ticker.stop();
      _started = true;
      return;
    }
    if (!_ticker.isActive) _ticker.start();
    if (!_started) {
      _started = true;
      _play(0);
    }
  }

  void _play(double from) {
    _from = from;
    final laps = (_target - from).abs().clamp(0.0, 2.0);
    _run.duration = Duration(milliseconds: (900 + 1900 * math.min(1.2, laps)).round());
    _run.forward(from: 0);
  }

  @override
  void didUpdateWidget(WeekTrack old) {
    super.didUpdateWidget(old);
    if (old.layout.width != widget.layout.width || old.layout.topPad != widget.layout.topPad) _track = _build();
    final before = old.km / (old.goalKm > 0 ? old.goalKm : 10);
    if ((before - _target).abs() > 1e-6) {
      motionOn(context) ? _play(before) : _run.value = 1;
    }
  }

  @override
  void dispose() {
    _run.dispose();
    _ticker.dispose();
    _sec.dispose();
    _hide?.cancel();
    super.dispose();
  }

  /// Fração da volta agora (acompanha a corrida de abertura).
  double get _now => lerpD(_from, _target, runEase(_run.value));

  /// Passada da corrida de abertura até o fim da volta.
  static const _lane = 0.68;

  Offset get _feet {
    final p = _target;
    return _track.point(p > 1 ? math.min(p - 1, 0.999) : p, Track.lane(_lane));
  }

  double _sizeAt(double f) => _track.scaleAt(f, Track.lane(_lane)) * 0.37 * widget.layout.width / 360;

  /// Toque na cena: se foi no Guará, ele pula e fala.
  bool tapAt(Offset o) {
    final f = _feet, s = _sizeAt(_target > 1 ? _target - 1 : _target);
    final body = Rect.fromCenter(center: f - Offset(0, 80 * s), width: math.max(64, 130 * s), height: math.max(76, 180 * s));
    if (!body.contains(o) || widget.lines.isEmpty) return false;
    HapticFeedback.selectionClick();
    setState(() => _line = widget.lines[_next++ % widget.lines.length]);
    _hopAt = _sec.value;
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 3600), () {
      if (mounted) setState(() => _line = null);
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.layout;
    final sky = widget.sky;
    final size = Size(l.width, l.height);
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: StillScene(
              sceneKey: (skyKey(sky), l.width, l.topPad),
              paint: (g, s) {
                paintSky(g, s, l.horizon, sky);
                paintSerra(g, s, l.horizon, sky);
                paintField(g, s, l.horizon, sky.look);
                paintFloods(g, s, l.horizon, sky.look);
                _track.paintBase(g, sky.look);
              },
            ),
          ),
          Positioned.fill(child: LivingSky(info: sky, horizon: l.horizon, running: widget.running)),
          Positioned.fill(
            child: Semantics(
              label: 'Pista da semana: ${widget.format(widget.km)} ${widget.caption}',
              child: RepaintBoundary(
                child: CustomPaint(
                  size: size,
                  painter: _WeekPainter(this, Listenable.merge([_run, _sec]), MediaQuery.textScalerOf(context).scale(10) / 10),
                ),
              ),
            ),
          ),
          _bubble(context),
        ],
      ),
    );
  }

  Widget _bubble(BuildContext context) {
    final f = _feet, s = _sizeAt(_target > 1 ? _target - 1 : _target);
    final head = f - Offset(0, 168 * s);
    final w = widget.layout.width;
    final right = head.dx > w / 2;
    return Positioned(
      left: right ? null : (head.dx - 26).clamp(12.0, w - 200),
      right: right ? (w - head.dx - 26).clamp(12.0, w - 200) : null,
      bottom: widget.layout.height - head.dy + 6,
      child: IgnorePointer(
        ignoring: _line == null,
        child: AnimatedOpacity(
          opacity: _line == null ? 0 : 1,
          duration: const Duration(milliseconds: 180),
          child: AnimatedScale(
            scale: _line == null ? 0.86 : 1,
            alignment: right ? Alignment.bottomRight : Alignment.bottomLeft,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutBack,
            child: GestureDetector(
              onTap: widget.onAction,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 210),
                padding: const EdgeInsets.fromLTRB(15, 11, 15, 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(right ? 18 : 4),
                    bottomRight: Radius.circular(right ? 4 : 18),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_line ?? '', style: const TextStyle(fontSize: 14.5, height: 1.3, color: PaceColors.ink, fontWeight: FontWeight.w600)),
                    if (widget.action != null) ...[
                      const SizedBox(height: 5),
                      Text(widget.action!, style: const TextStyle(fontSize: 14, color: PaceColors.mintDark, fontWeight: FontWeight.w700)),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WeekPainter extends CustomPainter {
  final WeekTrackState s;
  final double textScale;
  _WeekPainter(this.s, Listenable tick, this.textScale) : super(repaint: tick);

  @override
  void paint(Canvas g, Size size) {
    final w = s.widget;
    final track = s._track;
    final look = w.sky.look;
    final p = s._now;
    track.paintProgress(g, p, look);
    track.paintLines(g);
    final km = p * s._lap;
    track.paintInfield(g, w.format(km), w.caption, textScale: textScale);
    for (final m in w.marks) {
      final f = m / s._lap;
      // Bandeira do último treino fica com o próprio Guará.
      if (f < p - 0.02 && f < 0.985) track.paintFlag(g, f);
    }

    final moving = s._run.isAnimating;
    final pos = p > 1 ? math.min(p - 1, 0.999) : p;
    final feet = track.point(pos, Track.lane(WeekTrackState._lane));
    final sc = s._sizeAt(pos);
    final sec = s._sec.value;

    // Vira o corpo no sentido da corrida (como um recorte de papel).
    final f = track.facing(pos);
    final dir = f >= 0 ? 1.0 : -1.0;
    final settle = moving ? smooth(0.82, 1, s._run.value) : 1.0;
    final turn = dir * math.max(f.abs(), lerpD(0.12, 0.72, settle));

    g.save();
    g.translate(feet.dx, feet.dy);
    if (!moving && w.pose == GuaraPose.sleep) {
      g.scale(sc * dir, sc);
      paintGuaraAsleep(g, sec / guaraPeriod(GuaraPose.sleep), z: Colors.white);
    } else {
      final still = !motionOn(s.context);
      final rest = w.pose == GuaraPose.sleep ? GuaraPose.idle : w.pose;
      var st = moving ? GuaraState.lerp(GuaraState.run(sec / 0.56), guaraStateFor(rest, sec), smooth(0.9, 1, s._run.value)) : guaraStateFor(rest, sec, moving: !still);
      final hop = (sec - s._hopAt) / 0.9;
      if (hop >= 0 && hop < 1) {
        final k = math.sin(hop * math.pi).clamp(0.0, 1.0);
        st = GuaraState.lerp(st, GuaraState.celebrate(hop * 0.75, medal: false), smooth(0, 0.5, k));
      }
      g.scale(sc * turn, sc);
      paintGuara(g, st, shadow: const Color(0x4004160F));
    }
    g.restore();
  }

  @override
  bool shouldRepaint(_WeekPainter o) => true;
}
