import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'pace_ui.dart';

/// Tempo em placas que viram, como nos relógios de chegada das corridas de rua.
class FlipText extends StatefulWidget {
  final String text;
  final double height;
  final Color color;
  final Color tile;
  final int delayMs;

  /// Placas vazias (distância ainda sem marca).
  final bool blank;
  const FlipText(this.text, {super.key, this.height = 40, this.color = PaceColors.gold, this.tile = const Color(0xFF030B08), this.delayMs = 0, this.blank = false});

  /// Largura que o texto ocupa.
  static double widthFor(String text, double height) {
    var w = 0.0;
    for (final c in text.split('')) {
      w += _isTile(c) ? height * 0.66 + 2 : height * 0.26;
    }
    return w;
  }

  static bool _isTile(String c) => c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;

  @override
  State<FlipText> createState() => _FlipTextState();
}

class _FlipTextState extends State<FlipText> with SingleTickerProviderStateMixin {
  static const _flip = 130, _stagger = 55, _turns = 3;
  late final AnimationController _c = AnimationController(vsync: this, duration: Duration(milliseconds: _total));
  bool _started = false;

  int get _total => widget.delayMs + widget.text.length * _stagger + _turns * _flip + 40;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    widget.blank || !motionOn(context) ? _c.value = 1 : _c.forward();
  }

  @override
  void didUpdateWidget(FlipText old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text) return;
    _c.duration = Duration(milliseconds: _total);
    if (motionOn(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: widget.blank ? 'sem marca' : widget.text,
        child: CustomPaint(
          size: Size(FlipText.widthFor(widget.text, widget.height), widget.height),
          painter: _FlipPainter(widget, _c, _total),
        ),
      );
}

class _FlipPainter extends CustomPainter {
  final FlipText w;
  final Animation<double> t;
  final int total;
  _FlipPainter(this.w, this.t, this.total) : super(repaint: t);

  final Map<String, TextPainter> _cache = {};
  TextPainter _glyph(String c) => _cache.putIfAbsent(
        c,
        () => TextPainter(
          text: TextSpan(text: c, style: numStyle(w.height * 0.88, color: w.color, height: 1).copyWith(letterSpacing: 0)),
          textDirection: TextDirection.ltr,
        )..layout(),
      );

  @override
  void paint(Canvas g, Size s) {
    final h = s.height, tw = h * 0.66, mid = h / 2;
    final ms = t.value * total - w.delayMs;
    var x = 0.0;
    for (final (i, c) in w.text.split('').indexed) {
      if (!FlipText._isTile(c)) {
        final cx = x + h * 0.13;
        final dot = Paint()..color = w.blank ? const Color(0xFF3B5A4F) : w.color;
        if (c == ':') g.drawCircle(Offset(cx, h * 0.36), h * 0.055, dot);
        g.drawCircle(Offset(cx, h * (c == ':' ? 0.64 : 0.80)), h * 0.055, dot);
        x += h * 0.26;
        continue;
      }
      final d = c.codeUnitAt(0) - 48;
      // Passa por dois algarismos antes de parar no certo.
      final seq = [' ', '${(d + 6) % 10}', '${(d + 8) % 10}', c];
      final e = (ms - i * _FlipTextState._stagger) / _FlipTextState._flip;
      final n = e.floor();
      final r = Rect.fromLTWH(x + 1, 0, tw, h);
      if (w.blank) {
        _half(g, r, mid, ' ', true);
        _half(g, r, mid, ' ', false);
      } else if (e < 0 || n >= _FlipTextState._turns) {
        final now = e < 0 ? ' ' : c;
        _half(g, r, mid, now, true);
        _half(g, r, mid, now, false);
      } else {
        final f = e - n, a = seq[n], b = seq[n + 1];
        _half(g, r, mid, b, true);
        _half(g, r, mid, a, false);
        final k = math.cos(math.pi * f);
        g.save();
        g.translate(0, mid);
        g.scale(1, k.abs());
        g.translate(0, -mid);
        _half(g, r, mid, k > 0 ? a : b, k > 0, shade: 0.45 * (1 - k.abs()));
        g.restore();
      }
      // Dobradiça.
      g.drawRect(Rect.fromLTWH(r.left, mid - 0.7, tw, 1.4), Paint()..color = const Color(0xFF173B2F));
      x += tw + 2;
    }
  }

  void _half(Canvas g, Rect r, double mid, String c, bool top, {double shade = 0}) {
    final clip = top ? Rect.fromLTRB(r.left, r.top, r.right, mid) : Rect.fromLTRB(r.left, mid, r.right, r.bottom);
    final rad = Radius.circular(r.height * 0.11);
    g.save();
    g.clipRect(clip);
    g.drawRRect(RRect.fromRectAndRadius(r, rad), Paint()..color = top ? Color.lerp(w.tile, const Color(0xFF2B5143), 0.20)! : w.tile);
    if (c != ' ') {
      final p = _glyph(c);
      p.paint(g, Offset(r.center.dx - p.width / 2, r.center.dy - p.height / 2));
    }
    if (shade > 0) g.drawRect(clip, Paint()..color = Colors.black.withValues(alpha: shade));
    g.restore();
  }

  @override
  bool shouldRepaint(_FlipPainter o) => o.w.text != w.text || o.w.height != w.height || o.w.color != w.color || o.w.blank != w.blank;
}
