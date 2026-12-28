import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../world/brush.dart';
import '../world/guara_rig.dart';
import '../world/hood.dart';
import '../world/hood_scene.dart';
import '../world/noise.dart';
import '../world/sky.dart';
import 'guara.dart';
import 'pace_ui.dart';

/// Medidas da cena do Início para uma largura de tela.
class WeekRoadLayout {
  final double width, topPad;
  const WeekRoadLayout(this.width, this.topPad);

  /// Pontos por unidade do bairro.
  double get unit => width / 360;
  double get horizon => topPad + 190 * unit;
  double get ground => topPad + 236 * unit;

  /// Onde o papel começa por cima da cena.
  double get sheetTop => topPad + 378 * unit;
  double get height => sheetTop + 46;
}

/// A meta da semana como um caminho pelo bairro: o Guará sai da porta de casa,
/// passa pela praça e pelo parque e chega ao pórtico da avenida. Cada traço
/// da faixa da rua é um quilômetro.
class WeekRoad extends StatefulWidget {
  final SkyInfo sky;
  final WeekRoadLayout layout;

  /// km feitos e meta da semana (0 = sem meta: não há pórtico).
  final double km, goalKm;

  /// Pose do Guará ao chegar.
  final GuaraPose pose;
  final String Function(double km) format;

  /// Texto ao lado do número pintado na rua ("de 20 km").
  final String caption;

  /// O que ele diz quando é tocado, uma frase por toque.
  final List<String> lines;
  final String? action;
  final VoidCallback? onAction;
  final bool running;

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
  });

  @override
  State<WeekRoad> createState() => WeekRoadState();
}

/// Faixa da rua: onde ela começa, onde fica a chegada e onde termina.
const _start = 36.0, _finish = 278.0, _end = 324.0;

/// Tamanho do Guará em unidades do bairro.
const _guara = 0.62;

class WeekRoadState extends State<WeekRoad> with TickerProviderStateMixin {
  late final AnimationController _run = AnimationController(vsync: this)
    ..addStatusListener((s) {
      // Parou: a rua vira imagem de novo.
      if (s == AnimationStatus.completed && mounted) setState(() {});
    });
  late final Ticker _ticker = createTicker((d) => _sec.value = d.inMicroseconds / 1e6);
  final _sec = ValueNotifier<double>(0);
  double _from = 0;
  bool _started = false;
  double _hopAt = -10;
  String? _line;
  int _next = 0;
  Timer? _hide;

  bool get _hasGoal => widget.goalKm > 0;

