import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'pace_ui.dart';

/// Botão de largada: uma rotatória no meio da rua. A faixa em volta mostra
/// quanto da semana já foi; uma onda discreta chama para o toque.
class StartButton extends StatefulWidget {
  final VoidCallback? onTap;

  /// Progresso da meta da semana (0 a 1) e a linha embaixo de "Iniciar".
  final double progress;
  final String caption;
  final String semantics;
  const StartButton({super.key, required this.onTap, required this.progress, required this.caption, required this.semantics});

  static const box = 196.0;

  @override
  State<StartButton> createState() => _StartButtonState();
}

class _StartButtonState extends State<StartButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motionOn(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tone = Pal.of(context).tone;
    return Semantics(
      button: true,
      label: widget.semantics,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: Press(
        builder: (context, v, touch) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => touch(true),
          onTapCancel: () => touch(false),
          onTapUp: (_) => touch(false),
          onTap: widget.onTap,
          child: SizedBox.square(
            dimension: StartButton.box,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (motionOn(context))
                  Positioned.fill(
                    child: RepaintBoundary(child: CustomPaint(painter: _WavePainter(_c))),
                  ),
                SizedBox.square(
                  dimension: 172,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Um aro de vidro grosso; a rotatória fica cavada nele.
                      Positioned.fill(child: GlassLayer(GlassSpec(GlassKind.float, radius: 99, thick: 5, bevel: 5, tone: tone))),
                      Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _RoadPainter(widget.progress.clamp(0.0, 1.0), tone)))),
                      _stone(4.2 * v, tone),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A pedra laranja do meio, que afunda no toque.
  Widget _stone(double by, GlassTone tone) => Transform.translate(
        offset: Offset(0, by - 2),
        child: DecoratedBox(
          decoration: GlassDeco(GlassSpec.gem(PaceColors.go, thick: 5.5, tone: tone).press(by)),
          child: SizedBox.square(
            dimension: 114,
            child: Center(
              child: SizedBox(
                width: 100,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(fit: BoxFit.scaleDown, child: Text('Iniciar', style: wideStyle(23, color: PaceColors.onVivid, height: 1.1))),
                    if (widget.caption.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      SizedBox(
                        width: 86,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(widget.caption, maxLines: 1, style: const TextStyle(fontSize: 13, height: 1.15, fontWeight: FontWeight.w700, color: PaceColors.onVivid)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class _WavePainter extends CustomPainter {
  final Animation<double> t;
  _WavePainter(this.t) : super(repaint: t);

  @override
  void paint(Canvas g, Size s) {
    final v = Curves.easeOut.transform(t.value);
    g.drawCircle(
      s.center(Offset.zero),
      85 + 12 * v,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = Colors.white.withValues(alpha: 0.65 * (1 - v)),
    );
  }

  @override
  bool shouldRepaint(_WavePainter o) => false;
}

/// A rua em volta da pedra: asfalto cavado no vidro, a faixa tracejada e, por
/// cima dela, o quanto da semana já foi.
class _RoadPainter extends CustomPainter {
  final double progress;
  final GlassTone tone;
  _RoadPainter(this.progress, this.tone) : super(repaint: Glass.ready);

  @override
  void paint(Canvas g, Size s) {
    final c = s.center(Offset.zero), r = s.width / 2;
    g.save();
    g.translate(6, 6);
    Glass.paint(g, Size.square(s.width - 12), GlassSpec.well(tint: const Color(0xFF3B4A51), tone: tone));
    g.restore();
    final ring = Rect.fromCircle(center: c, radius: r - 17);
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: 0.78);
    const n = 24;
    for (var i = 0; i < n; i++) {
      g.drawArc(ring, 2 * math.pi * (i + 0.22) / n, 2 * math.pi * 0.56 / n, false, dash);
    }
    if (progress > 0) {
      g.drawArc(
        ring,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = progress < 1 ? StrokeCap.round : StrokeCap.butt
          ..strokeWidth = 8.5
          ..color = PaceColors.mintBright,
      );
    }
  }

  @override
  bool shouldRepaint(_RoadPainter o) => o.progress != progress || o.tone != tone;
}
