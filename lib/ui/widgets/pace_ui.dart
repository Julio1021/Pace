import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';

/// Animações ligadas? (respeita "remover animações" da acessibilidade).
bool motionOn(BuildContext context) => !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);

/// Tema da noite: tela ao vivo, maquete do percurso, painéis sobre o céu.
final ThemeData nightTheme = buildTheme(Brightness.dark);

/// Peça clara de papel. Sem sombra nem borda: o branco sobre o papel basta.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final double radius;

  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.color,
    this.radius = Radii.panel,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: color ?? Pal.of(context).card,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? Padding(padding: padding, child: child) : InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      );
}

/// Peça escura (placar), com o tema da noite dentro.
class Slab extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;
  final Color color;

  const Slab({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.radius = Radii.panel,
    this.color = PaceColors.cardDark,
  });

  @override
  Widget build(BuildContext context) => Theme(
        data: nightTheme,
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(radius),
          clipBehavior: Clip.antiAlias,
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: Color(0xFFF2FAF6)),
            child: onTap == null ? Padding(padding: padding, child: child) : InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
          ),
        ),
      );
}

/// Folha de papel que sobe por cima da cena, com o topo arredondado.
class PaperSheet extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const PaperSheet({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(20, 24, 20, 0)});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Pal.of(context).bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
        ),
        child: Padding(padding: padding, child: child),
      );
}

/// Opção de um [LaneSwitch].
typedef LaneOption<T> = ({T value, String label, IconData? icon});

/// Seletor em forma de pista: a cápsula corre até a opção tocada.
class LaneSwitch<T> extends StatelessWidget {
  final List<LaneOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// Só o ícone (o rótulo vira dica para o leitor de tela).
  final bool iconsOnly;
  final double height;

  /// Sobre a cena, o trilho é escuro e translúcido.
  final bool onScene;

  const LaneSwitch({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.iconsOnly = false,
    this.height = 48,
    this.onScene = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final rail = onScene ? const Color(0x8007211A) : p.faint;
    final pill = onScene ? Colors.white : (p.dark ? PaceColors.mintBright : Colors.white);
    final on = onScene ? PaceColors.mintDark : (p.dark ? PaceColors.bgDark : p.ink);
    final off = onScene ? Colors.white : p.muted;
    final i = math.max(0, options.indexWhere((o) => o.value == value));
    final n = options.length;
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    final h = iconsOnly ? height : height * k.clamp(1.0, 1.5);
    return Container(
      height: h,
      decoration: BoxDecoration(color: rail, borderRadius: BorderRadius.circular(h / 2)),
      padding: const EdgeInsets.all(4),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment: Alignment(n == 1 ? 0 : -1 + 2 * i / (n - 1), 0),
            duration: motionOn(context) ? const Duration(milliseconds: 260) : Duration.zero,
            curve: Curves.easeOutCubic,
            child: FractionallySizedBox(
              widthFactor: 1 / n,
              heightFactor: 1,
              child: DecoratedBox(decoration: BoxDecoration(color: pill, borderRadius: BorderRadius.circular(h / 2))),
            ),
          ),
          Row(
            children: [
              for (final (j, o) in options.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: j == i,
                    label: iconsOnly ? o.label : null,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (j == i) return;
                        HapticFeedback.selectionClick();
                        onChanged(o.value);
                      },
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (o.icon != null) Icon(o.icon, size: iconsOnly ? 22 : 18, color: j == i ? on : off),
                                if (o.icon != null && !iconsOnly) const SizedBox(width: 6),
                                if (!iconsOnly)
                                  Text(
                                    o.label,
                                    maxLines: 1,
                                    style: TextStyle(fontSize: 14.5, height: 1.1, fontWeight: j == i ? FontWeight.w700 : FontWeight.w600, color: j == i ? on : off),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Número de placar em que letras e unidades ("5 h 04 min") saem menores que
/// os algarismos.
TextSpan numSpan(String v, double size, {required Color color, double unit = 0.5, FontWeight weight = FontWeight.w700, double height = 1.05}) => TextSpan(
      children: [
        for (final m in RegExp(r'[0-9.,:–+−%]+|[^0-9.,:–+−%]+').allMatches(v))
          m[0]!.contains(RegExp(r'[0-9–]'))
              ? TextSpan(text: m[0], style: numStyle(size, color: color, weight: weight, height: height))
              : TextSpan(
                  text: m[0],
                  style: TextStyle(fontFamily: kTextFont, fontSize: size * unit, fontWeight: FontWeight.w600, color: color, height: 1),
                ),
      ],
    );

/// Número de placar com o nome embaixo.
class Figure extends StatelessWidget {
  final String value;
  final String label;
  final double size;
  final Color? color;
  final CrossAxisAlignment align;

  const Figure({super.key, required this.value, required this.label, this.size = 34, this.color, this.align = CrossAxisAlignment.start});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          // Altura fixa: os nomes ficam alinhados mesmo se um número encolher.
          height: size * 1.06 * MediaQuery.textScalerOf(context).scale(10) / 10,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: switch (align) {
              CrossAxisAlignment.center => Alignment.center,
              CrossAxisAlignment.end => Alignment.centerRight,
              _ => Alignment.centerLeft,
            },
            child: Text.rich(numSpan(value, size, color: color ?? p.ink), maxLines: 1),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: align == CrossAxisAlignment.center ? TextAlign.center : TextAlign.start,
          style: TextStyle(fontSize: 13, height: 1.25, color: p.muted, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}

/// Fileira de números, separados por fios como as raias da pista.
class FigureRow extends StatelessWidget {
  final List<Widget> children;
  final double gap;
  const FigureRow({super.key, required this.children, this.gap = 14});

  @override
  Widget build(BuildContext context) {
    final line = Pal.of(context).border;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) ...[
              SizedBox(width: gap * 0.7),
              Container(width: 1.4, margin: const EdgeInsets.symmetric(vertical: 3), color: c is SizedBox ? Colors.transparent : line),
              SizedBox(width: gap),
            ],
            Expanded(child: c),
          ],
        ],
      ),
    );
  }
}

/// Grade de números com um fio entre as linhas: três colunas (ou duas,
/// quando são quatro números) e nenhuma linha com um número sozinho.
class FigureGrid extends StatelessWidget {
  final List<Widget> children;
  const FigureGrid({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final n = children.length;
    final cols = n == 4 || n <= 2 ? 2 : 3;
    final rows = <List<Widget>>[];
    var i = 0;
    while (i < n) {
      final left = n - i;
      final take = cols == 3 && left == 4 ? 2 : math.min(cols, left);
      rows.add([for (var k = 0; k < cols; k++) k < take ? children[i + k] : const SizedBox()]);
      i += take;
    }
    return Column(
      children: [
        for (final (k, r) in rows.indexed) ...[
          if (k > 0) const Divider(height: 30),
          FigureRow(children: r),
        ],
      ],
    );
  }
}

/// Número que "rola" até o valor final.
class CountUp extends StatelessWidget {
  final double value;
  final String Function(double) format;
  final TextStyle style;
  final int ms;

  const CountUp({super.key, required this.value, required this.format, required this.style, this.ms = 1100});

  @override
  Widget build(BuildContext context) {
    if (!motionOn(context)) return Text(format(value), style: style, maxLines: 1);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(format(v), style: style, maxLines: 1),
    );
  }
}

/// Barra de progresso em forma de raia.
class LaneBar extends StatelessWidget {
  final double progress; // 0..1
  final double height;
  final Color? color;
  final Color? track;

  /// Marca de "onde deveria estar hoje" (0..1).
  final double? pacer;

  /// Enche ao aparecer (desligue quando o próprio valor já é animado).
  final bool animate;
  const LaneBar({super.key, required this.progress, this.height = 14, this.color, this.track, this.pacer, this.animate = true});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final v = progress.clamp(0.0, 1.0);
    Widget bar(double v) => CustomPaint(
          size: Size.fromHeight(height),
          painter: _LaneBarPainter(v, color ?? p.mint, track ?? p.faint, pacer, p.ink),
        );
    if (!animate || !motionOn(context)) return bar(v);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: v),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, x, _) => bar(x),
    );
  }
}

