import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../domain/intro_messages.dart';
import '../state/app_state.dart';
import 'glass/backdrop.dart';
import 'widgets/guara.dart';
import 'widgets/pace_ui.dart';
import 'widgets/scene_scroll.dart';
import 'world/sky.dart';
import 'world/sky_now.dart';
import 'world/trail.dart';
import 'world/trail_scene.dart';

GuaraPose _pose(GuaraPoseHint h) => switch (h) {
      GuaraPoseHint.wave => GuaraPose.wave,
      GuaraPoseHint.run => GuaraPose.run,
      GuaraPoseHint.celebrate => GuaraPose.celebrate,
      GuaraPoseHint.sleep => GuaraPose.sleep,
    };

/// Abertura: o Guará chega de um jeito diferente a cada vez (correndo, de
/// paraquedas, aos pulos, espiando por trás do papel), cada vez num canto da
/// trilha do lago, e dá o recado do momento sob o céu de agora. Fica o tempo de
/// ler com calma (a faixa mostra o tempo); um toque fecha e a paisagem já é a do
/// Início.
class IntroOverlay extends StatefulWidget {
  final VoidCallback onDone;

  /// Para prints/testes: usa este recado em vez de sortear.
  final IntroMessage? message;

  /// Ponto da trilha (null = sorteia um lugar).
  final double? spot;
  const IntroOverlay({super.key, required this.onDone, this.message, this.spot});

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
  late double _spot;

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
    _spot = widget.spot ?? Trail.spots[math.Random(now.millisecondsSinceEpoch).nextInt(Trail.spots.length)];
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
        IntroEntrance.runIn || IntroEntrance.runInRight => GuaraPose.run,
        IntroEntrance.pop => GuaraPose.celebrate,
        IntroEntrance.drop => GuaraPose.idle,
        IntroEntrance.peek => _pose(_msg.pose),
      };

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context), p = Pal.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBars(lightStatus: true, nav: p.bg),
      child: SceneGlass(
        sky: _sky,
        builder: (context, scene) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _close,
        child: FadeTransition(
          opacity: Tween(begin: 1.0, end: 0.0).animate(CurvedAnimation(parent: _out, curve: Curves.easeInOut)),
          child: Material(
            color: _sky.look.top,
            child: LayoutBuilder(builder: (context, c) {
              final anchor = c.maxHeight - 150;
              final under = _speechBottom(pad, c.maxWidth) - math.min(0, c.maxHeight - _sheetHeight(pad, c.maxWidth) - anchor);
              return Stack(
                children: [
                  Positioned.fill(
                    child: CustomMultiChildLayout(
                      delegate: SceneOverSheet(anchor, through: p.clear),
                      children: [
                        LayoutId(id: 'scene', child: scene(_scene(c.maxWidth, anchor, math.min(186, c.maxHeight * 0.225), under))),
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
      )),
    );
  }

  // ---------------- Cena ----------------

  /// [under] é onde o recado termina, na altura da cena: o sol e a lua ficam
  /// abaixo dele.
  Widget _scene(double w, double anchor, double size, double under) {
    // A trilha cresce junto com o Guará.
    final unit = size / 99;
    final ground = anchor - 54 * unit, horizon = ground - 40 * unit;
    final feet = ground + Trail.feet * unit + size * 0.045;
    final home = Offset(w * 0.55, feet);
    final who = Positioned.fill(
      child: SceneLight(
        look: _sky.look,
        child: AnimatedBuilder(
          animation: _enter,
          child: Guara(key: const ValueKey('guara'), pose: _arrived ? _pose(_msg.pose) : _movingPose, size: size, waves: _arrived ? 2 : 0),
          builder: (context, child) {
            final v = _enter.value;
            var at = home;
            var turn = 0.0, chute = 0.0;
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
                // Chega em três pulos, cada um mais baixo que o outro.
                final t = v;
                final arc = math.sin((t * 3 % 1) * math.pi) * (t < 1 ? 1 - 0.28 * (t * 3).floor() : 0);
                at = Offset(home.dx - (home.dx + size) * (1 - t), feet - size * 0.62 * arc);
                turn = _arrived ? 0 : 0.10 * math.cos((t * 3 % 1) * math.pi);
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
                      child: Transform.flip(flipX: flip, child: child),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    // Quem espia sai de trás do papel, na frente das taboas.
    final over = _msg.entrance == IntroEntrance.peek && _msg.pose != GuaraPoseHint.sleep;
    return Stack(
      children: [
        Positioned.fill(
          child: TrailScene(
            sky: _sky,
            horizon: horizon,
            ground: ground,
            scale: unit,
            cam: () => _spot,
            body: Offset(0.84, math.max(0.66, (under + w * 0.07 + 12) / horizon)),
            weight: 0.46,
            clear: under + 8,
            shallow: Pal.of(context).clear ? anchor + 150 : null,
            runner: over ? null : who,
          ),
        ),
        if (over) who,
      ],
    );
  }

  // ---------------- Recado ----------------

  static const _title = 32.0;
  TextStyle get _textStyle => TextStyle(fontFamily: kTextFont, fontSize: _msg.text.length > 95 ? 19 : 21, height: 1.38, fontWeight: FontWeight.w600);
  static const _tipStyle = TextStyle(fontFamily: kTextFont, fontSize: 17, height: 1.42);
  static const _hintStyle = TextStyle(fontFamily: kTextFont, fontSize: 13.5, height: 1.35);
  static const _hint = 'Toque para continuar. Dá para desligar no Perfil.';

  /// Onde o recado acaba, medido na tela.
  double _speechBottom(EdgeInsets pad, double w) {
    final k = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);
    return pad.top + 58 + textHeight('A', wideStyle(_title), w - 40, k) + 10 + textHeight(_msg.text, _textStyle, w - 40, k);
  }

  /// Altura do papel com a dica.
  double _sheetHeight(EdgeInsets pad, double w) {
    final k = MediaQuery.textScalerOf(context);
    return 22 + textHeight('A', wideStyle(18), w - 40, k) + 6 + textHeight(_msg.tip, _tipStyle, w - 40, k) + 18 + 8 + 12 + textHeight(_hint, _hintStyle, w - 40, k) + 16 + pad.bottom;
  }

  Widget _speech() {
    final words = _msg.text.split(' ');
    return Semantics(
      liveRegion: true,
      label: '${_msg.title} ${_msg.text}',
      child: ExcludeSemantics(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: AnimatedBuilder(
          animation: _words,
          builder: (context, _) {
            final v = _words.value * (words.length + 4);
            Color at(int i) => Colors.white.withValues(alpha: (v - i).clamp(0.0, 1.0));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(fit: BoxFit.scaleDown, child: Text(_msg.title, style: wideStyle(_title, color: at(0)))),
                const SizedBox(height: 10),
                Text.rich(
                  TextSpan(children: [for (final (i, x) in words.indexed) TextSpan(text: i == 0 ? x : ' $x', style: TextStyle(color: at(i + 2)))]),
                  style: _textStyle,
                ),
              ],
            );
          },
        )),
      ),
    );
  }

  Widget _sheet(EdgeInsets pad) {
    final p = Pal.of(context);
    return GlassSheet(
      padding: EdgeInsets.fromLTRB(20, 22, 20, 16 + pad.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_msg.tipIsAdvice ? 'Dica do Guará' : 'Para hoje', style: wideStyle(18, color: p.ink, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(_msg.tip, style: _tipStyle.copyWith(color: p.ink)),
          const SizedBox(height: 18),
          // Quanto tempo falta para fechar sozinho.
          AnimatedBuilder(
            animation: _read,
            builder: (context, _) => LaneBar(progress: 1 - _read.value, height: 8, animate: false),
          ),
          const SizedBox(height: 12),
          Text(_hint, style: _hintStyle.copyWith(color: p.muted)),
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
