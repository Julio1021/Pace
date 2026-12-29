import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../world/birds.dart';
import '../world/brush.dart';
import '../world/guara_rig.dart';
import '../world/noise.dart';
import '../world/scene_rise.dart';
import '../world/scenery.dart';
import '../world/sky.dart';
import '../world/trail.dart';
import '../world/trail_scene.dart';
import '../world/world_paint.dart';
import 'guara.dart';
import 'pace_ui.dart';

/// Medidas da cena do Início para uma largura de tela.
class WeekRoadLayout {
  final double width, topPad;
  const WeekRoadLayout(this.width, this.topPad);

  /// Pontos por unidade da trilha.
  double get unit => width / 360;
  double get horizon => topPad + 190 * unit;
  double get ground => topPad + 236 * unit;

  /// Onde o papel começa por cima da cena.
  double get sheetTop => topPad + 378 * unit;
  double get height => sheetTop + 46;

  /// Vitórias-régias no lago que aparece atrás da folha translúcida. Elas ficam no vazio
  /// dos dias sem corrida ([busy] são os outros), por cima das calhas, que descansam em
  /// [shelf]: a semana vai enchendo e elas vão dando lugar. Mais abaixo só há folhas, à
  /// direita, longe dos títulos. [text] é o tamanho da letra em relação ao normal.
  List<Pad> pads({required double shelf, required Set<int> busy, bool week = true, double text = 1}) {
    final k = unit, step = (width - 33) / 7;
    double day(double i) => 20 + (step - 7) / 2 + step * i;
    final out = <Pad>[];
    void put(PadKind kind, double x, double up, double w, {bool flip = false}) => out.add((kind: kind, x: x, y: shelf - up * k, w: w * k, flip: flip));

    if (week) {
      // Os vãos, do maior para o menor.
      final gaps = <(int, int)>[];
      for (var i = 0; i < 7; i++) {
        if (busy.contains(i)) continue;
        if (gaps.isNotEmpty && gaps.last.$2 == i - 1) {
          gaps.last = (gaps.last.$1, i);
        } else {
          gaps.add((i, i));
        }
      }
      gaps.sort((a, b) => (b.$2 - b.$1).compareTo(a.$2 - a.$1));
      for (final (n, (a, b)) in gaps.take(3).indexed) {
        final flip = n.isOdd;
        switch (b - a + 1) {
          case >= 4:
            put(PadKind.group, day(b - 1.5), 76, 172);
            put(PadKind.flower, day(b.toDouble()) - 6, 34, 54, flip: true);
            if (b - a >= 4) put(PadKind.flower, day(b - 4) + 16, 41, 52);
            if (b - a >= 6) put(PadKind.leaf, day(a + 0.7), 66, 46, flip: true);
          case 3:
            put(PadKind.group, day(b - 1), 72, 134, flip: flip);
            put(PadKind.flower, day(flip ? a + 0.1 : b - 0.1), 32, 46, flip: !flip);
          case 2:
            put(PadKind.flower, day(b - 0.1), 58, 50, flip: flip);
            put(PadKind.leaf, day(a + 0.1), 34, 42, flip: !flip);
          default:
            put(n == 0 ? PadKind.flower : PadKind.leaf, day(a.toDouble()), n == 0 ? 44 : 32, 42, flip: flip);
        }
      }
    }
    // A primeira, no vão entre a frase da semana e o que vem depois dela.
    put(PadKind.leaf, width - 68 * k, -(24 + 57 * text) / k, 48);
    put(PadKind.leaf, width - 58 * k, -152 * text, 52, flip: true);
    put(PadKind.leaf, width - 104 * k, -164 * text, 40);
    put(PadKind.leaf, width - 40 * k, -330 * text, 46);
    return out;
  }
}

