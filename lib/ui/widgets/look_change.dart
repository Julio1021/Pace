import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/theme.dart';
import '../../state/app_state.dart';
import 'pace_ui.dart';

/// Troca de visual com o app aberto. Quando o vidro muda, a tela de antes se desfaz por
/// cima da nova; quando muda o verde, a cor nova se espalha a partir do dedo.
class LookChange extends StatefulWidget {
  final GlassFinish finish;
  final Accent accent;
  final Widget child;
  const LookChange({super.key, required this.finish, required this.accent, required this.child});

  @override
  State<LookChange> createState() => _LookChangeState();
}

class _LookChangeState extends State<LookChange> with SingleTickerProviderStateMixin {
  final _key = GlobalKey();
  late final _c = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) setState(_drop);
    });
  ui.Image? _before;

  /// A onda do verde, em vez da passagem de uma tela para a outra.
  bool _wave = false;

  /// De onde a cor nova se espalha: o último toque. Quem trocou pelo leitor de tela não
  /// tocou num ponto, e a cor sai do meio.
  Offset? _touch, _from;
  DateTime _when = DateTime(0);

  void _drop() {
    _before?.dispose();
    _before = null;
  }

  @override
  void didUpdateWidget(LookChange old) {
    super.didUpdateWidget(old);
    final glass = old.finish != widget.finish;
    if ((!glass && old.accent == widget.accent) || !motionOn(context)) return;
    final box = _key.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize) return;
    try {
      _drop();
      _before = box.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      _wave = !glass;
      _from = DateTime.now().difference(_when).inMilliseconds < 1500 ? _touch : null;
      _c
        ..duration = Duration(milliseconds: glass ? 620 : 780)
        ..forward(from: 0);
    } catch (_) {
      _before = null; // sem a foto, a troca é direta
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _before?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          _touch = e.localPosition;
          _when = DateTime.now();
        },
        child: Stack(
          textDirection: TextDirection.ltr,
          fit: StackFit.passthrough,
          children: [
            RepaintBoundary(key: _key, child: widget.child),
            if (_before != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: _wave
                      ? CustomPaint(
                          painter: _WavePainter(_before!, _c, _from, Greens.of(widget.accent).vivid, widget.finish == GlassFinish.clear),
                        )
                      : FadeTransition(
                          opacity: Tween(begin: 1.0, end: 0.0).animate(CurvedAnimation(parent: _c, curve: const Interval(0.12, 1, curve: Curves.easeInOutCubic))),
                          child: RawImage(image: _before, fit: BoxFit.fill),
                        ),
                ),
              ),
          ],
        ),
      );
}

/// A tela de antes, com um buraco de borda macia que cresce em volta do dedo; na borda, um
/// fio de luz da cor nova.
class _WavePainter extends CustomPainter {
  final ui.Image before;
  final Animation<double> t;
  final Offset? from;
  final Color color;

  /// Vidro translúcido: a borda é luz somada; no fosco, que já é claro, é tinta.
  final bool clear;
  _WavePainter(this.before, this.t, this.from, this.color, this.clear) : super(repaint: t);

  static const _soft = 110.0;

  @override
  void paint(Canvas g, Size s) {
    final at = from ?? s.center(Offset.zero), all = Offset.zero & s;
    final far = math.sqrt(math.pow(math.max(at.dx, s.width - at.dx), 2) + math.pow(math.max(at.dy, s.height - at.dy), 2));
    final v = const Cubic(0.35, 0.05, 0.30, 1).transform(t.value.clamp(0.0, 1.0));
    final r = (far + _soft) * v, inner = math.max(0.0, r - _soft) / r;
    if (r <= 0.5) {
      _image(g, s, Paint());
      return;
    }
    g.saveLayer(all, Paint());
    _image(g, s, Paint());
    g.drawRect(
      all,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.radial(at, r, const [Color(0x00000000), Color(0x00000000), Color(0x59000000), Color(0xFF000000)], [0, inner, inner + (1 - inner) * 0.55, 1]),
    );
    g.restore();
    final glow = (clear ? 0.20 : 0.30) * (1 - v) * math.min(1.0, t.value * 8);
    if (glow <= 0.004) return;
    g.drawRect(
      all,
      Paint()
        ..blendMode = clear ? BlendMode.plus : BlendMode.srcOver
        ..shader = ui.Gradient.radial(at, r, [color.withValues(alpha: 0), color.withValues(alpha: 0), color.withValues(alpha: glow), color.withValues(alpha: 0)], [0, inner * 0.92, inner + (1 - inner) * 0.6, 1]),
    );
  }

  void _image(Canvas g, Size s, Paint p) => g.drawImageRect(before, Rect.fromLTWH(0, 0, before.width.toDouble(), before.height.toDouble()), Offset.zero & s, p);

  @override
  bool shouldRepaint(_WavePainter o) => o.before != before || o.from != from || o.color != color;
}