  /// Sem meta, o caminho vale a próxima dezena de quilômetros.
  double get _goal => _hasGoal ? widget.goalKm : math.max(10, (widget.km / 10).ceil() * 10.0);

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
    final way = ((widget.km - from).abs() / _goal).clamp(0.0, 1.2);
    _run.duration = Duration(milliseconds: (900 + 2500 * way).round());
    _run.forward(from: 0);
  }

  @override
  void didUpdateWidget(WeekRoad old) {
    super.didUpdateWidget(old);
    if ((old.km - widget.km).abs() > 1e-6 || old.goalKm != widget.goalKm) {
      motionOn(context) ? _play(old.km) : _run.value = 1;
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

  /// Quilômetros mostrados agora (acompanha a corrida de abertura).
  double get _now => lerpD(_from, widget.km, _ease(_run.value));

  /// Larga, embala e chega diminuindo.
  static double _ease(double t) => lerpD(smooth(0, 1, t), Curves.easeOutCubic.transform(t.clamp(0.0, 1.0)), 0.45);

  /// Unidades por quilômetro na faixa: a meta fica sempre na chegada, e quem
  /// passou muito dela empurra a chegada para trás.
  double _perKm(double km) => math.min((_finish - _start) / _goal, (_end - _start) / math.max(km, 0.001));

  /// Ponto do bairro na borda esquerda para [km].
  double _camAt(double km) {
    final p = km / _goal;
    if (p <= 1) return math.min(p, _hasGoal ? 1.0 : 0.88) * (Hood.arch - _finish);
    return Hood.arch - _start - _perKm(km) * _goal;
  }

  double _xAt(double km) => (_start + _perKm(km) * km).clamp(52.0, 318.0);

  /// Onde ele para: dormindo, sobra lugar para o ronco antes da borda.
  double get _rest => widget.pose == GuaraPose.sleep ? math.min(_xAt(widget.km), 268) : _xAt(widget.km);

  Offset get _feet => Offset(_rest * widget.layout.unit, widget.layout.ground + Hood.feet * widget.layout.unit);

  /// Toque na cena: se foi no Guará, ele pula e fala.
  void tapAt(Offset o) {
    final f = _feet, s = _guara * widget.layout.unit;
    final body = Rect.fromCenter(center: f - Offset(0, 80 * s), width: math.max(64, 120 * s), height: math.max(76, 180 * s));
    if (!body.contains(o) || widget.lines.isEmpty) return;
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
    final l = widget.layout;
    final size = Size(l.width, l.height);
    // O sol e a lua ficam sempre abaixo da saudação.
    final hello = 14 + 52 * MediaQuery.textScalerOf(context).scale(10) / 10;
    final body = widget.sky.bodyAt;
    // Na chegada, o pórtico toma a direita: o sol vai para o meio das palmeiras.
    final arrived = _hasGoal && widget.km >= widget.goalKm * 0.94;
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: HoodScene(
              sky: widget.sky,
              horizon: l.horizon,
              ground: l.ground,
              scale: l.unit,
              cam: () => _camAt(_now),
              tick: _run,
              moving: _run.isAnimating,
              arch: _hasGoal ? 'META' : null,
              dashes: false,
              body: Offset(arrived ? math.min(body.x, 0.40) : body.x, math.max(body.y, (l.topPad + hello + l.width * 0.07 + 8) / l.horizon)),
              running: widget.running,
            ),
          ),
          Positioned.fill(
            child: Semantics(
              label: 'Caminho da semana: ${widget.format(widget.km)} ${widget.caption}',
              child: RepaintBoundary(
                child: CustomPaint(size: size, painter: _LanePainter(this, _run, MediaQuery.textScalerOf(context).scale(10) / 10)),
              ),
            ),
          ),
          Positioned.fill(
            child: RepaintBoundary(child: CustomPaint(size: size, painter: _RunnerPainter(this, Listenable.merge([_run, _sec])))),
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

/// A faixa da rua (um traço por quilômetro) e o número pintado no asfalto.
class _LanePainter extends CustomPainter {
  final WeekRoadState s;
  final double textScale;
  _LanePainter(this.s, Listenable tick, this.textScale) : super(repaint: tick);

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
    const h = 5.4;
    for (var i = 0; (i + 1) * step <= total + 1e-6; i++) {
      final a = _start + i * slot + slot * 0.16, b = a + slot * 0.68;
      final beyond = i * step >= goal - 1e-6;
      k.rr(a, Hood.lane, b - a, h, 1.4, Colors.white.withValues(alpha: beyond ? 0.16 : 0.36));
      if (done > a) k.rr(a, Hood.lane, math.min(b, done) - a, h, 1.4, beyond ? PaceColors.gold : PaceColors.mintBright);
    }
    if (s._hasGoal) paintChecker(g, Offset(_start + per * goal - 3, Hood.lane - 3.3), 3, 2, 4);

    // Número pintado no asfalto, achatado como as marcas de uma rua.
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
    g.save();
    g.translate(_start - 4, 126);
    g.scale(math.min(1.0, (_end - _start) / (num.width + 9 + cap.width)), 0.94);
    final up = num.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    num.paint(g, Offset(0, -up));
    paintWear(g, Rect.fromLTWH(0, -52, num.width, 56), k.t(const Color(0xFF5C6A72)), 46);
    cap.paint(g, Offset(num.width + 9, -cap.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    g.restore();
    num.dispose();
    cap.dispose();
    g.restore();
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
    g.save();
    g.translate(lerpD(s._xAt(s._now), s._rest, smooth(0.8, 1, s._run.value)) * l.unit, l.ground + Hood.feet * l.unit);
    if (!moving && w.pose == GuaraPose.sleep) {
      g.scale(sc);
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
      // Se um treino foi apagado, ele volta o caminho de costas para a meta.
      final back = moving && w.km < s._from;
      g.scale(back ? -sc : sc, sc);
      paintGuara(g, st, shadow: const Color(0x4004160F));
    }
    g.restore();
  }

  @override
  bool shouldRepaint(_RunnerPainter o) => true;
}
