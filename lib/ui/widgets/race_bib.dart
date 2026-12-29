import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';
import '../world/guara_rig.dart';
import '../world/noise.dart';
import '../world/world_scene.dart';
import 'pace_ui.dart';

/// Medidas do número de peito, para a cena saber onde ele começa e termina.
class BibLayout {
  final double width, top, k;
  const BibLayout({required this.width, required this.top, required this.k});

  static const side = 24.0, number = 106.0;
  double get band => 38 * k;
  double get name => 31 * k;
  double get stub => 50 * k;
  double get height => band + 4 + number + name + 14 + stub;
  double get bottom => top + height;
  Rect get rect => Rect.fromLTWH(side, top, width - side * 2, height);

  /// Quanto da cabeça do Guará aparece acima do papel.
  static const peek = 92.0;
}

/// Número de peito: o seu total de corridas, como numa prova.
class RaceBib extends StatelessWidget {
  final BibLayout layout;
  final UserProfile who;
  final int runs;
  final DateTime? since;
  final VoidCallback onTap;
  const RaceBib({super.key, required this.layout, required this.who, required this.runs, required this.since, required this.onTap});

  static String details(UserProfile p) => [
        if (p.age != null) '${p.age} anos',
        if (p.heightCm != null) '${p.heightCm!.round()} cm',
        if (p.weightKg != null) '${p.weightKg!.toStringAsFixed(p.weightKg! % 1 == 0 ? 0 : 1).replaceAll('.', ',')} kg',
        p.level.toLowerCase(),
      ].join(', ');