class _LaneBarPainter extends CustomPainter {
  final double v;
  final Color color, track, ink;
  final double? pacer;
  _LaneBarPainter(this.v, this.color, this.track, this.pacer, this.ink);

  @override
  void paint(Canvas g, Size s) {
    final r = Radius.circular(s.height / 2);
    final all = RRect.fromRectAndRadius(Offset.zero & s, r);
    g.drawRRect(all, Paint()..color = track);
    if (v > 0) {
      g.save();
      g.clipRRect(all);
      g.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, math.max(s.height, s.width * v), s.height), r), Paint()..color = color);
      g.restore();
    }
    final k = pacer;
    if (k != null && k > 0 && k < 1) {
      g.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(s.width * k, s.height / 2), width: 3, height: s.height + 8), const Radius.circular(1.5)),
        Paint()..color = ink,
      );
    }
  }

  @override
  bool shouldRepaint(_LaneBarPainter o) => o.v != v || o.color != color || o.track != track || o.pacer != pacer || o.ink != ink;
}

/// Anel de progresso.
class ProgressRing extends StatelessWidget {
  final double progress; // 0..1
  final double size;
  final double stroke;
  final Color color;
  final Color track;
  final Widget? center;

  const ProgressRing({
    super.key,
    required this.progress,
    required this.color,
    required this.track,
    this.size = 128,
    this.stroke = 14,
    this.center,
  });

