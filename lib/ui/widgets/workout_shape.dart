import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../domain/plans.dart';
import 'pace_ui.dart';

/// O treino desenhado: cada bloco tem a largura do tempo e a altura da
/// intensidade. Dá para reconhecer um intervalado de longe.
class WorkoutShape extends StatelessWidget {
  final List<WorkoutBlock> blocks;
  final double height;
  final double? width;
  final bool dim;
  const WorkoutShape(this.blocks, {super.key, this.height = 30, this.width, this.dim = false});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(size: Size(width ?? double.infinity, height), painter: _ShapePainter(blocks, Pal.of(context), dim)),
      );
}

class _ShapePainter extends CustomPainter {
  final List<WorkoutBlock> blocks;
  final Pal p;
  final bool dim;
  _ShapePainter(this.blocks, this.p, this.dim) : super(repaint: Glass.ready);

  @override
  void paint(Canvas g, Size s) {
    final total = blocks.fold(0.0, (a, b) => a + b.min);
    if (total <= 0) return;
    final big = s.width > 150, gap = big ? 3.0 : 1.6;
    final room = s.width - gap * (blocks.length - 1);
    var x = 0.0;
    for (final b in blocks) {
      final w = room * b.min / total, h = s.height * (0.14 + 0.86 * b.level);
      final col = b.level >= 0.8 ? p.green : (b.level >= 0.45 ? p.greens.level : p.greenMid);
      final r = Rect.fromLTWH(x, s.height - h, w, h), round = (w / 2).clamp(0.0, big ? 5.0 : 2.6);
      if (big && w > 6 && !dim) {
        paintGel(g, r, col, radius: round, tone: p.tone);
      } else {
        g.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(round)), Paint()..color = dim ? col.withValues(alpha: 0.5) : col);
      }
      x += w + gap;
    }
  }

  @override
  bool shouldRepaint(_ShapePainter o) => o.blocks != blocks || o.dim != dim || o.p != p;
}

/// Carga do plano, semana a semana, em barras.
class PlanLoad extends StatelessWidget {
  final TrainingPlan plan;
  final double height;

  /// Semana em que você está (1..), pintada de laranja.
  final int? now;
  const PlanLoad(this.plan, {super.key, this.height = 44, this.now});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(size: Size(double.infinity, height), painter: _LoadPainter(plan, now, Pal.of(context))),
      );
}

class _LoadPainter extends CustomPainter {
  final TrainingPlan plan;
  final int? now;
  final Pal p;
  _LoadPainter(this.plan, this.now, this.p) : super(repaint: Glass.ready);

  @override
  void paint(Canvas g, Size s) {
    final week = List.filled(plan.weeks, 0.0);
    for (final x in plan.sessions) {
      week[x.week - 1] += x.shape.fold(0.0, (a, b) => a + b.min);
    }
    final top = week.fold(1.0, (a, b) => a > b ? a : b);
    const gap = 5.0;
    final w = (s.width - gap * (week.length - 1)) / week.length;
    for (final (i, v) in week.indexed) {
      final h = s.height * (v / top).clamp(0.12, 1.0);
      final color = now == i + 1 ? PaceColors.go : (now != null && i + 1 < now! ? p.green : p.greenMid);
      paintGel(g, Rect.fromLTWH(i * (w + gap), s.height - h, w, h), color, radius: 5, tone: p.tone);
    }
  }

  @override
  bool shouldRepaint(_LoadPainter o) => o.plan.id != plan.id || o.now != now || o.p != p;
}