  @override
  Widget build(BuildContext context) {
    final l = layout, s = since?.toLocal(), greens = Pal.of(context).greens;
    const soft = Color(0xFF51645D);
    return Semantics(
      button: true,
      label: '${who.name}, ${Fmt.integer(runs)} corridas. ${details(who)}. Tocar para editar o perfil.',
      excludeSemantics: true,
      child: SizedBox(
        width: l.width - BibLayout.side * 2,
        height: l.height,
        child: CustomPaint(
          painter: _BibPainter(l, greens.band),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: l.band,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 34),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          s == null ? 'A primeira corrida vem aí' : 'Na rua desde ${Fmt.month(s)} de ${s.year}',
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: greens.onBand),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: BibLayout.number,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            CountUp(value: runs.toDouble(), format: (v) => Fmt.integer(v), style: numStyle(118, color: PaceColors.ink, height: 0.92), ms: 1200),
                            const SizedBox(width: 8),
                            Text(runs == 1 ? 'corrida' : 'corridas', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: soft)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: l.name,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: FittedBox(fit: BoxFit.scaleDown, child: Text(who.name, style: wideStyle(24, color: PaceColors.ink, height: 1.1))),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: l.stub,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(32, 0, 32, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(details(who), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: soft)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Icon(Icons.edit_rounded, size: 21, color: greens.dark),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BibPainter extends CustomPainter {
  final BibLayout l;
  final Color band;
  _BibPainter(this.l, this.band);

  @override
  void paint(Canvas g, Size s) {
    final sheet = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(16));
    var paper = Path()..addRRect(sheet);
    // Furos dos alfinetes: dá para ver a paisagem por eles.
    for (final o in [Offset(18, l.band / 2), Offset(s.width - 18, l.band / 2), Offset(18, s.height - l.stub / 2), Offset(s.width - 18, s.height - l.stub / 2)]) {
      paper = Path.combine(PathOperation.difference, paper, Path()..addOval(Rect.fromCircle(center: o, radius: 5.5)));
    }
    g.drawPath(paper, Paint()..color = Colors.white);
    g.save();
    g.clipPath(paper);
    g.drawRect(Rect.fromLTWH(0, 0, s.width, l.band), Paint()..color = band);
    g.restore();
    // Picote do canhoto.
    final y = s.height - l.stub;
    final dash = Paint()
      ..color = const Color(0xFFB9CAC2)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (var x = 14.0; x < s.width - 12; x += 9) {
      g.drawLine(Offset(x, y), Offset(math.min(x + 4, s.width - 12), y), dash);
    }
  }

  @override
  bool shouldRepaint(_BibPainter o) => o.l.k != l.k || o.l.width != l.width || o.band != band;
}

/// O Guará atrás do número de peito: espia por cima, segura a borda e se
/// esconde quando você toca nele.
class BibHolder extends StatefulWidget {
  final BibLayout layout;
  final double groundY;
  const BibHolder({super.key, required this.layout, required this.groundY});

  @override
  State<BibHolder> createState() => BibHolderState();
}

class BibHolderState extends State<BibHolder> with SingleTickerProviderStateMixin {
  late final AnimationController _duck = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  Offset get _head => Offset(widget.layout.rect.right - 104, widget.layout.top);

  /// Toque na cena; ele se esconde se foi nele.
  void tapAt(Offset at) {
    final r = Rect.fromLTRB(_head.dx - 62, widget.layout.top - BibLayout.peek, _head.dx + 62, widget.layout.top + 4);
    if (!r.contains(at) || _duck.isAnimating || !motionOn(context)) return;
    HapticFeedback.lightImpact();
    _duck.forward(from: 0);
  }

  @override
  void dispose() {
    _duck.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: 'Guará segurando o seu número de peito',
        child: SceneClock(
          builder: (context, sec) => CustomPaint(
            size: Size.infinite,
            painter: _HolderPainter(widget.layout, widget.groundY, _head, Listenable.merge([sec, _duck]), () => sec.value, () => _duck.value),
          ),
        ),
      );
}

class _HolderPainter extends CustomPainter {
  final BibLayout l;
  final double groundY;
  final Offset head;
  final double Function() sec, duck;
  _HolderPainter(this.l, this.groundY, this.head, Listenable tick, this.sec, this.duck) : super(repaint: tick);

  @override
  void paint(Canvas g, Size s) {
    final t = sec(), d = duck();
    // Pernas: só o que sobra embaixo do papel.
    g.save();
    g.clipRect(Rect.fromLTRB(0, l.bottom - 1, s.width, s.height));
    g.translate(head.dx - 14, groundY);
    g.scale(1.25);
    paintGuara(g, const GuaraState());
    g.restore();

    // Cabeça: some atrás do papel e volta.
    final down = d <= 0 ? 0.0 : Curves.easeInCubic.transform((d / 0.16).clamp(0.0, 1.0)) * (1 - Curves.elasticOut.transform(((d - 0.52) / 0.48).clamp(0.0, 1.0)));
    final period = t / 4.1;
    final blink = (period - period.floorToDouble()) > 0.965;
    final flick = smooth(0.62, 0.66, (t / 6.3) % 1.0) * (1 - smooth(0.66, 0.74, (t / 6.3) % 1.0));
    g.save();
    g.clipRect(Rect.fromLTRB(0, 0, s.width, l.top + 1));
    g.translate(head.dx, l.top + 9 + down * 112 + math.sin(t * 1.7) * 0.8);
    g.scale(1.42);
    g.rotate(-0.03 + 0.02 * math.sin(t * 0.9));
    g.translate(-11, -50);
    paintGuaraHead(g, ear: flick * 14, face: d > 0.5 && d < 1 ? GuaraFace.happy : GuaraFace.calm, blink: blink);
    g.restore();
  }

  @override
  bool shouldRepaint(_HolderPainter o) => o.l.top != l.top || o.l.width != l.width || o.l.k != l.k || o.groundY != groundY;
}

/// Patas por cima da borda do papel (vão na frente do número de peito).
class BibPaws extends StatelessWidget {
  final BibLayout layout;
  const BibPaws({super.key, required this.layout});

  @override
  Widget build(BuildContext context) => IgnorePointer(child: CustomPaint(size: Size(layout.width, layout.height), painter: _PawPainter(layout)));
}

class _PawPainter extends CustomPainter {
  final BibLayout l;
  _PawPainter(this.l);

  @override
  void paint(Canvas g, Size s) {
    final cx = l.rect.right - 104;
    for (final d in const [-1.0, 1.0]) {
      final x = cx + d * 66;
      final paw = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, -3), width: 32, height: 25), const Radius.circular(11));
      g.drawRRect(paw, Paint()..color = const Color(0xFF1F1A17));
      final line = Paint()
        ..color = const Color(0xFF4A3E37)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round;
      for (final k in const [-1, 1]) {
        g.drawLine(Offset(x + k * 5.4, 0), Offset(x + k * 5.4, 6), line);
      }
    }
  }

  @override
  bool shouldRepaint(_PawPainter o) => o.l.width != l.width;
}