/// A meta da semana como uma volta pela trilha do lago: o Guará sai da placa da
/// entrada, passa pelos ipês, pelas capivaras e pela pontinha e chega ao pórtico
/// nas palmeiras. Cada vitória-régia na água é um quilômetro.
class WeekRoad extends StatefulWidget {
  final SkyInfo sky;
  final WeekRoadLayout layout;

  /// km feitos e meta da semana (0 = sem meta: não há pórtico).
  final double km, goalKm;

  /// Pose do Guará ao chegar.
  final GuaraPose pose;
  final String Function(double km) format;

  /// Texto ao lado do número sobre a água ("de 20 km").
  final String caption;

  /// O que ele diz quando é tocado, uma frase por toque.
  final List<String> lines;
  final String? action;
  final VoidCallback? onAction;
  final bool running;

  /// Altura da cena quando o lago continua atrás da folha (vidro translúcido), e as
  /// vitórias-régias que há nele.
  final double? depth;
  final List<Pad> pads;

  const WeekRoad({
    super.key,
    required this.sky,
    required this.layout,
    required this.km,
    required this.goalKm,
    required this.pose,
    required this.format,
    required this.caption,
    this.lines = const [],
    this.action,
    this.onAction,
    this.running = true,
    this.depth,
    this.pads = const [],
  });

  @override
  State<WeekRoad> createState() => WeekRoadState();
}

/// Fila de vitórias-régias: onde ela começa, onde fica a chegada e onde termina.
const _start = 36.0, _finish = 278.0, _end = 324.0;

/// Tamanho do Guará em unidades da trilha.
const _guara = 0.62;

class WeekRoadState extends State<WeekRoad> with TickerProviderStateMixin {
  late final AnimationController _run = AnimationController(vsync: this)
    ..addStatusListener((s) {
      // Parou: a paisagem vira imagem de novo, e as garças da margem levantam.
      if (s != AnimationStatus.completed || !mounted) return;
      setState(() {});
      if (!_greeted) {
        _greeted = true;
        final l = widget.layout;
        _birds.takeOff(Offset(l.width * (_rest > 190 ? 0.16 : 0.86), l.ground + Trail.shore * l.unit));
      }
    });
  // Parado, 30 quadros por segundo bastam (e poupam bateria).
  late final Ticker _ticker = createTicker((d) {
    final s = d.inMicroseconds / 1e6;
    if (_run.isAnimating || s < _sec.value || s - _sec.value >= 0.030) _sec.value = s;
  });
  final _sec = ValueNotifier<double>(0);
  final _birds = FlockCall();
  double _from = 0;
  bool _started = false, _greeted = false;
  double _hopAt = -10;
  String? _line;
  int _next = 0;
  Timer? _hide;

  bool get _hasGoal => widget.goalKm > 0;

  /// Sem meta, o caminho vale a próxima dezena de quilômetros.
  double get _goal => _hasGoal ? widget.goalKm : math.max(10, (widget.km / 10).ceil() * 10.0);

  ValueListenable<bool>? _gone;

