import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../world/guara_rig.dart';
import 'pace_ui.dart';

/// Poses do mascote Guará (lobo-guará do PACE).
enum GuaraPose { wave, run, celebrate, sleep, idle, ready, stretch }

/// Segundos de um ciclo completo de cada pose.
double guaraPeriod(GuaraPose p) => switch (p) {
      GuaraPose.run => 0.62,
      GuaraPose.celebrate => 1.5,
      GuaraPose.wave => 1.5,
      GuaraPose.sleep => 3.8,
      GuaraPose.idle => 3.6,
      GuaraPose.ready => 1.8,
      GuaraPose.stretch => 2.6,
    };

/// Corpo numa pose aos [sec] segundos; parado, usa um quadro que "lê" bem.
GuaraState guaraStateFor(GuaraPose pose, double sec, {bool moving = true}) {
  final t = sec / guaraPeriod(pose);
  return switch (pose) {
    GuaraPose.run => GuaraState.run(moving ? t : 0.0),
    GuaraPose.celebrate => GuaraState.celebrate(moving ? t : 0.12),
    GuaraPose.wave => GuaraState.wave(moving ? t : 0.38),
    GuaraPose.ready => GuaraState.ready(moving ? t : 0),
    GuaraPose.stretch => GuaraState.stretch(moving ? t : 0),
    GuaraPose.idle || GuaraPose.sleep => GuaraState.idle(moving ? t : 0.2),
  };
}

/// O Guará em movimento: corre de verdade, acena, comemora, alonga ou dorme.
/// Ao trocar de pose, passa de uma para a outra sem pular.
class Guara extends StatefulWidget {
  final GuaraPose pose;
  final double size;
  final String? semanticLabel;

  /// Na pose de aceno: quantas vezes ele balança o braço antes de baixar
  /// (0 = fica acenando sem parar).
  final int waves;

  /// Mude este número para ele acenar de novo (ex.: ao ser tocado).
  final int waveTrigger;

  /// Desenha a sombra no chão.
  final bool shadow;

  const Guara({
    super.key,
    required this.pose,
    this.size = 140,
    this.semanticLabel,
    this.waves = 0,
    this.waveTrigger = 0,
    this.shadow = true,
  });

  @override
  State<Guara> createState() => _GuaraState();
}

class _GuaraState extends State<Guara> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((d) => _sec.value = d.inMicroseconds / 1e6);
  final _sec = ValueNotifier<double>(0);
  GuaraPose? _from;
  double _changedAt = -10;
  double _waveAt = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = motionOn(context);
    if (on && !_ticker.isActive) {
      _waveAt = 0;
      _changedAt = -10;
      _ticker.start();
    } else if (!on && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void didUpdateWidget(Guara old) {
    super.didUpdateWidget(old);
    if (old.pose != widget.pose) {
      _from = old.pose;
      _changedAt = _sec.value;
      _waveAt = _sec.value;
    }
    if (old.waveTrigger != widget.waveTrigger || old.waves != widget.waves) _waveAt = _sec.value;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sec.dispose();
    super.dispose();
  }

  String get _label =>
      widget.semanticLabel ??
      switch (widget.pose) {
        GuaraPose.wave => 'Guará, o mascote do PACE, acenando',
        GuaraPose.run => 'Guará correndo',
        GuaraPose.celebrate => 'Guará comemorando com medalha',
        GuaraPose.sleep => 'Guará descansando',
        GuaraPose.idle => 'Guará, o mascote do PACE',
        GuaraPose.ready => 'Guará na linha de largada',
        GuaraPose.stretch => 'Guará alongando',
      };

  GuaraState _state(double sec) {
    if (!motionOn(context)) return guaraStateFor(widget.pose, 0, moving: false);
    var s = guaraStateFor(widget.pose, sec);
    if (widget.pose == GuaraPose.wave && widget.waves > 0) {
      // Acena algumas vezes e baixa o braço.
      final k = ((sec - _waveAt - widget.waves * 0.75) / 0.4).clamp(0.0, 1.0);
      if (k > 0) s = GuaraState.lerp(s, guaraStateFor(GuaraPose.idle, sec), Curves.easeInOut.transform(k));
    }
    final from = _from;
    final b = (sec - _changedAt) / 0.35;
    if (from != null && from != GuaraPose.sleep && b < 1) {
      s = GuaraState.lerp(guaraStateFor(from, sec), s, Curves.easeInOut.transform(b.clamp(0.0, 1.0)));
    }
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.size, h = widget.size * 170 / 160;
    return Semantics(
      image: true,
      label: _label,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(size: Size(w, h), painter: _GuaraPainter(widget.pose, _sec, _state, widget.shadow, motionOn(context))),
        ),
      ),
    );
  }
}

class _GuaraPainter extends CustomPainter {
  final GuaraPose pose;
  final ValueNotifier<double> sec;
  final GuaraState Function(double) state;
  final bool shadow;
  final bool moving;
  _GuaraPainter(this.pose, this.sec, this.state, this.shadow, this.moving) : super(repaint: sec);

  @override
  void paint(Canvas canvas, Size size) {
    // A caixa do desenho é 160×170, com o chão a 6 da borda de baixo.
    canvas.save();
    canvas.scale(size.width / 160);
    if (pose == GuaraPose.sleep) {
      canvas.translate(74, 160);
      canvas.scale(0.94);
      paintGuaraAsleep(canvas, moving ? sec.value / guaraPeriod(pose) : 0.3, shadow: shadow ? const Color(0x2606201A) : null);
    } else {
      canvas.translate(pose == GuaraPose.ready ? 66 : 76, 164);
      canvas.scale(0.98);
      paintGuara(canvas, state(sec.value), shadow: shadow ? const Color(0x2606201A) : null);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GuaraPainter o) => o.pose != pose || o.shadow != shadow || o.moving != moving;
}

/// Só o rosto do Guará (medalhas, avatar, abertura).
class GuaraHead extends StatelessWidget {
  final double size;
  final GuaraFace face;
  const GuaraHead({super.key, this.size = 48, this.face = GuaraFace.happy});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(size: Size.square(size), painter: GuaraHeadPainter(face)),
      );
}

class GuaraHeadPainter extends CustomPainter {
  final GuaraFace face;
  const GuaraHeadPainter([this.face = GuaraFace.happy]);

  @override
  void paint(Canvas canvas, Size size) {
    // O rosto ocupa de −34 a 55 na horizontal e de −18 a 62 na vertical.
    final s = size.shortestSide / 90;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(s);
    canvas.translate(-11, -21);
    paintGuaraHead(canvas, face: face);
    canvas.restore();
  }

  @override
  bool shouldRepaint(GuaraHeadPainter o) => o.face != face;
}
