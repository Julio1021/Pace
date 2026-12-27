import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import 'noise.dart';
import 'sky.dart';
import 'world_paint.dart';
import 'world_scene.dart';

/// Pista vista de lado, com a câmera acompanhando o Guará: cada parada tem
/// uma placa, e a última é a chegada.
class JourneyScene extends StatefulWidget {
  final SkyInfo sky;

  /// Parada atual (0 = largada).
  final int stop;
  final int stops;

  /// Pose do Guará em cada parada; no caminho ele corre.
  final GuaraPose Function(int stop) pose;

  /// Altura, na cena, em que o papel começa a cobrir a pista.
  final double anchor;
  const JourneyScene({super.key, required this.sky, required this.stop, required this.stops, required this.pose, required this.anchor});

  @override
  State<JourneyScene> createState() => _JourneySceneState();
}

class _JourneySceneState extends State<JourneyScene> with SingleTickerProviderStateMixin {
  late final AnimationController _cam = AnimationController.unbounded(vsync: this, value: widget.stop.toDouble());
  bool _moving = false;
  bool _back = false;

  @override
  void didUpdateWidget(JourneyScene old) {
    super.didUpdateWidget(old);
    if (old.stop == widget.stop) return;
    if (!motionOn(context)) {
      _cam.value = widget.stop.toDouble();
      return;
    }
    setState(() {
      _moving = true;
      _back = widget.stop < old.stop;
    });
    _cam.animateTo(widget.stop.toDouble(), duration: const Duration(milliseconds: 1150), curve: Curves.easeInOutCubic).whenComplete(() {
      if (mounted) setState(() => _moving = false);
    });
  }

  @override
  void dispose() {
    _cam.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sky = widget.sky, a = widget.anchor;
    final track = a - 92, horizon = a - 138;
    const size = 158.0;
    final finish = widget.stop == widget.stops && !_moving;
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      return Stack(
        children: [
          Positioned.fill(
            child: StillScene(
              sceneKey: (skyKey(sky), a.round()),
              paint: (g, s) {
                paintSky(g, s, horizon, sky);
                paintSerra(g, s, horizon, sky);
                paintField(g, s, horizon, sky.look);
              },
            ),
          ),
          Positioned.fill(child: LivingSky(info: sky, horizon: horizon)),
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(painter: _RoadPainter(_cam, sky.look, track, a + 40, widget.stops)),
            ),
          ),
          Positioned(
            left: w * 0.40 - size / 2,
            top: a - 34 - size * 170 / 160,
            child: Transform.flip(flipX: _moving && _back, child: Guara(pose: _moving ? GuaraPose.run : widget.pose(widget.stop), size: size)),
          ),
          if (finish)
            Positioned.fill(
              child: IgnorePointer(
                child: SceneClock(builder: (context, sec) => CustomPaint(painter: _ConfettiPainter(sec, a))),
              ),
            ),
        ],
      );
    });
  }
}

class _RoadPainter extends CustomPainter {
  final Animation<double> cam;
  final SkyLook look;
  final double top, bottom;
  final int stops;
  _RoadPainter(this.cam, this.look, this.top, this.bottom, this.stops) : super(repaint: cam);

