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

  /// A tela de antes, enquanto a troca acontece.
  _Before? _before;

  /// Último toque: de onde a cor nova se espalha.
  Offset? _touch;
  DateTime _when = DateTime(0);

  void _drop() {
    _before?.image.dispose();
    _before = null;
  }

  /// O que está na tela agora. No meio de outra troca é a mistura das duas, para quem toca
  /// duas vezes seguidas não ver a cor pular.
  ui.Image _photo(RenderRepaintBoundary box, double dpr) {
    final now = box.toImageSync(pixelRatio: dpr);
    final old = _before;
    if (old == null) return now;
    final rec = ui.PictureRecorder(), g = Canvas(rec)..scale(dpr);
    _cover(g, box.size, now, Paint());
    old.paint(g, box.size, _c.value);
    final pic = rec.endRecording();
    final both = pic.toImageSync(now.width, now.height);
    pic.dispose();
    now.dispose();
    return both;
  }

  @override
  void didUpdateWidget(LookChange old) {
    super.didUpdateWidget(old);
    final glass = old.finish != widget.finish;
    if ((!glass && old.accent == widget.accent) || !motionOn(context)) return;
    final box = _key.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize) return;
    try {
      final photo = _photo(box, MediaQuery.devicePixelRatioOf(context));
      _drop();
      _before = _Before(
        photo,
        wave: !glass,
        // Quem trocou pelo leitor de tela não tocou num ponto: a cor sai do meio.
        from: DateTime.now().difference(_when).inMilliseconds < 1500 ? _touch : null,
        color: Greens.of(widget.accent).vivid,
        clear: widget.finish == GlassFinish.clear,
      );
      _c
        ..duration = Duration(milliseconds: glass ? 620 : 780)
        ..forward(from: 0);
    } catch (_) {
      _drop(); // sem a foto, a troca é direta
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _before?.image.dispose();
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
            if (_before != null) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _ChangePainter(_before!, _c)))),
          ],
        ),
      );
}

void _cover(Canvas g, Size s, ui.Image i, Paint p) => g.drawImageRect(i, Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()), Offset.zero & s, p);

/// A tela de antes, desenhada por cima da nova com [t] de 0 a 1: some aos poucos ou, na
/// onda do verde, abre um buraco de borda macia que cresce em volta do dedo, com um fio de
/// luz da cor nova na borda.
class _Before {
  final ui.Image image;
  final bool wave;
  final Offset? from;
  final Color color;

  /// Vidro translúcido: a borda da onda é luz somada; no fosco, que já é claro, é tinta.
  final bool clear;
  const _Before(this.image, {required this.wave, required this.from, required this.color, required this.clear});

  static const _soft = 110.0;
  static const _fade = Interval(0.12, 1, curve: Curves.easeInOutCubic);
  static const _spread = Cubic(0.35, 0.05, 0.30, 1);

  void paint(Canvas g, Size s, double t) {
    final all = Offset.zero & s;
    if (!wave) {
      _cover(g, s, image, Paint()..color = Colors.black.withValues(alpha: 1 - _fade.transform(t)));
      return;
    }
    final at = from ?? s.center(Offset.zero);
    final far = math.sqrt(math.pow(math.max(at.dx, s.width - at.dx), 2) + math.pow(math.max(at.dy, s.height - at.dy), 2));
    final v = _spread.transform(t), r = (far + _soft) * v;
    if (r <= 0.5) return _cover(g, s, image, Paint());
    final inner = math.max(0.0, r - _soft) / r;
    g.saveLayer(all, Paint());
    _cover(g, s, image, Paint());
    g.drawRect(
      all,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.radial(at, r, const [Color(0x00000000), Color(0x00000000), Color(0x59000000), Color(0xFF000000)], [0, inner, inner + (1 - inner) * 0.55, 1]),
    );
    g.restore();
    final glow = (clear ? 0.20 : 0.30) * (1 - v) * math.min(1.0, t * 8);
    if (glow <= 0.004) return;
    g.drawRect(
      all,
      Paint()
        ..blendMode = clear ? BlendMode.plus : BlendMode.srcOver
        ..shader = ui.Gradient.radial(at, r, [color.withValues(alpha: 0), color.withValues(alpha: 0), color.withValues(alpha: glow), color.withValues(alpha: 0)], [0, inner * 0.92, inner + (1 - inner) * 0.6, 1]),
    );
  }
}

class _ChangePainter extends CustomPainter {
  final _Before before;
  final Animation<double> t;
  _ChangePainter(this.before, this.t) : super(repaint: t);

  @override
  void paint(Canvas g, Size s) => before.paint(g, s, t.value.clamp(0.0, 1.0));

  @override
  bool shouldRepaint(_ChangePainter o) => o.before != before;
}
