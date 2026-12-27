import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/theme.dart';

/// Barras de quilometragem com o valor escrito na própria barra, sem eixo.
/// Toque ou arraste para destacar uma delas.
class KmBars extends StatefulWidget {
  final List<({String label, double km})> data;
  final double height;

  /// Mostra um rótulo a cada N barras.
  final int labelEvery;
  const KmBars({super.key, required this.data, this.height = 190, this.labelEvery = 1});

  @override
  State<KmBars> createState() => _KmBarsState();
}

class _KmBarsState extends State<KmBars> {
  int? _sel;

  @override
  void didUpdateWidget(KmBars old) {
    super.didUpdateWidget(old);
    if (old.data.length != widget.data.length || (old.data.isNotEmpty && old.data.first.label != widget.data.first.label)) _sel = null;
  }

  void _pick(double x, double w) {
    final i = (x / w * widget.data.length).floor().clamp(0, widget.data.length - 1);
    if (i == _sel || widget.data[i].km <= 0) return;
    HapticFeedback.selectionClick();
    setState(() => _sel = i);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    final best = widget.data.isEmpty ? null : widget.data.reduce((a, b) => a.km >= b.km ? a : b);
    return Semantics(
      label: best == null ? 'Sem dados' : 'Gráfico de quilômetros. Maior valor: ${best.label}, ${Fmt.kmShort(best.km * 1000)} km',
      child: LayoutBuilder(
        builder: (context, c) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _pick(d.localPosition.dx, c.maxWidth),
          onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx, c.maxWidth),
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size(c.maxWidth, widget.height),
              painter: _BarsPainter(widget.data, _sel, widget.labelEvery, p, k.clamp(1.0, 1.35)),
            ),
          ),
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  final List<({String label, double km})> data;
  final int? sel;
  final int every;
  final Pal p;
  final double k;
  _BarsPainter(this.data, this.sel, this.every, this.p, this.k);

  @override
  void paint(Canvas g, Size s) {
    if (data.isEmpty) return;
    final foot = 24.0 * k, head = 24.0 * k;
    final base = s.height - foot;
    final slot = s.width / data.length;
    final w = (slot * 0.68).clamp(2.6, 40.0);
    final top = math.max(1.0, data.fold<double>(0, (m, e) => math.max(m, e.km)));
    final maxI = data.indexWhere((e) => e.km == top);
    final roomy = slot >= 25 * k;

    TextPainter text(String t, TextStyle st) => TextPainter(text: TextSpan(text: t, style: st), textDirection: TextDirection.ltr)..layout();

    for (var i = 0; i < data.length; i++) {
      final km = data[i].km;
      final cx = slot * (i + 0.5);
      if (km > 0) {
        final h = math.max(w * 0.6, (base - head) * km / top);
        final r = Radius.circular(math.min(w / 2, 9));
        final on = sel == null || sel == i;
        g.drawRRect(
          RRect.fromRectAndCorners(Rect.fromLTWH(cx - w / 2, base - h, w, h), topLeft: r, topRight: r, bottomLeft: Radius.circular(r.x * 0.45), bottomRight: Radius.circular(r.x * 0.45)),
          Paint()..color = on ? PaceColors.mint : (p.dark ? const Color(0xFF1F6A50) : const Color(0xFFB4E2D0)),
        );
        // O valor vai na barra: em todas se couber; senão, na maior e na tocada.
        if (roomy || i == sel || (sel == null && i == maxI)) {
          final t = text(km >= 99.5 ? Fmt.integer(km) : Fmt.kmShort(km * 1000), numStyle((i == sel ? 19 : 16) * k, color: on ? p.ink : p.muted, height: 1));
          final x = (cx - t.width / 2).clamp(0.0, s.width - t.width);
          t.paint(g, Offset(x, base - h - t.height - 4));
          t.dispose();
        }
      } else {
        g.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx - w / 2, base - 3, w, 3), const Radius.circular(1.5)), Paint()..color = p.dark ? const Color(0xFF29493D) : const Color(0xFFD3DFDA));
      }
      // Rótulos espaçados por igual; o último só se não colar no anterior.
      final last = data.length - 1;
      final show = i == sel ||
          (sel == null || (i - sel!).abs() >= every) &&
              (i % every == 0 ? (every == 1 || i == last || last - i >= every ~/ 2 + 1) : (i == last && last % every >= (every / 2).ceil()));
      if (show) {
        final t = text(data[i].label, TextStyle(fontFamily: kTextFont, fontSize: 13 * k, height: 1, fontWeight: i == sel ? FontWeight.w700 : FontWeight.w500, color: i == sel ? p.ink : p.muted));
        if (every > 1 || t.width <= slot + 4 || i == sel) t.paint(g, Offset((cx - t.width / 2).clamp(0.0, s.width - t.width), base + 9));
        t.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter o) => o.data != data || o.sel != sel || o.k != k || o.p.dark != p.dark;
}
