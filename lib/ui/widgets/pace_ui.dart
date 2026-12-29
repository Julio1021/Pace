import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../glass/glass.dart';
import '../glass/pieces.dart';

export '../glass/glass.dart';
export '../glass/pieces.dart';

/// Animações ligadas? (respeita "remover animações" da acessibilidade).
bool motionOn(BuildContext context) => !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);

/// Tema da noite: tela ao vivo, maquete do percurso, painéis sobre o céu. Vai no mesmo
/// verde da tela em volta.
ThemeData nightTheme(BuildContext context) {
  final g = Pal.of(context).greens;
  return _nights[g] ??= buildTheme(GlassTone.night, g);
}

final _nights = <Greens, ThemeData>{};

/// Cartão: uma lâmina de vidro claro, grossa, que flutua sobre a folha.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;

  /// Solto sobre a paisagem (avisos do Correr): deixa ver mais do que há atrás.
  final bool onScene;

  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.radius = Radii.panel,
    this.onScene = false,
  });

  @override
  Widget build(BuildContext context) => GlassPiece(
        spec: GlassSpec(onScene ? GlassKind.float : GlassKind.pane, radius: radius, tone: Pal.of(context).tone),
        padding: padding,
        onTap: onTap,
        child: child,
      );
}

/// Lâmina de vidro escuro (placar), com o tema da noite dentro.
class Slab extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;

  const Slab({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.radius = Radii.panel,
  });

  @override
  Widget build(BuildContext context) => Theme(
        data: nightTheme(context),
        child: GlassPiece(
          spec: GlassSpec(GlassKind.pane, radius: radius, tone: GlassTone.smoked),
          padding: padding,
          onTap: onTap,
          child: DefaultTextStyle.merge(style: const TextStyle(color: Color(0xFFF2FAF6)), child: child),
        ),
      );
}

/// Opção de um [LaneSwitch].
typedef LaneOption<T> = ({T value, String label, IconData? icon});

/// Seletor de opções: a cápsula corre até a que foi tocada.
class LaneSwitch<T> extends StatelessWidget {
  final List<LaneOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// Só o ícone (o rótulo vira dica para o leitor de tela).
  final bool iconsOnly;
  final double height;

