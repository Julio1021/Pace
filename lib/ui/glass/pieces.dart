import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../widgets/pace_ui.dart';
import 'backdrop.dart';

/// Sombra sobre a tela de trás quando uma folha ou janela abre.
const glassBarrier = Color(0x5207140F);

// ---------------------------------------------------------------------------
// Botões
// ---------------------------------------------------------------------------

/// Ação principal: uma peça cheia de vidro colorido, que afunda no toque.
class GemButton extends FilledButton {
  /// O botão não corta o próprio fundo, senão a grossura e a sombra somem.
  const GemButton({super.key, required super.onPressed, super.style, required Widget super.child}) : super(clipBehavior: Clip.none);
}

/// Ação de apoio: uma lâmina clara.
class BladeButton extends OutlinedButton {
  const BladeButton({super.key, required super.onPressed, super.style, required Widget super.child}) : super(clipBehavior: Clip.none);
}

/// O laranja do Guará, só no que é correr.
final goStyle = gemStyle(PaceColors.go);

/// Apagar e outras ações sem volta.
final dangerStyle = gemStyle(const Color(0xFFD03A30), ink: Colors.white);

ButtonStyle gemStyle(Color color, {Color ink = PaceColors.onVivid}) => ButtonStyle(
      foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? null : ink),
      backgroundBuilder: gemBack(color),
    );

/// Fundos dos botões do tema.
ButtonLayerBuilder gemBack(Color color, {bool night = false}) => (context, states, child) => _ButtonBack(states: states, color: color, night: night, child: child);
ButtonLayerBuilder bladeBack({bool night = false}) => (context, states, child) => _ButtonBack(states: states, night: night, child: child);

class _ButtonBack extends StatelessWidget {
  final Set<WidgetState> states;

  /// Cor da peça cheia; null = lâmina clara.
  final Color? color;
  final bool night;
  final Widget? child;
  const _ButtonBack({required this.states, this.color, required this.night, this.child});

