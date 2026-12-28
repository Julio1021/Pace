import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../world/birds.dart';
import '../world/guara_rig.dart';
import '../world/noise.dart';
import '../world/sky.dart';
import '../world/trail.dart';
import '../world/trail_scene.dart';
import 'pace_ui.dart';

/// Contagem 3, 2, 1 na trilha do lago, no lugar do treino ([spot]); um toque
/// cancela. Na largada, as garças da margem levantam voo.
/// Devolve true se completou.
Future<bool> showStartCountdown(BuildContext context, {required SkyInfo sky, double spot = Trail.flowers}) async {
  final r = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, a1, a2) => StartCountdown(sky: sky, spot: spot),
    transitionBuilder: (ctx, a, a2, child) => FadeTransition(opacity: a, child: child),
  );
  return r ?? false;
}

class StartCountdown extends StatefulWidget {
  final SkyInfo sky;

  /// Ponto da trilha na borda esquerda.
  final double spot;
  const StartCountdown({super.key, required this.sky, this.spot = Trail.flowers});

  @override
  State<StartCountdown> createState() => _StartCountdownState();
}

class _StartCountdownState extends State<StartCountdown> with SingleTickerProviderStateMixin {
  int _n = 3;
  Timer? _t;
  late final Ticker _ticker = createTicker((d) => _sec.value = d.inMicroseconds / 1e6);
  final _sec = ValueNotifier<double>(0);
  double _goAt = double.infinity;
  final _birds = FlockCall();
  Offset _shore = Offset.zero;

  @override
  void initState() {
    super.initState();
    HapticFeedback.mediumImpact();
    _ticker.start();
    _t = Timer.periodic(const Duration(milliseconds: 850), (_) {
      if (!mounted) return;
      if (_n > 1) {
        setState(() => _n--);
        HapticFeedback.mediumImpact();
      } else if (_n == 1) {
        _goAt = _sec.value;
        setState(() => _n = 0);
        _birds.takeOff(_shore);
        HapticFeedback.heavyImpact();
      } else {
        _t?.cancel();
        Navigator.of(context).pop(true);
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _ticker.dispose();
    _sec.dispose();
    _birds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = motionOn(context);
    final sky = widget.sky;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _t?.cancel();
        Navigator.of(context).pop(false);
      },
      child: Material(
        color: PaceColors.bgDark,
        child: LayoutBuilder(builder: (context, c) {
          final h = c.maxHeight, w = c.maxWidth;
          final unit = w / 360 * 1.7;
          final ground = h * 0.74 - 24, yH = ground - 62;
          _shore = Offset(w * 0.80, ground + Trail.shore * unit);
          return Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: TrailScene(
                  sky: sky,
                  horizon: yH,
                  ground: ground,
                  scale: unit,
                  cam: () => widget.spot,
                  // Longe do número.
                  body: const Offset(0.86, 0.22),
                  weight: 0.62,
                  clear: yH * 0.72,
                  birds: false,
                  call: _birds,
                  runner: Positioned.fill(
                    child: Stack(
                      children: [
                        // Linha de largada riscada no chão.
                        Positioned.fill(child: CustomPaint(painter: _StartLinePainter(ground, unit, sky.look))),
                        Positioned.fill(
                          child: CustomPaint(painter: _RunnerPainter(_sec, () => _goAt, ground + Trail.feet * unit, unit * 0.62, ground + (Trail.shore - 1) * unit, sky.look, motion)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: ground - 96 * unit * 0.62,
                child: Center(
                  child: AnimatedSwitcher(
                    duration: Duration(milliseconds: motion ? 300 : 0),
                    reverseDuration: Duration(milliseconds: motion ? 120 : 0),
                    transitionBuilder: (child, a) => ScaleTransition(
                      scale: Tween(begin: 1.45, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
                      child: FadeTransition(opacity: a, child: child),
                    ),
                    child: Text(
                      _n == 0 ? 'Bora!' : '$_n',
                      key: ValueKey(_n),
                      style: _n == 0 ? wideStyle(68, color: Colors.white) : numStyle(math.min(280, math.min(w * 0.76, ground * 0.52)), color: Colors.white, height: 0.9),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 28 + MediaQuery.paddingOf(context).bottom,
                child: const Text('Toque para cancelar',
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ],
          );
        }),
      ),
    );
  }
}

class _StartLinePainter extends CustomPainter {
  final double ground, unit;
  final SkyLook look;
  _StartLinePainter(this.ground, this.unit, this.look);

  @override
  void paint(Canvas g, Size s) {
    // Cal riscada na terra, inclinada pela perspectiva.
    final x = s.width * 0.47;
    g.drawPath(
      Path()
        ..moveTo(x + 8 * unit, ground + 1)
        ..lineTo(x + 10.6 * unit, ground + 1)
        ..lineTo(x - 7 * unit, ground + (Trail.walk - 2) * unit)
        ..lineTo(x - 11 * unit, ground + (Trail.walk - 2) * unit)
        ..close(),
      Paint()..color = Color.lerp(Colors.white, look.light, 0.6)!.withValues(alpha: 0.86),
    );
  }

  @override
  bool shouldRepaint(_StartLinePainter o) => o.ground != ground || o.unit != unit;
}

class _RunnerPainter extends CustomPainter {
  final ValueNotifier<double> sec;
  final double Function() goAt;

  /// Linha dos pés, escala do desenho e linha d'água.
  final double feet, scale, shore;
  final SkyLook look;
  final bool motion;
  _RunnerPainter(this.sec, this.goAt, this.feet, this.scale, this.shore, this.look, this.motion) : super(repaint: sec);

  @override
  void paint(Canvas g, Size s) {
    final t = sec.value;
    final since = t - goAt();
    var x = s.width * 0.29;
    GuaraState st;
    if (since < 0 || !motion) {
      st = GuaraState.ready(t / 0.85);
    } else {
      final k = smooth(0, 0.22, since);
      st = GuaraState.lerp(GuaraState.ready(0), GuaraState.run(0.36 + since / 0.42), k);
      x += s.width * 1.25 * since * since * 1.7;
    }
    if (x < s.width + 90) {
      paintBodyMirror(g, feet: Offset(x, feet), size: 174 * scale, shore: shore, depth: math.min(s.height - shore, 110 * scale), sec: t, look: look, body: (c) => paintGuara(c..scale(scale), st, shadow: null));
    }
    g.save();
    g.translate(x, feet);
    g.saveLayer(Rect.fromCenter(center: Offset(0, -80 * scale), width: 280 * scale, height: 250 * scale), Paint()..colorFilter = ColorFilter.mode(look.onBody, BlendMode.modulate));
    g.scale(scale);
    paintGuara(g, st, shadow: const Color(0x5A04160F));
    g.restore();
    g.restore();
  }

  @override
  bool shouldRepaint(_RunnerPainter o) => true;
}
