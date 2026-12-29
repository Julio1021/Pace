import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../world/place_scene.dart';
import '../world/scenery.dart';
import '../world/sky.dart';
import '../world/world_paint.dart';
import '../world/world_scene.dart';
import 'guara.dart';

/// O backup é uma nuvem de verdade: o estado vem escrito nela, e o Guará
/// dorme em cima quando está tudo guardado.
class CloudScene extends StatelessWidget {
  final SkyInfo sky;
  final double height, topPad;

  /// Altura até onde o gramado segue, por trás da folha translúcida.
  final double? depth;
  final String title;
  final String? detail;
  final bool safe;
  final bool busy;
  const CloudScene({super.key, required this.sky, required this.height, required this.topPad, this.depth, required this.title, this.detail, required this.safe, this.busy = false});

  static double cloudTop(double topPad) => topPad + 132;
  static double cloudHeight(double k) => 128 + 34 * k;

  @override
  Widget build(BuildContext context) {
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    final top = cloudTop(topPad), ch = cloudHeight(k);
    final horizon = height - 74;
    return SizedBox(
      height: depth ?? height,
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        Widget above(Widget child) => Positioned(top: 0, left: 0, right: 0, height: height, child: child);
        return Stack(
          children: [
            Positioned.fill(
              child: SceneryBuilder(
                names: scenesFor(sky, const ['gramado']),
                builder: (context, ready) => StillScene(
                  sceneKey: (skyKey(sky), horizon.round(), ready),
                  paint: (g, s) {
                    final seen = Size(s.width, height);
                    paintSky(g, seen, horizon, sky, body: Offset(s.width * 0.86, topPad + 74));
                    if (s.height > height) {
                      // Onde a imagem do gramado acaba, ele escurece até o fundo.
                      final low = mixC(sky.look.grass, const Color(0xFF03110F), 0.74), foot = horizon + lawnGround(seen, horizon);
                      g.drawRect(Rect.fromLTRB(0, horizon, s.width, s.height), Paint()..color = low);
                      if (ready) paintLawn(g, seen, sky, horizon);
                      final fade = Rect.fromLTRB(0, foot - 150, s.width, foot + 1);
                      g.drawRect(fade, Paint()..shader = ui.Gradient.linear(fade.topCenter, fade.bottomCenter, [low.withValues(alpha: 0), low]));
                    } else if (ready) {
                      paintLawn(g, seen, sky, horizon);
                    }
                  },
                ),
              ),
            ),
            // A nuvem do backup é a única grande no céu.
            above(LivingSky(info: sky, horizon: horizon, puffs: false)),
            above(
              SceneClock(
                builder: (context, sec) => AnimatedBuilder(
                  animation: sec,
                  builder: (context, child) => Transform.translate(offset: Offset(0, 3.2 * math.sin(sec.value * 0.8)), child: child),
                  child: Stack(
                    children: [
                      Positioned(left: 12, right: 12, top: top, height: ch, child: CustomPaint(painter: _CloudPainter(sky.look))),
                      Positioned(
                        left: w * (safe && !busy ? 0.45 : 0.50),
                        top: top - (safe && !busy ? 128 : 92) * 170 / 160 + (safe && !busy ? 30 : 25),
                        child: Guara(pose: busy ? GuaraPose.run : (safe ? GuaraPose.sleep : GuaraPose.wave), size: safe && !busy ? 128 : 92, shadow: false),
                      ),
                      Positioned(
                        left: 46,
                        right: 46,
                        top: top + ch * 0.36,
                        bottom: height - top - ch + 12,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(title, textAlign: TextAlign.center, style: wideStyle(23, color: PaceColors.ink)),
                              if (detail != null) ...[
                                const SizedBox(height: 3),
                                Text(detail!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.38, color: Color(0xFF51645D), fontWeight: FontWeight.w500)),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _CloudPainter extends CustomPainter {
  final SkyLook look;
  _CloudPainter(this.look);

  /// (centro x, centro y, raio), em frações da largura e da altura.
  static const _puffs = [(0.115, 0.70, 0.105), (0.27, 0.46, 0.135), (0.48, 0.38, 0.175), (0.70, 0.42, 0.150), (0.875, 0.68, 0.118)];

  @override
  void paint(Canvas g, Size s) {
    var p = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(0, s.height * 0.52, s.width, s.height), Radius.circular(s.height * 0.24)));
    for (final (x, y, r) in _puffs) {
      p = Path.combine(PathOperation.union, p, Path()..addOval(Rect.fromCircle(center: Offset(x * s.width, y * s.height), radius: r * s.width)));
    }
    final under = mixC(Colors.white, look.mid, 0.34 + 0.2 * look.night);
    g.drawPath(
      p,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, s.height * 0.62),
          Offset(0, s.height),
          [Colors.white, under],
        ),
    );
    // Dobras: a curva de cada floco por dentro.
    g.save();
    g.clipPath(p);
    for (final (i, (x, y, r)) in _puffs.indexed) {
      if (i == 2) continue;
      final right = i > 2;
      g.drawArc(
        Rect.fromCircle(center: Offset(x * s.width, y * s.height), radius: r * s.width),
        right ? math.pi * 0.92 : -math.pi * 0.42,
        math.pi * 0.42,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = mixC(Colors.white, look.mid, 0.22),
      );
    }
    g.restore();
  }

  @override
  bool shouldRepaint(_CloudPainter o) => o.look != look;
}
