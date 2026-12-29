import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'pace_ui.dart';

/// A borda da tela é a rua em volta do quarteirão: cada quilômetro é uma volta.
/// O ponto laranja é você; ao fechar o quilômetro, a volta inteira acende. A
/// placa no alto diz em que quilômetro você está.
class LapRing extends StatelessWidget {
  /// Distância em quilômetros.
  final double km;
  final bool paused;
  final EdgeInsets inset;
  const LapRing({super.key, required this.km, required this.paused, required this.inset});

  @override
  Widget build(BuildContext context) {
    final greens = Pal.of(context).greens;
    Widget ring(double v) => RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: LapRingPainter(v, paused, inset, greens)));
    if (!motionOn(context)) return ring(km);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: km, end: km),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOut,
      builder: (context, v, _) => ring(v),
    );
  }
}

class LapRingPainter extends CustomPainter {
  final double km;
  final bool paused;
  final EdgeInsets inset;
  final Greens greens;
  LapRingPainter(this.km, this.paused, this.inset, [this.greens = Greens.mint]);

  static const width = 13.0;
  static const _radius = 42.0;

  /// Contorno a partir do meio do topo, no sentido horário, deslocado [d] para dentro.
  Path _path(Size s, double d) {
    final r = Rect.fromLTRB(inset.left + d, inset.top + d, s.width - inset.right - d, s.height - inset.bottom - d);
    final q = math.max(4.0, _radius - d);
    return Path()
      ..moveTo(r.center.dx, r.top)
      ..lineTo(r.right - q, r.top)
      ..arcToPoint(Offset(r.right, r.top + q), radius: Radius.circular(q))
      ..lineTo(r.right, r.bottom - q)
      ..arcToPoint(Offset(r.right - q, r.bottom), radius: Radius.circular(q))
      ..lineTo(r.left + q, r.bottom)
      ..arcToPoint(Offset(r.left, r.bottom - q), radius: Radius.circular(q))
      ..lineTo(r.left, r.top + q)
      ..arcToPoint(Offset(r.left + q, r.top), radius: Radius.circular(q))
      ..close();
  }

  @override
  void paint(Canvas g, Size s) {
    final mid = _path(s, width / 2);
    final p = km - km.floorToDouble();
    Paint stroke(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..color = c;
    g.drawPath(mid, stroke(const Color(0xFF26363A), width));

    final m = mid.computeMetrics().first;
    // A volta que acabou de fechar some aos poucos.
    if (km >= 1 && p < 0.05 && !paused) {
      g.drawPath(mid, stroke(PaceColors.gold.withValues(alpha: 1 - p / 0.05), width));
    }
    final top = inset.top, bottom = s.height - inset.bottom;
    final fill = stroke(greens.solid, width);
    if (paused) {
      fill.color = const Color(0xFF5E7A70);
    } else {
      fill.shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [greens.bright, greens.ring])
          .createShader(Rect.fromLTRB(0, top, s.width, bottom));
    }
    if (p > 0) g.drawPath(m.extractPath(0, m.length * p), fill);

    // Faixa tracejada no meio da rua e o meio-fio dos dois lados.
    final n = (m.length / 24).round(), pitch = m.length / n;
    final dash = stroke(Colors.white.withValues(alpha: 0.50), 1.5);
    for (var i = 0; i < n; i++) {
      final a = pitch * (i + 0.5);
      g.drawPath(m.extractPath(a, a + pitch * 0.48), a < m.length * p ? (stroke(PaceColors.bgDark.withValues(alpha: 0.34), 1.5)) : dash);
    }
    for (final d in const [0.0, width]) {
      g.drawPath(_path(s, d), stroke(Colors.white.withValues(alpha: 0.30), 1.2));
    }
    final at = m.getTangentForOffset(m.length * p)?.position;
    if (at != null) {
      g.drawCircle(at, 11, Paint()..color = Colors.white);
      g.drawCircle(at, 7.6, Paint()..color = paused ? const Color(0xFF5E7A70) : PaceColors.you);
    }
    // Placa do quilômetro em curso.
    final tp = TextPainter(
      text: TextSpan(children: [
        TextSpan(text: 'km ', style: const TextStyle(fontFamily: kTextFont, fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white)),
        TextSpan(text: '${km.floor() + 1}', style: numStyle(17, color: Colors.white)),
      ]),
      textDirection: TextDirection.ltr,
    )..layout();
    final board = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(s.width / 2, inset.top + width / 2), width: tp.width + 18, height: 23),
      const Radius.circular(6),
    );
    g.drawRRect(board.inflate(1.8), Paint()..color = Colors.white);
    g.drawRRect(board, Paint()..color = paused ? const Color(0xFF5E7A70) : greens.fill);
    tp.paint(g, board.center - Offset(tp.width / 2, tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(LapRingPainter o) => o.km != km || o.paused != paused || o.inset != inset || o.greens != greens;
}

/// Régua que desliza sob um ponteiro fixo: o agora no centro, e um marcador
/// na média (ou no alvo). Mais rápido fica sempre à direita.
class EffortRuler extends StatelessWidget {
  /// Ritmo em s/km ou velocidade em km/h; null = sem leitura agora.
  final double? value;
  final double? reference;
  final bool speed;
  const EffortRuler({super.key, required this.value, required this.reference, this.speed = false});

  @override
  Widget build(BuildContext context) {
    final v = value ?? reference;
    if (v == null) return const SizedBox(height: 46);
    final green = Pal.of(context).greens.bright;
    Widget paint(double x) => ExcludeSemantics(
          child: RepaintBoundary(child: CustomPaint(size: const Size.fromHeight(46), painter: _RulerPainter(x, reference, speed, value != null, green))),
        );
    if (!motionOn(context)) return paint(v);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: v, end: v),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOut,
      builder: (context, x, _) => paint(x),
    );
  }
}