  @override
  Widget build(BuildContext context) {
    final target = progress.clamp(0.0, 1.0);
    Widget ring(double v) => CustomPaint(
          size: Size.square(size),
          painter: _RingPainter(v, color, track, stroke),
          child: SizedBox.square(dimension: size, child: Center(child: center)),
        );
    if (!motionOn(context)) return ring(target);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: const Duration(milliseconds: 1300),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => ring(v),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double v;
  final Color color;
  final Color track;
  final double stroke;
  _RingPainter(this.v, this.color, this.track, this.stroke);

  @override
  void paint(Canvas canvas, Size size) {
    final r = (size.shortestSide - stroke) / 2;
    final c = size.center(Offset.zero);
    final base = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(c, r, base);
    if (v <= 0) return;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * v, false, p);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.color != color || o.track != track;
}

/// Selo arredondado (pílula).
class Pill extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  final IconData? icon;
  const Pill({super.key, required this.text, required this.bg, required this.fg, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 5)],
          Flexible(
            child: Text(text,
                maxLines: 2, style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w600, color: fg)),
          ),
        ],
      ),
    );
  }
}

/// Título de tela, com uma linha de apoio embaixo e ações à direita.
class ScreenTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Color? color;
  final double size;
  const ScreenTitle(this.title, {super.key, this.subtitle, this.trailing, this.color, this.size = 27});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: wideStyle(size, color: color ?? p.ink)),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(subtitle!, style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w500, color: color ?? p.muted)),
                ),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Ajusta um trajeto (lat/lon) ao tamanho dado, mantendo a proporção.
Path? fitRoutePath(List<List<double>> pts, Size size, {double pad = 16}) {
  if (pts.length < 2) return null;
  var minLat = pts.first[0], maxLat = pts.first[0], minLon = pts.first[1], maxLon = pts.first[1];
  for (final p in pts) {
    minLat = math.min(minLat, p[0]);
    maxLat = math.max(maxLat, p[0]);
    minLon = math.min(minLon, p[1]);
    maxLon = math.max(maxLon, p[1]);
  }
  final k = math.cos((minLat + maxLat) / 2 * math.pi / 180);
  final w = math.max((maxLon - minLon) * k, 1e-6);
  final h = math.max(maxLat - minLat, 1e-6);
  final scale = math.min((size.width - 2 * pad) / w, (size.height - 2 * pad) / h);
  final ox = (size.width - w * scale) / 2;
  final oy = (size.height - h * scale) / 2;
  Offset map(List<double> p) => Offset(ox + (p[1] - minLon) * k * scale, oy + (maxLat - p[0]) * scale);
  final first = map(pts.first);
  final path = Path()..moveTo(first.dx, first.dy);
  for (final p in pts.skip(1)) {
    final o = map(p);
    path.lineTo(o.dx, o.dy);
  }
  return path;
}

/// "Mosaico do ano": um quadradinho por dia; quanto mais km, mais forte o verde.
class YearMosaic extends StatelessWidget {
  /// km por dia (dia local → km), cobrindo [weeks] semanas até hoje.
  final Map<DateTime, double> kmByDay;
  final int weeks;
  final DateTime today;

  const YearMosaic({super.key, required this.kmByDay, required this.today, this.weeks = 26});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final levels = [p.faint, p.mintMid, p.dark ? const Color(0xFF2BAE82) : const Color(0xFF5ED0A5), p.mint];
    final t = DateTime(today.year, today.month, today.day);
    final lastMonday = t.subtract(Duration(days: t.weekday - 1));
    final first = lastMonday.subtract(Duration(days: 7 * (weeks - 1)));
    int lvl(double km) => km <= 0 ? 0 : (km < 5 ? 1 : (km < 10 ? 2 : 3));
    return LayoutBuilder(builder: (context, c) {
      const gap = 3.0;
      final cell = (c.maxWidth - gap * (weeks - 1)) / weeks;
      return SizedBox(
        height: cell * 7 + gap * 6,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var w = 0; w < weeks; w++) ...[
              if (w > 0) const SizedBox(width: gap),
              Column(
                children: [
                  for (var d = 0; d < 7; d++) ...[
                    if (d > 0) const SizedBox(height: gap),
                    Builder(builder: (_) {
                      final day = DateTime(first.year, first.month, first.day + w * 7 + d);
                      final future = day.isAfter(t);
                      final km = kmByDay[day] ?? 0;
                      return Container(
                        width: cell,
                        height: cell,
                        decoration: BoxDecoration(
                          color: future ? Colors.transparent : levels[lvl(km)],
                          borderRadius: BorderRadius.circular(cell * 0.28),
                          border: day == t ? Border.all(color: p.ink.withValues(alpha: 0.5), width: 1.2) : null,
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ],
          ],
        ),
      );
    });
  }
}

// ---------------------------------------------------------------------------
// Peças antigas, em uso só até cada tela ser refeita.
// ---------------------------------------------------------------------------

class Appear extends StatelessWidget {
  final Widget child;
  final int delayMs;
  const Appear({super.key, required this.child, this.delayMs = 0});

  @override
  Widget build(BuildContext context) => child;
}

ThemeData get glassTheme => nightTheme;

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;
  final bool blur;
  final double tint;
  const GlassCard({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.onTap, this.radius = 24, this.blur = true, this.tint = 1});

  @override
  Widget build(BuildContext context) => Slab(padding: padding, onTap: onTap, radius: radius, child: child);
}

class MeshBackground extends StatelessWidget {
  final double height;
  const MeshBackground({super.key, this.height = 720});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