  /// Fora da tela, o Guará descansa.
  void _seen() => _ticker.muted = _gone?.value ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final gone = SceneRise.of(context)?.gone;
    if (gone != _gone) {
      _gone?.removeListener(_seen);
      _gone = gone?..addListener(_seen);
    }
    if (!motionOn(context)) {
      _run.value = 1;
      _ticker.stop();
      _started = true;
      return;
    }
    if (!_ticker.isActive) _ticker.start();
    // Com o recado da abertura por cima, a corrida espera ele sair.
    if (!_started && TickerMode.valuesOf(context).enabled) {
      _started = true;
      unawaited(_open());
    }
  }

  /// Larga quando a paisagem do caminho chega (ou logo depois, se demorar).
  Future<void> _open() async {
    final (a, b) = _span(0);
    Scenery.instance.want(scenesFor(widget.sky, Trail.places(a, b - a + 360)));
    await Scenery.instance.settle().timeout(const Duration(milliseconds: 900), onTimeout: () {});
    if (mounted && motionOn(context)) setState(() => _play(0));
  }

  /// Trecho que a câmera percorre de [from] km até agora.
  (double, double) _span(double from) {
    final a = _camAt(from), b = _camAt(widget.km);
    return (math.min(a, b), math.max(a, b));
  }

  void _play(double from) {
    _from = from;
    final way = ((widget.km - from).abs() / _goal).clamp(0.0, 1.2);
    _run.duration = Duration(milliseconds: (900 + 2500 * way).round());
    _run.forward(from: 0);
  }

  @override
  void didUpdateWidget(WeekRoad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.km - widget.km).abs() > 1e-6 || oldWidget.goalKm != widget.goalKm) {
      motionOn(context) ? _play(oldWidget.km) : _run.value = 1;
    }
  }

  @override
  void dispose() {
    _gone?.removeListener(_seen);
    _run.dispose();
    _ticker.dispose();
    _sec.dispose();
    _birds.dispose();
    _hide?.cancel();
    super.dispose();
  }

  /// Quilômetros mostrados agora (acompanha a corrida de abertura).
  double get _now => lerpD(_from, widget.km, _ease(_run.value));

  /// Larga, embala e chega diminuindo.
  static double _ease(double t) => lerpD(smooth(0, 1, t), Curves.easeOutCubic.transform(t.clamp(0.0, 1.0)), 0.45);

  /// Unidades por quilômetro na faixa: a meta fica sempre na chegada, e quem
  /// passou muito dela empurra a chegada para trás.
  double _perKm(double km) => math.min((_finish - _start) / _goal, (_end - _start) / math.max(km, 0.001));

  /// Ponto da trilha na borda esquerda para [km].
  double _camAt(double km) {
    final p = km / _goal;
    if (p <= 1) return math.min(p, _hasGoal ? 1.0 : 0.88) * (Trail.arch - _finish);
    return Trail.arch - _start - _perKm(km) * _goal;
  }

  double _xAt(double km) => (_start + _perKm(km) * km).clamp(52.0, 318.0);

  /// Onde ele para: dormindo, sobra lugar para o ronco antes da borda.
  double get _rest => widget.pose == GuaraPose.sleep ? math.min(_xAt(widget.km), 268) : _xAt(widget.km);

  Offset get _feet => Offset(_rest * widget.layout.unit, widget.layout.ground + Trail.feet * widget.layout.unit);

  /// Toque na cena: no Guará, ele pula e fala; em outro lugar, levanta uma
  /// revoada.
  void tapAt(Offset o) {
    final f = _feet, s = _guara * widget.layout.unit;
    final body = Rect.fromCenter(center: f - Offset(0, 80 * s), width: math.max(64, 120 * s), height: math.max(76, 180 * s));
    if (!body.contains(o)) {
      if (birdsOut(widget.sky) && motionOn(context)) {
        HapticFeedback.selectionClick();
        _birds.takeOff(Offset(o.dx, widget.layout.ground + Trail.shore * widget.layout.unit));
      }
      return;
    }
    if (widget.lines.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _line = widget.lines[_next++ % widget.lines.length]);
    _hopAt = _sec.value;
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 3600), () {
      if (mounted) setState(() => _line = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.layout, depth = widget.depth;
    final size = Size(l.width, l.height);
    // O sol e a lua ficam sempre abaixo da saudação.
    final hello = 14 + 52 * MediaQuery.textScalerOf(context).scale(10) / 10;
    final body = widget.sky.bodyAt;
    // Na chegada, o pórtico toma a direita: o sol vai para o meio das palmeiras.
    final arrived = _hasGoal && widget.km >= widget.goalKm * 0.94;
    return SizedBox(
      width: l.width,
      height: depth ?? l.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: TrailScene(
              shallow: depth == null ? null : l.height,
              pads: depth == null ? const [] : widget.pads,
              sky: widget.sky,
              horizon: l.horizon,
              ground: l.ground,
              scale: l.unit,
              cam: () => _camAt(_now),
              tick: _run,
              moving: _run.isAnimating,
              span: _span(_run.isAnimating || _run.value == 0 ? _from : widget.km),
              arch: _hasGoal ? 'META' : null,
              clear: l.topPad + hello + 4,
              call: _birds,
              body: Offset(arrived ? math.min(body.x, 0.40) : body.x, math.max(body.y, (l.topPad + hello + l.width * 0.07 + 8) / l.horizon)),
              running: widget.running,
              runner: Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: l.height,
                child: RepaintBoundary(child: CustomPaint(size: size, painter: _RunnerPainter(this, Listenable.merge([_run, _sec])))),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: l.height,
            child: Semantics(
              label: 'Caminho da semana: ${widget.format(widget.km)} ${widget.caption}',
              child: RepaintBoundary(
                child: CustomPaint(size: size, painter: _LanePainter(this, _run, MediaQuery.textScalerOf(context).scale(10) / 10, Pal.of(context).greens)),
              ),
            ),
          ),
          _bubble(context),
        ],
      ),
    );
  }

  Widget _bubble(BuildContext context) {
    final head = _feet - Offset(0, 168 * _guara * widget.layout.unit);
    final w = widget.layout.width;
    final right = head.dx > w / 2;
    return Positioned(
      left: right ? null : (head.dx - 26).clamp(12.0, w - 200),
      right: right ? (w - head.dx - 26).clamp(12.0, w - 200) : null,
      bottom: (widget.depth ?? widget.layout.height) - head.dy + 6,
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
                      Text(widget.action!, style: TextStyle(fontSize: 14, color: Pal.of(context).greens.dark, fontWeight: FontWeight.w700)),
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

/// As vitórias-régias (uma por quilômetro) e o número sobre a água.
class _LanePainter extends CustomPainter {
  final WeekRoadState s;
  final double textScale;
  final Greens greens;
  _LanePainter(this.s, Listenable tick, this.textScale, this.greens) : super(repaint: tick);

  @override
  void paint(Canvas g, Size size) {
    final w = s.widget, l = w.layout, k = Brush(g, w.sky.look);
    final km = s._now, goal = s._goal, per = s._perKm(km);
    g.save();
    g.translate(0, l.ground);
    g.scale(l.unit);

    final total = (_end - _start) / per;
    final step = total <= 46 ? 1.0 : (total / 40).ceilToDouble();
    final slot = per * step, done = _start + per * km;
    var last = -1;
    for (var i = 0; (i + 1) * step <= total + 1e-6; i++) {
      final x = _start + (i + 0.5) * slot, y = Trail.lane + (i.isEven ? -1.1 : 1.3);
      final pw = math.min(slot * 0.80, 21.0), r = Rect.fromCenter(center: Offset(x, y), width: pw, height: math.max(2.6, pw * 0.38));
      final beyond = i * step >= goal - 1e-6;
      _pad(g, k, r, null, beyond: beyond);
      final part = ((done - (_start + i * slot)) / slot).clamp(0.0, 1.0);
      if (part <= 0.04) continue;
      if (part >= 0.98) last = i;
      g.save();
      g.clipRect(Rect.fromLTRB(r.left - 2, r.top - 4, r.left - 1 + (r.width + 2) * part, r.bottom + 4));
      _pad(g, k, r, beyond ? PaceColors.gold : greens.bright, beyond: beyond);
      g.restore();
    }
    // A última completa ganha uma flor.
    if (last >= 0 && slot > 6.5) _lotus(g, k, Offset(_start + (last + 0.5) * slot, Trail.lane + (last.isEven ? -1.1 : 1.3)), math.min(slot * 0.80, 21.0) * 0.20);
    if (s._hasGoal) paintChecker(g, Offset(_start + per * goal - 3, Trail.lane - 4), 3, 2, 4);

    // Número sobre a água, com a sombra dela por baixo.
    final num = TextPainter(
      text: TextSpan(text: w.format(km), style: numStyle(74, color: Colors.white, height: 1)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final cap = TextPainter(
      text: TextSpan(text: w.caption, style: TextStyle(fontFamily: kTextFont, fontWeight: FontWeight.w600, fontSize: 18 * math.min(textScale, 1.15), color: Colors.white, height: 1)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final fit = math.min(1.0, (_end - _start) / (num.width + 9 + cap.width));
    final deep = mixC(w.sky.look.water, const Color(0xFF02090C), 0.45);
    final shade = Rect.fromLTRB(_start - 92, 50, _start + (num.width + 9 + cap.width) * fit + 88, 164);
    g.save();
    g.translate(shade.center.dx, shade.center.dy);
    g.scale(shade.width / 2, shade.height / 2);
    // Duas camadas somadas: cheia no meio, sem borda.
    for (final (r, a) in const [(1.0, 0.56), (0.80, 0.42)]) {
      g.drawRect(const Rect.fromLTRB(-1, -1, 1, 1), Paint()..shader = ui.Gradient.radial(Offset.zero, r, [deep.withValues(alpha: a), deep.withValues(alpha: 0)]));
    }
    g.restore();
    g.save();
    g.translate(_start - 4, 126);
    g.scale(fit, 0.94);
    num.paint(g, Offset(0, -num.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    cap.paint(g, Offset(num.width + 9, -cap.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    g.restore();
    num.dispose();
    cap.dispose();
    g.restore();
  }

  /// Uma vitória-régia vista de lado: prato raso, borda virada e o corte da
  /// folha. Sem [on], é a que falta: uma folha apagada na água.
  void _pad(Canvas g, Brush k, Rect r, Color? on, {required bool beyond}) {
    final cut = Path()
      ..moveTo(r.center.dx, r.center.dy)
      ..lineTo(r.right + 1, r.center.dy + r.height * 0.10)
      ..lineTo(r.right + 1, r.center.dy + r.height * 0.46)
      ..close();
    final leaf = r.width < 6 ? (Path()..addOval(r)) : Path.combine(PathOperation.difference, Path()..addOval(r), cut);
    // Sombra na água, prato e a luz na borda de trás.
    g.drawPath(leaf.shift(Offset(0, r.height * 0.20)), Paint()..color = const Color(0x55021410));
    if (on == null) {
      final dim = beyond ? 0.5 : 1.0;
      g.drawPath(leaf, Paint()..color = k.t(const Color(0xFF9FD3B0)).withValues(alpha: 0.30 * dim));
      g.drawArc(
        r.deflate(0.35),
        math.pi * 1.04,
        math.pi * 0.92,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.7
          ..color = Colors.white.withValues(alpha: 0.62 * dim),
      );
      return;
    }
    g.drawPath(
      leaf,
      Paint()
        ..shader = ui.Gradient.linear(r.topCenter, r.bottomCenter, [mixC(on, Colors.white, 0.26), mixC(on, const Color(0xFF0A5A41), beyond ? 0.18 : 0.38)]),
    );
    if (r.width > 9) {
      final vein = Paint()
        ..strokeWidth = 0.45
        ..color = Colors.white.withValues(alpha: 0.34);
      for (var a = 0.9; a < 6.2; a += 0.76) {
        g.drawLine(r.center, r.center + Offset(math.cos(a) * r.width * 0.42, math.sin(a) * r.height * 0.42), vein);
      }
    }
  }

  void _lotus(Canvas g, Brush k, Offset c, double r) {
    final p = Paint();
    for (final (n, len, y, col) in const [(5, 1.0, 0.0, Color(0xFFF6A9C8)), (4, 0.78, -0.18, Color(0xFFFFD3E4))]) {
      for (var i = 0; i < n; i++) {
        final a = -math.pi * (0.10 + 0.80 * i / (n - 1));
        final tip = c + Offset(math.cos(a) * r * 1.5 * len, math.sin(a) * r * 1.25 * len + y * r);
        final side = Offset(-math.sin(a), math.cos(a)) * r * 0.36;
        final mid = Offset.lerp(c, tip, 0.5)!;
        p.color = k.t(col);
        g.drawPath(
          Path()
            ..moveTo(c.dx, c.dy)
            ..quadraticBezierTo(mid.dx + side.dx, mid.dy + side.dy, tip.dx, tip.dy)
            ..quadraticBezierTo(mid.dx - side.dx, mid.dy - side.dy, c.dx, c.dy),
          p,
        );
      }
    }
    g.drawCircle(c + Offset(0, -r * 0.30), r * 0.24, p..color = k.t(const Color(0xFFFFC93C)));
  }

  @override
  bool shouldRepaint(_LanePainter o) => true;
}

class _RunnerPainter extends CustomPainter {
  final WeekRoadState s;
  _RunnerPainter(this.s, Listenable tick) : super(repaint: tick);

  @override
  void paint(Canvas g, Size size) {
    final w = s.widget, l = w.layout;
    final moving = s._run.isAnimating;
    final sec = s._sec.value;
    final sc = _guara * l.unit;
    final feet = Offset(lerpD(s._xAt(s._now), s._rest, smooth(0.8, 1, s._run.value)) * l.unit, l.ground + Trail.feet * l.unit);
    final look = w.sky.look, shore = l.ground + (Trail.shore - 1) * l.unit;
    final tone = Paint()..colorFilter = ColorFilter.mode(look.onBody, BlendMode.modulate);
    // O reflexo dele na água, partido pelas ondas.
    void mirror(double tall, void Function(Canvas c) body) =>
        paintBodyMirror(g, feet: feet, size: tall * sc, shore: shore, depth: 62 * l.unit, sec: sec, look: look, body: body);
    g.save();
    if (!moving && w.pose == GuaraPose.sleep) {
      final t = sec / guaraPeriod(GuaraPose.sleep);
      mirror(120, (c) => paintGuaraAsleep(c..scale(sc), t, shadow: null, z: const Color(0x00FFFFFF)));
      g.translate(feet.dx, feet.dy);
      g.saveLayer(Rect.fromCenter(center: Offset(0, -60 * sc), width: 260 * sc, height: 260 * sc), tone);
      g.scale(sc);
      paintGuaraAsleep(g, t, z: Colors.white);
      g.restore();
    } else {
      final still = !motionOn(s.context);
      final rest = w.pose == GuaraPose.sleep ? GuaraPose.idle : w.pose;
      var st = moving ? GuaraState.lerp(GuaraState.run(sec / 0.56), guaraStateFor(rest, sec), smooth(0.9, 1, s._run.value)) : guaraStateFor(rest, sec, moving: !still);
      final hop = (sec - s._hopAt) / 0.9;
      if (hop >= 0 && hop < 1) {
        final k = math.sin(hop * math.pi).clamp(0.0, 1.0);
        st = GuaraState.lerp(st, GuaraState.celebrate(hop * 0.75, medal: false), smooth(0, 0.5, k));
      }
      // Se um treino foi apagado, ele volta o caminho de costas para a meta.
      final back = moving && w.km < s._from;
      mirror(174, (c) => paintGuara(c..scale(back ? -sc : sc, sc), st, shadow: null));
      g.translate(feet.dx, feet.dy);
      g.saveLayer(Rect.fromCenter(center: Offset(0, -80 * sc), width: 260 * sc, height: 240 * sc), tone);
      g.scale(back ? -sc : sc, sc);
      paintGuara(g, st, shadow: const Color(0x5A04160F));
      g.restore();
    }
    g.restore();
  }

  @override
  bool shouldRepaint(_RunnerPainter o) => true;
}
