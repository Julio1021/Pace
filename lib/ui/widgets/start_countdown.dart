import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../world/guara_rig.dart';
import '../world/noise.dart';
import '../world/sky.dart';
import '../world/world_paint.dart';
import '../world/world_scene.dart';
import 'pace_ui.dart';

/// Contagem 3, 2, 1 na linha de largada; um toque cancela. Devolve true se
/// completou.
Future<bool> showStartCountdown(BuildContext context, {required SkyInfo sky}) async {
  final r = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, a1, a2) => StartCountdown(sky: sky),
    transitionBuilder: (ctx, a, a2, child) => FadeTransition(opacity: a, child: child),
  );
  return r ?? false;
}

class StartCountdown extends StatefulWidget {
  final SkyInfo sky;
  const StartCountdown({super.key, required this.sky});

  @override
  State<StartCountdown> createState() => _StartCountdownState();
}

class _StartCountdownState extends State<StartCountdown> with SingleTickerProviderStateMixin {
  int _n = 3;
  Timer? _t;
  late final Ticker _ticker = createTicker((d) => _sec.value = d.inMicroseconds / 1e6);
  final _sec = ValueNotifier<double>(0);
  double _goAt = double.infinity;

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
          final yH = h * 0.60;
          return Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: StillScene(
                  sceneKey: (skyKey(sky), 'largada'),
                  paint: (g, s) {
                    paintSky(g, s, yH, sky);
                    paintSerra(g, s, yH, sky);
                    paintField(g, s, yH, sky.look);
                    paintSideTrack(g, s, yH + 34, sky.look, startLine: true);
                    // Escurece um pouco o céu para o número saltar.
                    g.drawRect(
                      Rect.fromLTWH(0, 0, s.width, yH),
                      Paint()
                        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, yH), [const Color(0x8C041510), const Color(0x26041510)]),
                    );
                  },
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: yH,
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
                      style: _n == 0 ? wideStyle(68, color: Colors.white) : numStyle(math.min(300, w * 0.8), color: Colors.white, height: 0.9),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: CustomPaint(painter: _RunnerPainter(_sec, () => _goAt, yH + 34, h, motion)),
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

class _RunnerPainter extends CustomPainter {
  final ValueNotifier<double> sec;
  final double Function() goAt;
  final double top, bottom;
  final bool motion;
  _RunnerPainter(this.sec, this.goAt, this.top, this.bottom, this.motion) : super(repaint: sec);

  @override
  void paint(Canvas g, Size s) {
    final t = sec.value;
    final since = t - goAt();
    final scale = s.width / 360 * 1.05;
    final y = top + (bottom - top) * 0.42;
    var x = s.width * 0.27;
    GuaraState st;
    if (since < 0 || !motion) {
      st = GuaraState.ready(t / 0.85);
    } else {
      final k = smooth(0, 0.22, since);
      st = GuaraState.lerp(GuaraState.ready(0), GuaraState.run(0.36 + since / 0.42), k);
      x += s.width * 1.25 * since * since * 1.7;
    }
    g.save();
    g.translate(x, y);
    g.scale(scale);
    paintGuara(g, st, shadow: const Color(0x4004160F));
    g.restore();
  }

  @override
  bool shouldRepaint(_RunnerPainter o) => true;
}