  /// Solto sobre a cena, o trilho é uma lâmina de vidro (no resto, um rebaixo).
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
    // No translúcido a escolhida é uma lâmina mais clara, como no fosco.
    final gem = onScene || (p.dark && !p.clear);
    final on = gem ? PaceColors.onVivid : p.ink;
    final off = p.onFloat;
    final i = math.max(0, options.indexWhere((o) => o.value == value));
    final n = options.length;
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    final h = iconsOnly ? height : height * k.clamp(1.0, 1.5);
    final pad = gem ? const EdgeInsets.fromLTRB(4, 4, 4, 6) : const EdgeInsets.fromLTRB(4, 3.5, 4, 5.5);
    final body = Padding(
      padding: pad,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedAlign(
            alignment: Alignment(n == 1 ? 0 : -1 + 2 * i / (n - 1), 0),
            duration: motionOn(context) ? const Duration(milliseconds: 260) : Duration.zero,
            curve: Curves.easeOutCubic,
            child: FractionallySizedBox(
              widthFactor: 1 / n,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: GlassDeco(gem ? GlassSpec.gem(p.chosen, thick: 2.5, power: 0.7, tone: p.tone) : GlassSpec.blade(tone: p.tone, power: p.clear ? 1.9 : 1)),
              ),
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
    if (onScene && (!p.dark || p.clear)) {
      return SizedBox(
        height: h,
        child: Stack(
          clipBehavior: Clip.none,
          children: [Positioned.fill(child: GlassLayer(GlassSpec(GlassKind.float, radius: h / 2, thick: 3, bevel: 5, tone: p.tone))), body],
        ),
      );
    }
    return Container(height: h, decoration: GlassDeco(GlassSpec.well(tone: p.tone)), child: body);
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

/// Fileira de números, separados por fios.
class FigureRow extends StatelessWidget {
  final List<Widget> children;
  final double gap;
  const FigureRow({super.key, required this.children, this.gap = 14});

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) ...[
              SizedBox(width: gap * 0.7),
              if (c is SizedBox) const SizedBox(width: 2) else const Padding(padding: EdgeInsets.symmetric(vertical: 3), child: Groove(upright: true)),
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
          if (k > 0) const Groove(height: 30),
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

/// Barra de progresso: um tubo cavado no vidro com gel colorido dentro.
class LaneBar extends StatelessWidget {
  final double progress; // 0..1
  final double height;
  final Color? color;

  /// Marca de "onde deveria estar hoje" (0..1).
  final double? pacer;

  /// Enche ao aparecer (desligue quando o próprio valor já é animado).
  final bool animate;
  const LaneBar({super.key, required this.progress, this.height = 14, this.color, this.pacer, this.animate = true});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final v = progress.clamp(0.0, 1.0);
    Widget bar(double v) => CustomPaint(
          size: Size.fromHeight(height),
          painter: _LaneBarPainter(v, color ?? p.green, pacer, p),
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
  final Color color;
  final double? pacer;
  final Pal p;
  _LaneBarPainter(this.v, this.color, this.pacer, this.p) : super(repaint: Glass.ready);

  @override
  void paint(Canvas g, Size s) {
    Glass.paint(g, s, GlassSpec.well(tone: p.tone));
    if (v > 0) {
      final gap = s.height >= 10 ? 1.5 : 1.0, h = s.height - gap * 2;
      paintGel(g, Rect.fromLTWH(gap, gap, math.max(h, (s.width - gap * 2) * v), h), color, radius: h / 2, tone: p.tone);
    }
    final k = pacer;
    if (k != null && k > 0 && k < 1) {
      final mark = Rect.fromCenter(center: Offset(s.width * k, s.height / 2), width: 4, height: s.height + 9);
      g.drawRRect(RRect.fromRectAndRadius(mark.inflate(1), const Radius.circular(3)), Paint()..color = p.dark ? const Color(0x66000000) : const Color(0xCCFFFFFF));
      g.drawRRect(RRect.fromRectAndRadius(mark, const Radius.circular(2)), Paint()..color = p.ink);
    }
  }

  @override
  bool shouldRepaint(_LaneBarPainter o) => o.v != v || o.color != color || o.pacer != pacer || o.p != p;
}

/// Trabalhando, sem saber quanto falta: o gel vai e volta na canaleta.
class LaneBusy extends StatefulWidget {
  final double height;
  const LaneBusy({super.key, this.height = 8});

  @override
  State<LaneBusy> createState() => _LaneBusyState();
}

class _LaneBusyState extends State<LaneBusy> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motionOn(context)) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c
        ..stop()
        ..value = 0.5;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Em andamento',
        child: CustomPaint(size: Size.fromHeight(widget.height), painter: _LaneBusyPainter(_c, Pal.of(context))),
      );
}

class _LaneBusyPainter extends CustomPainter {
  final Animation<double> at;
  final Pal p;
  _LaneBusyPainter(this.at, this.p) : super(repaint: Listenable.merge([Glass.ready, at]));

  @override
  void paint(Canvas g, Size s) {
    Glass.paint(g, s, GlassSpec.well(tone: p.tone));
    final gap = s.height >= 10 ? 1.5 : 1.0, h = s.height - gap * 2, w = math.max(h, s.width * 0.34);
    final x = gap + (s.width - gap * 2 - w) * Curves.easeInOut.transform(at.value);
    paintGel(g, Rect.fromLTWH(x, gap, w, h), p.green, radius: h / 2, tone: p.tone);
  }

  @override
  bool shouldRepaint(_LaneBusyPainter o) => o.at != at || o.p != p;
}

/// Barra de gráfico ou de progresso: gel colorido, com volume e sem grossura.
void paintGel(Canvas g, Rect r, Color color, {double radius = Radii.small, GlassTone tone = GlassTone.day}) {
  g.save();
  g.translate(r.left, r.top);
  Glass.paint(g, r.size, GlassSpec.gem(color, radius: radius, thick: 0, power: 0.35, tone: tone));
  g.restore();
}

/// Altura que [text] ocupa em [width], para a paisagem saber onde o texto acaba.
double textHeight(String text, TextStyle style, double width, TextScaler scaler) {
  final t = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr, textScaler: scaler)..layout(maxWidth: math.max(0, width));
  final h = t.height;
  t.dispose();
  return h;
}

/// Quebra um título que não cabe numa linha em duas de tamanho parecido, para
/// nunca sobrar uma palavra sozinha. Se nem em duas couber, o texto quebra livre.
String balanceLines(String text, TextStyle style, double maxWidth, TextScaler scaler) {
  final words = text.split(' ');
  if (words.length < 3) return text;
  double wide(String s) {
    final t = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr, textScaler: scaler, maxLines: 1)..layout();
    final w = t.width;
    t.dispose();
    return w;
  }

  if (wide(text) <= maxWidth) return text;
  var best = text;
  var least = double.infinity;
  for (var i = 1; i < words.length; i++) {
    final a = words.take(i).join(' '), b = words.skip(i).join(' ');
    final w = math.max(wide(a), wide(b));
    if (w <= maxWidth && w < least) {
      least = w;
      best = '$a\n$b';
    }
  }
  return best;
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
    final levels = [p.faint, p.greenMid, p.greenStep, p.green];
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