  @override
  Widget build(BuildContext context) {
    if (states.contains(WidgetState.disabled)) return DecoratedBox(decoration: GlassDeco(GlassSpec.well(night: night)), child: child);
    final down = states.contains(WidgetState.pressed), focus = states.contains(WidgetState.focused);
    final c = color, spec = c == null ? GlassSpec.blade(thick: 3, night: night) : GlassSpec.gem(c, thick: 3.5, night: night);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: down ? 1 : 0),
      duration: Duration(milliseconds: motionOn(context) ? (down ? 80 : 260) : 0),
      curve: down ? Curves.easeOut : Curves.easeOutBack,
      child: child,
      builder: (context, v, child) {
        final by = spec.thick * 0.8 * v;
        return Transform.translate(
          offset: Offset(0, by),
          child: DecoratedBox(
            decoration: GlassDeco(spec.press(by)),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: ShapeDecoration(shape: StadiumBorder(side: focus ? BorderSide(color: night ? Colors.white : PaceColors.ink, width: 2) : BorderSide.none)),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Peça pequena que se toca: opção em cápsula, botão redondo.
class GlassTap extends StatelessWidget {
  final GlassSpec spec;
  final VoidCallback? onTap;
  final Widget child;
  const GlassTap({super.key, required this.spec, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) => Press(
        builder: (context, v, touch) {
          final by = spec.thick * 0.8 * v;
          return Transform.translate(
            offset: Offset(0, by),
            child: DecoratedBox(
              decoration: GlassDeco(v == 0 ? spec : spec.press(by)),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(borderRadius: BorderRadius.circular(spec.radius), onTap: onTap, onHighlightChanged: touch, child: child),
              ),
            ),
          );
        },
      );
}

/// Botão redondo de vidro com um ícone (− e +, setas). Apagado, vira um rebaixo.
class RoundGlass extends StatelessWidget {
  final IconData icon;
  final double size;
  final bool on, down;
  const RoundGlass(this.icon, {super.key, this.size = 48, this.on = true, this.down = false});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final spec = GlassSpec.blade(thick: 3, night: p.dark), by = down ? 2.4 : 0.0;
    return Transform.translate(
      offset: Offset(0, by),
      child: DecoratedBox(
        decoration: GlassDeco(on ? spec.press(by) : GlassSpec.well(night: p.dark)),
        child: SizedBox.square(dimension: size, child: Icon(icon, size: size * 0.48, color: on ? p.mintText : p.muted.withValues(alpha: 0.5))),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Ligar e desligar
// ---------------------------------------------------------------------------

/// Chave: um rebaixo que enche de menta, com uma bolha de vidro que corre nele.
class GlassSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  const GlassSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context), on = onChanged;
    return Semantics(
      toggled: value,
      enabled: on != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: on == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                on(!value);
              },
        child: Opacity(
          opacity: on == null ? 0.45 : 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: value ? 1 : 0),
              duration: Duration(milliseconds: motionOn(context) ? 260 : 0),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => CustomPaint(size: const Size(54, 32), painter: _SwitchPainter(v, p.dark)),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchPainter extends CustomPainter {
  final double v;
  final bool night;
  _SwitchPainter(this.v, this.night) : super(repaint: Glass.ready);

  @override
  void paint(Canvas g, Size s) {
    // O gel enche o rebaixo todo; a sombra da beirada cai por cima dele.
    if (v > 0) {
      g.save();
      g.clipRRect(RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(s.height / 2)));
      Glass.paint(g, s, GlassSpec.gem(night ? PaceColors.mintBright : const Color(0xFF14C790), thick: 0, power: 0, cover: v, night: night));
      g.restore();
    }
    Glass.paint(g, s, GlassSpec.well(night: night, tint: const Color(0xFF51645D).withValues(alpha: 0.2 * (1 - v))));
    const d = 25.0;
    g.save();
    g.translate(3.5 + (s.width - 7 - d) * v, (s.height - d) / 2 - 1);
    Glass.paint(g, const Size.square(d), const GlassSpec.blade(thick: 2));
    g.restore();
  }

  @override
  bool shouldRepaint(_SwitchPainter o) => o.v != v || o.night != night;
}

// ---------------------------------------------------------------------------
// Ícones
// ---------------------------------------------------------------------------

/// As cores que florescem na trilha, para as pedras de vidro dos menus.
class Bloom {
  static const leaf = Color(0xFF12B07F);
  static const lake = Color(0xFF12A3B8);
  static const hydrangea = Color(0xFF4C7FEA);
  static const jacaranda = Color(0xFF8161E3);
  static const pinkIpe = Color(0xFFE45A9C);
  static const goldIpe = Color(0xFFEFA616);
  static const guara = Color(0xFFF9741C);
}

/// Pedra de vidro colorida com um ícone, à esquerda das linhas de menu.
class GemIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final bool round;
  const GemIcon(this.icon, this.color, {super.key, this.size = 38, this.round = false});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: DecoratedBox(
          decoration: GlassDeco(GlassSpec.gem(color, radius: size * (round ? 0.5 : 0.32), thick: size < 32 ? 2 : 2.5, power: 0.8, night: Pal.of(context).dark)),
          child: SizedBox.square(
            dimension: size,
            child: Icon(icon, size: size * (round ? 0.66 : 0.56), color: Colors.white, shadows: [Shadow(color: Color.lerp(color, Colors.black, 0.45)!.withValues(alpha: 0.55), offset: const Offset(0, 1), blurRadius: 2)]),
          ),
        ),
      );
}

/// Opção de uma lista: um encaixe no vidro, e a pedra de menta na escolhida.
class CheckGem extends StatelessWidget {
  final bool on;
  final double size;

  /// Cor do encaixe vazio (o próximo treino do plano fica laranja).
  final Color? hint;
  const CheckGem({super.key, this.on = true, this.size = 26, this.hint});

  @override
  Widget build(BuildContext context) {
    final night = Pal.of(context).dark, c = hint;
    return DecoratedBox(
      decoration: GlassDeco(on ? GlassSpec.gem(PaceColors.vivid, thick: 2, power: 0.7, night: night) : GlassSpec.well(night: night, tint: c?.withValues(alpha: 0.18))),
      child: SizedBox.square(
        dimension: size,
        child: on
            ? Icon(Icons.check_rounded, size: size * 0.72, color: PaceColors.onVivid)
            : c == null
                ? null
                : DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c, width: 2))),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Gráficos feitos de peças soltas
// ---------------------------------------------------------------------------

/// Barra ou bolinha de gel colorido. Sem [color], o lugar vazio dela.
class Gel extends StatelessWidget {
  final Color? color;
  final double radius;
  final Widget? child;
  const Gel({super.key, required this.color, this.radius = Radii.small, this.child});

  @override
  Widget build(BuildContext context) {
    final night = Pal.of(context).dark, c = color;
    return DecoratedBox(
      decoration: GlassDeco(c == null ? GlassSpec.well(radius: radius, night: night) : GlassSpec.gem(c, radius: radius, thick: 0, power: 0.35, night: night)),
      child: child ?? const SizedBox.expand(),
    );
  }
}

// ---------------------------------------------------------------------------
// Riscos
// ---------------------------------------------------------------------------

/// Fio entre linhas: um risco no vidro, com sombra de um lado e luz do outro.
class Groove extends StatelessWidget {
  final double height, indent;
  final bool upright;
  const Groove({super.key, this.height = 2, this.indent = 0, this.upright = false});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final paint = CustomPaint(painter: _GroovePainter(p.dark, upright, 1 / MediaQuery.devicePixelRatioOf(context)));
    return upright ? SizedBox(width: height, child: paint) : Padding(padding: EdgeInsets.symmetric(horizontal: indent), child: SizedBox(height: height, width: double.infinity, child: paint));
  }
}

class _GroovePainter extends CustomPainter {
  final bool night, upright;
  final double px;
  _GroovePainter(this.night, this.upright, this.px);

  @override
  void paint(Canvas g, Size s) {
    final w = px * 1.5;
    void line(double at, Color c) {
      final m = (upright ? s.width : s.height) / 2 + at;
      g.drawRect(upright ? Rect.fromLTWH(m - w / 2, 0, w, s.height) : Rect.fromLTWH(0, m - w / 2, s.width, w), Paint()..color = c);
    }

    line(-w / 2, night ? const Color(0x4D000000) : const Color(0x240B3A2C));
    line(w / 2, night ? const Color(0x1FFFFFFF) : const Color(0xB3FFFFFF));
  }

  @override
  bool shouldRepaint(_GroovePainter o) => o.night != night || o.upright != upright || o.px != px;
}

// ---------------------------------------------------------------------------
// Janelas
// ---------------------------------------------------------------------------

/// Abre uma janela de vidro no meio da tela.
Future<T?> showGlass<T>({required BuildContext context, required WidgetBuilder builder, bool barrierDismissible = true}) =>
    showDialog<T>(context: context, barrierDismissible: barrierDismissible, barrierColor: glassBarrier, builder: builder);

/// Janela: título, texto e as ações embaixo.
class GlassDialog extends StatelessWidget {
  final Widget? icon, title, content;
  final List<Widget> actions;
  const GlassDialog({super.key, this.icon, this.title, this.content, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context), t = Theme.of(context).dialogTheme;
    final icon = this.icon, title = this.title, content = this.content;
    final side = icon == null ? CrossAxisAlignment.start : CrossAxisAlignment.center;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 26, vertical: 24),
      child: BackdropScope(
        backdrop: Backdrop.front,
        over: true,
        rest: Alignment.center,
        child: GlassPiece(
          spec: GlassSpec(GlassKind.pane, radius: Radii.sheet, thick: 5, bevel: 8, power: 1.5, night: p.dark),
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: side,
            children: [
              if (icon != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: icon),
              if (title != null)
                Semantics(
                  namesRoute: true,
                  container: true,
                  child: DefaultTextStyle(style: t.titleTextStyle!, textAlign: icon == null ? TextAlign.start : TextAlign.center, child: title),
                ),
              if (content != null)
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 12, bottom: 4),
                    child: DefaultTextStyle(style: t.contentTextStyle!, textAlign: icon == null ? TextAlign.start : TextAlign.center, child: content),
                  ),
                ),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 4),
                  child: SizedBox(
                    width: double.infinity,
                    child: OverflowBar(alignment: MainAxisAlignment.end, overflowAlignment: OverflowBarAlignment.end, spacing: 6, overflowSpacing: 6, children: actions),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Some com o que passa das bordas de uma lista dentro de uma folha, em vez de
/// cortar os cartões ao meio.
class FadeEdges extends StatefulWidget {
  final Widget child;
  const FadeEdges({super.key, required this.child});

  @override
  State<FadeEdges> createState() => _FadeEdgesState();
}

class _FadeEdgesState extends State<FadeEdges> {
  bool _above = false, _below = false;

  void _read(ScrollMetrics m) {
    if (m.axis != Axis.vertical) return;
    final a = m.extentBefore > 1, b = m.extentAfter > 1;
    if (a == _above && b == _below) return;
    // O aviso pode chegar no meio da montagem da tela.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
          _above = a;
          _below = b;
        });
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          if (n.depth == 0) _read(n.metrics);
          return false;
        },
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) {
            if (n.depth == 0) _read(n.metrics);
            return false;
          },
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              widget.child,
              Positioned(top: 0, left: 0, right: 0, child: GlassMist(solid: 0, fade: 14, on: _above)),
              Positioned(bottom: 0, left: 0, right: 0, child: GlassMist(solid: 2, fade: 16, up: true, on: _below)),
            ],
          ),
        ),
      );
}
