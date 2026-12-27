import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../domain/intro_messages.dart';
import '../state/app_state.dart';
import 'widgets/guara.dart';
import 'widgets/pace_ui.dart';
import 'widgets/scene_scroll.dart';
import 'world/sky.dart';
import 'world/sky_now.dart';
import 'world/world_paint.dart';
import 'world/world_scene.dart';

GuaraPose _pose(GuaraPoseHint h) => switch (h) {
      GuaraPoseHint.wave => GuaraPose.wave,
      GuaraPoseHint.run => GuaraPose.run,
      GuaraPoseHint.celebrate => GuaraPose.celebrate,
      GuaraPoseHint.sleep => GuaraPose.sleep,
    };

/// Abertura: o Guará chega de um jeito diferente a cada vez (correndo, de
/// paraquedas, vindo lá do horizonte, espiando por trás do papel) e dá o
/// recado do momento sob o céu de agora. Fica o tempo de ler com calma (a
/// faixa mostra o tempo); um toque fecha e a paisagem já é a do Início.
class IntroOverlay extends StatefulWidget {
  final VoidCallback onDone;

  /// Para prints/testes: usa este recado em vez de sortear.
  final IntroMessage? message;
  const IntroOverlay({super.key, required this.onDone, this.message});

  @override
  State<IntroOverlay> createState() => _IntroOverlayState();
}

