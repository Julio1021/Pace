import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../domain/route_profile.dart';
import '../world/sculpture.dart';

/// Ritmo e altitude no mesmo desenho, ao longo da distância. Arraste o dedo:
/// o cursor anda junto com o Guará na maquete.
class EffortChart extends StatelessWidget {
  final RouteProfile profile;
  final ValueListenable<double> cursor;
  final ValueChanged<double> onScrub;
  final double height;
  const EffortChart({super.key, required this.profile, required this.cursor, required this.onScrub, this.height = 126});

  static const pad = 4.0;

  @override
  Widget build(BuildContext context) {
    final alt = profile.minAlt != null && profile.maxAlt! - profile.minAlt! >= 4;
    return Semantics(
      label: 'Gráfico de ritmo${alt ? ' e altitude' : ''} ao longo de ${profile.km.toStringAsFixed(1).replaceAll('.', ',')} km',
      child: LayoutBuilder(builder: (context, c) {
        void scrub(double x) => onScrub(((x - pad) / (c.maxWidth - 2 * pad)).clamp(0.0, 1.0));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            HapticFeedback.selectionClick();
            scrub(d.localPosition.dx);
          },
          onHorizontalDragUpdate: (d) => scrub(d.localPosition.dx),
          child: SizedBox(
            height: height,
            width: c.maxWidth,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(child: CustomPaint(painter: _ChartPainter(profile, alt, Pal.of(context).greens))),
                CustomPaint(painter: _CursorPainter(profile, cursor, alt)),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// Geometria comum ao gráfico e ao cursor.
class _Geo {
  final Size s;
  final RouteProfile p;
  final bool alt;
  _Geo(this.s, this.p, this.alt);

  double get base => s.height - 22;
  double x(double f) => EffortChart.pad + f * (s.width - 2 * EffortChart.pad);
  double paceY(double pace) {
    final low = alt ? base * 0.60 : base - 8;
    return low - (low - 8) * p.effort(pace);
  }

  double altY(double a) => base - 3 - (base * 0.34) * (a - p.minAlt!) / math.max(1, p.maxAlt! - p.minAlt!);
}

class _ChartPainter extends CustomPainter {
  final RouteProfile p;
  final bool alt;
  final Greens greens;
  _ChartPainter(this.p, this.alt, this.greens);

  @override
  void paint(Canvas g, Size s) {
    final k = _Geo(s, p, alt);
    final n = p.s.length;
    if (alt) {
      final a = Path()..moveTo(k.x(0), k.base);
      for (var i = 0; i < n; i++) {
        a.lineTo(k.x(i / (n - 1)), k.altY(p.s[i].alt!));
      }
      a
        ..lineTo(k.x(1), k.base)
        ..close();
      g.drawPath(a, Paint()..shader = ui.Gradient.linear(Offset(0, k.base * 0.6), Offset(0, k.base), const [Color(0xFF3B7A63), Color(0xFF1B4536)]));
    } else {
      final a = Path()..moveTo(k.x(0), k.base);
      for (var i = 0; i < n; i++) {
        a.lineTo(k.x(i / (n - 1)), k.paceY(p.s[i].pace));
      }
      a
        ..lineTo(k.x(1), k.base)
        ..close();
      g.drawPath(a, Paint()..shader = ui.Gradient.linear(const Offset(0, 0), Offset(0, k.base), [greens.bright.withAlpha(0x55), greens.bright.withAlpha(0x08)]));
    }
    // Eixo: um risco por quilômetro.
    final step = p.km <= 12 ? 1 : (p.km <= 30 ? 5 : 10);
    g.drawLine(Offset(k.x(0), k.base), Offset(k.x(1), k.base), Paint()
      ..color = const Color(0xFF3A6152)
      ..strokeWidth = 1.2);
    for (var q = 1; q <= p.km; q++) {
      final x = k.x(q / p.km);
      final big = q % step == 0;
      g.drawLine(Offset(x, k.base), Offset(x, k.base + (big ? 5 : 3)), Paint()
        ..color = const Color(0xFF6E9385)
        ..strokeWidth = 1.2);
      if (big && x < s.width - 8) {
        final t = TextPainter(
          text: TextSpan(text: '$q', style: numStyle(15, color: const Color(0xFFB5CBC2), weight: FontWeight.w500, height: 1)),
          textDirection: TextDirection.ltr,
        )..layout();
        t.paint(g, Offset(x - t.width / 2, k.base + 7));
        t.dispose();
      }
    }
    for (var i = 0; i < n - 1; i++) {
      g.drawLine(
        Offset(k.x(i / (n - 1)), k.paceY(p.s[i].pace)),
        Offset(k.x((i + 1) / (n - 1)), k.paceY(p.s[i + 1].pace)),
        Paint()
          ..color = effortColor(p.effort(p.s[i].pace), greens.ramp)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_ChartPainter o) => o.p != p || o.alt != alt || o.greens != greens;
}

class _CursorPainter extends CustomPainter {
  final RouteProfile p;
  final ValueListenable<double> cursor;
  final bool alt;
  _CursorPainter(this.p, this.cursor, this.alt) : super(repaint: cursor);

  @override
  void paint(Canvas g, Size s) {
    final k = _Geo(s, p, alt);
    final f = cursor.value.clamp(0.0, 1.0);
    final x = k.x(f), y = k.paceY(p.at(f).pace);
    g.drawLine(Offset(x, 0), Offset(x, k.base), Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..strokeWidth = 1.4);
    g.drawCircle(Offset(x, y), 7.5, Paint()..color = Colors.white);
    g.drawCircle(Offset(x, y), 5, Paint()..color = PaceColors.you);
  }

  @override
  bool shouldRepaint(_CursorPainter o) => o.p != p || o.alt != alt;
}