  @override
  void paint(Canvas g, Size s) {
    final w = s.width, x0 = cam.value * w;
    final dark = mixC(look.ridge, const Color(0xFF0A1414), 0.4);

    // Arvoredo e postes do outro lado da pista, mais devagar que a câmera.
    for (var i = -1; i < 26; i++) {
      final x = i * 86.0 + 40 * hash01(i + 9) - x0 * 0.5;
      if (x < -40 || x > w + 40) continue;
      final r = 11 + 9 * hash01(i + 31);
      g.drawOval(Rect.fromCenter(center: Offset(x, top - 12), width: r * 2.6, height: r * 1.7), Paint()..color = mixC(mixC(look.grass, look.ridge, 0.5), look.mist, 0.10));
    }
    for (var i = 0; i < 14; i++) {
      final x = i * 210.0 + 96 - x0 * 0.72;
      if (x < -40 || x > w + 40) continue;
      g.drawLine(Offset(x, top - 2), Offset(x, top - 104), Paint()
        ..color = dark
        ..strokeWidth = 3);
      g.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x + 9, top - 105), width: 26, height: 6), const Radius.circular(3)), Paint()..color = dark);
      if (look.lights > 0.1) {
        g.drawOval(
          Rect.fromCenter(center: Offset(x + 12, top - 98), width: 60, height: 46),
          Paint()
            ..shader = RadialGradient(colors: [const Color(0xFFEFFFF5).withValues(alpha: 0.6 * look.lights), const Color(0x00EFFFF5)])
                .createShader(Rect.fromCenter(center: Offset(x + 12, top - 98), width: 60, height: 46)),
        );
      }
    }

    // Pista.
    g.save();
    g.clipRect(Rect.fromLTRB(0, 0, w, bottom));
    paintSideTrack(g, Size(w, bottom), top, look);
    // Marcas que passam: dão a sensação de andar.
    for (var i = 0; i < 40; i++) {
      final wx = i * 150.0 - x0;
      if (wx < -80 || wx > w + 80) continue;
      g.drawRect(Rect.fromLTWH(wx, top + 1, 26, 2.4), Paint()..color = Colors.white.withValues(alpha: 0.9));
    }
    _line(g, w * 0.56 - x0);
    g.restore();

    for (var i = 1; i < stops; i++) {
      _sign(g, Offset(i * w + w * 0.80 - x0, top + 4), '$i');
    }
    _arch(g, stops * w + w * 0.40 - x0);
  }

  /// Linha atravessando a pista, inclinada pela perspectiva.
  void _line(Canvas g, double x) => g.drawPath(
        Path()
          ..moveTo(x, top)
          ..lineTo(x + 6, top)
          ..lineTo(x - 46, bottom)
          ..lineTo(x - 60, bottom)
          ..close(),
        Paint()..color = Colors.white,
      );

  void _sign(Canvas g, Offset foot, String t) {
    if (foot.dx < -60 || foot.dx > 3000) return;
    final post = Paint()..color = const Color(0xFF0B2019);
    g.drawRect(Rect.fromLTWH(foot.dx - 2.5, foot.dy - 74, 5, 74), post);
    final board = Rect.fromCenter(center: foot - const Offset(0, 88), width: 52, height: 48);
    g.drawRRect(RRect.fromRectAndRadius(board, const Radius.circular(10)), Paint()..color = Colors.white);
    g.drawRRect(RRect.fromRectAndRadius(board.deflate(3.5), const Radius.circular(7)), Paint()..color = PaceColors.mintInk);
    final tp = TextPainter(text: TextSpan(text: t, style: numStyle(33, color: Colors.white, height: 1)), textDirection: TextDirection.ltr)..layout();
    tp.paint(g, board.center - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  void _arch(Canvas g, double x) {
    if (x > 2000 || x < -200) return;
    const half = 118.0;
    final y0 = top - 162, foot = top + 34;
    final post = Paint()..color = const Color(0xFF0B2019);
    for (final d in const [-1.0, 1.0]) {
      g.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x + d * half - 8, y0, x + d * half + 8, foot), const Radius.circular(4)), post);
      g.drawOval(Rect.fromCenter(center: Offset(x + d * half, foot), width: 44, height: 9), Paint()..color = const Color(0x4006201A));
    }
    final banner = Rect.fromLTRB(x - half - 14, y0 - 22, x + half + 14, y0 + 24);
    g.drawRRect(RRect.fromRectAndRadius(banner, const Radius.circular(8)), Paint()..color = PaceColors.mintInk);
    g.save();
    g.clipRRect(RRect.fromRectAndRadius(banner, const Radius.circular(8)));
    const q = 6.0;
    for (var i = 0; i * q < banner.width; i++) {
      for (var r = 0; r < 2; r++) {
        g.drawRect(Rect.fromLTWH(banner.left + i * q, banner.bottom - q * (2 - r), q, q), Paint()..color = (i + r).isEven ? Colors.white : const Color(0xFF0B1D17));
      }
    }
    g.restore();
    final tp = TextPainter(text: TextSpan(text: 'CHEGADA', style: wideStyle(21, color: Colors.white, height: 1).copyWith(letterSpacing: 1.5)), textDirection: TextDirection.ltr)..layout();
    tp.paint(g, Offset(x - tp.width / 2, banner.top + 8));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_RoadPainter o) => o.look != look || o.top != top || o.stops != stops;
}

/// Papel picado caindo na chegada.
class _ConfettiPainter extends CustomPainter {
  final ValueListenable<double> sec;
  final double ground;
  _ConfettiPainter(this.sec, this.ground) : super(repaint: sec);

  static const _colors = [PaceColors.gold, PaceColors.mintBright, Colors.white, PaceColors.youBright];

  @override
  void paint(Canvas g, Size s) {
    for (var i = 0; i < 64; i++) {
      final v = 62 + 58 * hash01(i + 3);
      final y = (hash01(i + 77) * ground + sec.value * v) % (ground - 30);
      final x = hash01(i + 11) * s.width + 16 * math.sin(sec.value * (1.2 + hash01(i)) + i);
      final turn = math.cos(sec.value * (3 + 3 * hash01(i + 5)) + i);
      g.save();
      g.translate(x, y);
      g.rotate(i + sec.value * 0.8);
      g.scale(1, turn.abs().clamp(0.15, 1.0));
      g.drawRect(const Rect.fromLTWH(-3.5, -5, 7, 10), Paint()..color = _colors[i % 4]);
      g.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter o) => o.ground != ground;
}