class _IntroOverlayState extends State<IntroOverlay> with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(vsync: this);
  late final AnimationController _words = AnimationController(vsync: this);
  late final AnimationController _read = AnimationController(vsync: this);
  late final AnimationController _out = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  bool _arrived = false;
  bool _closing = false;
  bool _started = false;
  late IntroMessage _msg;
  late SkyInfo _sky;

  static const _enterMs = {
    IntroEntrance.runIn: 1150,
    IntroEntrance.runInRight: 1150,
    IntroEntrance.drop: 2300,
    IntroEntrance.peek: 900,
    IntroEntrance.pop: 1700,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final app = context.read<AppState>();
    final now = DateTime.now();
    _msg = widget.message ?? app.pickIntro(now);
    _sky = skyNow(app, now).sky;
    _enter.duration = Duration(milliseconds: _enterMs[_msg.entrance]!);
    _words.duration = Duration(milliseconds: 260 + 55 * _msg.text.split(' ').length);
    _read.duration = _msg.readingTime;
    _read.addStatusListener((s) {
      if (s == AnimationStatus.completed) _close();
    });
    if (!motionOn(context)) {
      _arrived = true;
      _enter.value = 1;
      _words.value = 1;
      _read.forward();
      return;
    }
    // Começa a falar já chegando; o tempo de leitura só conta depois.
    Future<void>.delayed(_enter.duration! * 0.55, () {
      if (mounted) _words.forward();
    });
    _enter.forward().then((_) {
      if (!mounted) return;
      setState(() => _arrived = true);
      _read.forward();
    });
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    _read.stop();
    if (motionOn(context)) await _out.forward();
    widget.onDone();
  }

  @override
  void dispose() {
    for (final c in [_enter, _words, _read, _out]) {
      c.dispose();
    }
    super.dispose();
  }

  GuaraPose get _movingPose => switch (_msg.entrance) {
        IntroEntrance.runIn || IntroEntrance.runInRight || IntroEntrance.pop => GuaraPose.run,
        IntroEntrance.drop => GuaraPose.idle,
        IntroEntrance.peek => _pose(_msg.pose),
      };

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: PaceColors.bgLight),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _close,
        child: FadeTransition(
          opacity: Tween(begin: 1.0, end: 0.0).animate(CurvedAnimation(parent: _out, curve: Curves.easeInOut)),
          child: Material(
            color: _sky.look.top,
            child: LayoutBuilder(builder: (context, c) {
              final anchor = c.maxHeight - 150;
              return Stack(
                children: [
                  Positioned.fill(
                    child: CustomMultiChildLayout(
                      delegate: SceneOverSheet(anchor),
                      children: [
                        LayoutId(id: 'scene', child: _scene(c.maxWidth, anchor)),
                        LayoutId(id: 'sheet', child: _sheet(pad)),
                      ],
                    ),
                  ),
                  Positioned(top: pad.top + 58, left: 20, right: 20, child: _speech()),
                  Positioned(
                    top: pad.top + 6,
                    right: 8,
                    child: TextButton(style: TextButton.styleFrom(foregroundColor: Colors.white), onPressed: _close, child: const Text('Pular')),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  // ---------------- Cena ----------------

  Widget _scene(double w, double anchor) {
    final track = anchor - 96, horizon = anchor - 150;
    const size = 186.0;
    final feet = anchor - 38;
    final home = Offset(w * 0.52, feet);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: StillScene(
            sceneKey: (skyKey(_sky), anchor.round()),
            paint: (g, s) {
              paintSky(g, s, horizon, _sky, body: Offset(s.width * 0.84, horizon * 0.70));
              paintSerra(g, s, horizon, _sky);
              // Escurece de leve o alto do céu, onde vai o recado.
              g.drawRect(
                Rect.fromLTWH(0, 0, s.width, horizon),
                Paint()
                  ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [mixC(_sky.look.top, const Color(0xFF04141C), 0.5).withValues(alpha: 0.42), _sky.look.top.withValues(alpha: 0)], stops: const [0.2, 0.86])
                      .createShader(Rect.fromLTWH(0, 0, s.width, horizon)),
              );
              paintField(g, s, horizon, _sky.look);
              g.save();
              g.clipRect(Rect.fromLTRB(0, 0, s.width, anchor + 40));
              paintSideTrack(g, Size(s.width, anchor + 40), track, _sky.look);
              g.restore();
            },
          ),
        ),
        Positioned.fill(child: LivingSky(info: _sky, horizon: horizon)),
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _enter,
            child: Guara(key: const ValueKey('guara'), pose: _arrived ? _pose(_msg.pose) : _movingPose, size: size, waves: _arrived ? 2 : 0),
            builder: (context, child) {
              final v = _enter.value;
              var at = home;
              var scale = 1.0, turn = 0.0, chute = 0.0;
              var flip = false;
              switch (_msg.entrance) {
                case IntroEntrance.runIn:
                  at = Offset(home.dx - (home.dx + size) * (1 - Curves.easeOutCubic.transform(v)), feet);
                case IntroEntrance.runInRight:
                  at = Offset(home.dx + (w - home.dx + size) * (1 - Curves.easeOutCubic.transform(v)), feet);
                  flip = !_arrived;
                case IntroEntrance.drop:
                  final t = Curves.easeOutSine.transform((v / 0.86).clamp(0.0, 1.0));
                  at = Offset(home.dx + 26 * math.sin(v * 7) * (1 - t), feet - (feet + 60) * (1 - t));
                  turn = 0.13 * math.cos(v * 7) * (1 - t);
                  chute = v < 0.86 ? 1 : 1 - ((v - 0.86) / 0.14).clamp(0.0, 1.0);
                case IntroEntrance.peek when _msg.pose == GuaraPoseHint.sleep:
                  break; // já estava ali, dormindo
                case IntroEntrance.peek:
                  at = Offset(home.dx, feet + 96 + 150 * (1 - Curves.easeOutBack.transform(v)));
                case IntroEntrance.pop:
                  // Vem correndo lá do horizonte.
                  final t = Curves.easeInOutSine.transform(v);
                  final depth = 0.10 + 0.90 * t * t;
                  at = Offset(w * 0.96 + (home.dx - w * 0.96) * t, horizon + 6 + (feet - horizon - 6) * t * t);
                  scale = depth;
                  flip = !_arrived;
              }
              return CustomPaint(
                painter: chute > 0 ? _ChutePainter(at, size, chute, turn) : null,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: at.dx - size / 2,
                      top: at.dy - size * 170 / 160,
                      child: Transform.rotate(
                        angle: turn,
                        alignment: const Alignment(0, -1.6),
                        child: Transform.scale(
                          scale: scale,
                          alignment: Alignment.bottomCenter,
                          child: Transform.flip(flipX: flip, child: child),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // ---------------- Recado ----------------

  Widget _speech() {
    final words = _msg.text.split(' ');
    return Semantics(
      liveRegion: true,
      label: '${_msg.title} ${_msg.text}',
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _words,
          builder: (context, _) {
            final v = _words.value * (words.length + 4);
            Color at(int i) => Colors.white.withValues(alpha: (v - i).clamp(0.0, 1.0));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_msg.title, style: wideStyle(32, color: at(0))),
                const SizedBox(height: 10),
                Text.rich(
                  TextSpan(children: [for (final (i, x) in words.indexed) TextSpan(text: i == 0 ? x : ' $x', style: TextStyle(color: at(i + 2)))]),
                  style: const TextStyle(fontSize: 21, height: 1.38, fontWeight: FontWeight.w600),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _sheet(EdgeInsets pad) {
    final p = Pal.of(context);
    return PaperSheet(
      padding: EdgeInsets.fromLTRB(20, 22, 20, 16 + pad.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_msg.tipIsAdvice ? 'Dica do Guará' : 'Para hoje', style: wideStyle(18, color: p.ink, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(_msg.tip, style: TextStyle(fontSize: 17, height: 1.42, color: p.ink)),
          const SizedBox(height: 18),
          // Quanto tempo falta para fechar sozinho.
          AnimatedBuilder(
            animation: _read,
            builder: (context, _) => LaneBar(progress: 1 - _read.value, height: 7, animate: false),
          ),
          const SizedBox(height: 12),
          Text('Toque para continuar. Dá para desligar no Perfil.', style: TextStyle(fontSize: 13.5, height: 1.35, color: p.muted)),
        ],
      ),
    );
  }
}

/// Paraquedas listrado, preso nos ombros; murcha quando ele pisa no chão.
class _ChutePainter extends CustomPainter {
  final Offset feet;
  final double size, open, turn;
  _ChutePainter(this.feet, this.size, this.open, this.turn);

  @override
  void paint(Canvas g, Size s) {
    final k = size / 160;
    g.save();
    // Gira junto com o Guará, em torno do alto dele.
    final pivot = feet - Offset(0, size * 170 / 160 * 1.3);
    g.translate(pivot.dx, pivot.dy);
    g.rotate(turn);
    g.translate(-pivot.dx, -pivot.dy);
    final base = feet - Offset(4 * k, 92 * k);
    const w = 92.0;
    final top = base - Offset(0, 176 * k * open);
    final h = 78 * k * open;
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.85 * open)
      ..strokeWidth = 1.4;
    for (final x in const [-1.0, -0.34, 0.34, 1.0]) {
      g.drawLine(base, top + Offset(x * w * k, h * 0.98), line);
    }
    const n = 6;
    for (var i = 0; i < n; i++) {
      final a = -1 + 2 * i / n, b = -1 + 2 * (i + 1) / n;
      final p = Path()
        ..moveTo(top.dx + a * w * k, top.dy + h)
        ..quadraticBezierTo(top.dx + a * w * k * 1.02, top.dy + h * 0.10, top.dx, top.dy)
        ..quadraticBezierTo(top.dx + b * w * k * 1.02, top.dy + h * 0.10, top.dx + b * w * k, top.dy + h)
        ..quadraticBezierTo(top.dx + (a + b) / 2 * w * k, top.dy + h * 0.80, top.dx + a * w * k, top.dy + h)
        ..close();
      g.drawPath(p, Paint()..color = (i.isEven ? const Color(0xFF12B886) : Colors.white).withValues(alpha: open));
    }
    g.restore();
  }

  @override
  bool shouldRepaint(_ChutePainter o) => o.feet != feet || o.open != open || o.turn != turn;
}