class _RulerPainter extends CustomPainter {
  final double v;
  final double? ref;
  final bool speed;
  final bool live;
  final Color green;
  _RulerPainter(this.v, this.ref, this.speed, this.live, this.green);

  String _label(double x) => speed ? '${x.round()}' : '${x ~/ 60}:${(x % 60).round().toString().padLeft(2, '0')}';

  @override
  void paint(Canvas g, Size s) {
    final cx = s.width / 2;
    // Pixels por unidade: 10 s de ritmo (ou 1 km/h) dão um passo confortável.
    final per = speed ? s.width / 14 : s.width / 92;
    final small = speed ? 1.0 : 5.0, big = speed ? 5.0 : 20.0, mid = speed ? 1.0 : 10.0;
    double xOf(double u) => cx + (speed ? u - v : v - u) * per;
    g.save();
    g.clipRect(Rect.fromLTWH(0, -8, s.width, s.height + 16));
    final span = s.width / 2 / per;
    for (var u = ((v - span) / small).ceil() * small; u <= v + span; u += small) {
      if (u < 0) continue;
      final x = xOf(u);
      final fade = (1 - (x - cx).abs() / (s.width / 2)).clamp(0.0, 1.0);
      final isBig = (u % big).abs() < 0.01, isMid = (u % mid).abs() < 0.01;
      g.drawRect(
        Rect.fromLTWH(x - 0.8, isMid ? 2 : 7, 1.6, isMid ? 17 : 12),
        Paint()..color = Colors.white.withValues(alpha: (isMid ? 0.78 : 0.4) * fade),
      );
      if (isBig) {
        final t = TextPainter(
          text: TextSpan(text: _label(u), style: numStyle(16, color: const Color(0xFFC6DAD1).withValues(alpha: fade), weight: FontWeight.w500)),
          textDirection: TextDirection.ltr,
        )..layout();
        t.paint(g, Offset(x - t.width / 2, 25));
        t.dispose();
      }
    }
    final r = ref;
    if (r != null && live) {
      final x = xOf(r).clamp(4.0, s.width - 4);
      final better = speed ? v >= r : v <= r;
      g.drawRect(Rect.fromLTRB(math.min(x, cx), 0, math.max(x, cx), 4), Paint()..color = better ? green : PaceColors.youBright);
      g.drawPath(
        Path()
          ..moveTo(x, 20)
          ..lineTo(x - 5.5, 28)
          ..lineTo(x + 5.5, 28)
          ..close(),
        Paint()..color = Colors.white,
      );
    }
    g.restore();
    if (live) {
      g.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, 10), width: 4.4, height: 27), const Radius.circular(2.2)), Paint()..color = PaceColors.youBright);
    }
  }

  @override
  bool shouldRepaint(_RulerPainter o) => o.v != v || o.ref != ref || o.live != live || o.speed != speed || o.green != green;
}

/// Botão em cápsula que só dispara depois de segurado; o preenchimento
/// mostra quanto falta.
class HoldPill extends StatefulWidget {
  final String label;

  /// Nome da ação, para o aviso e a confirmação por leitor de tela.
  final String action;
  final Color color, fill, ink;
  final IconData? icon;
  final double height;
  final VoidCallback onDone;
  final void Function(String message)? onHint;

  const HoldPill({
    super.key,
    required this.label,
    required this.action,
    required this.color,
    required this.fill,
    required this.ink,
    required this.onDone,
    this.icon,
    this.height = 72,
    this.onHint,
  });

  @override
  State<HoldPill> createState() => _HoldPillState();
}

class _HoldPillState extends State<HoldPill> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
    reverseDuration: const Duration(milliseconds: 260),
  )..addStatusListener((s) {
      if (s != AnimationStatus.completed) return;
      widget.onDone();
      _c.reset();
    });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Alternativa ao "segurar" para leitores de tela: confirma num diálogo.
  Future<void> _confirm() async {
    final ok = await showGlass<bool>(
      context: context,
      builder: (ctx) => GlassDialog(
        title: Text('${widget.action}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          GemButton(onPressed: () => Navigator.pop(ctx, true), child: Text(widget.action)),
        ],
      ),
    );
    if (ok == true && mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(widget.height / 2);
    return Semantics(
      button: true,
      label: widget.action,
      hint: 'segure para confirmar',
      onTap: _confirm,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _c.forward(),
        onTapUp: (_) {
          if (_c.value < 0.35) widget.onHint?.call('Segure para ${widget.action.toLowerCase()}');
          _c.reverse();
        },
        onTapCancel: () => _c.reverse(),
        child: DecoratedBox(
          decoration: GlassDeco(GlassSpec.gem(widget.color, thick: 3.5, tone: GlassTone.night)),
          child: SizedBox(
            height: widget.height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: r,
                  child: AnimatedBuilder(
                    animation: _c,
                    builder: (context, _) => Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(widthFactor: _c.value, heightFactor: 1, child: ColoredBox(color: widget.fill.withValues(alpha: 0.88))),
                    ),
                  ),
                ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.icon != null) ...[Icon(widget.icon, color: widget.ink, size: 24), const SizedBox(width: 9)],
                          Text(widget.label, maxLines: 1, style: wideStyle(17, color: widget.ink, height: 1.1)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
