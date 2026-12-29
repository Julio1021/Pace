import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/theme.dart';
import '../widgets/pace_ui.dart';
import 'backdrop.dart';
import 'landscape.dart';

/// O vidro do PACE: um material só, em todas as peças.
///
///  * [pane]: cartões, uma lâmina com grossura que flutua;
///  * [well]: rebaixo no vidro (trilhos, campos);
///  * [gem]: peça cheia, com cor própria (ação principal, opção escolhida);
///  * [sheet]: o painel grande que sobe por cima da paisagem;
///  * [blade]: lâmina pequena (opções, ação de apoio);
///  * [float]: solta sobre a paisagem (barra de baixo, avisos do Correr);
///  * [page]: o fundo das páginas sem cenário;
///  * [mist]: o mesmo fundo sumindo aos poucos, para o que rola se perder
///    debaixo do título.
///
/// A cor vem da paisagem de agora, desfocada ([Backdrop]). Sem o programa de
/// desenho, vale o desenho simples do fim deste arquivo.
enum GlassKind { pane, well, gem, sheet, blade, float, page, mist }

/// De que vidro é a peça: o fosco claro ([day]), o escuro das telas da noite
/// ([night]), esse mesmo numa página clara ([smoked]) e o translúcido ([clear]), em
/// que se vê a paisagem de verdade. O translúcido é desenhado por
/// shaders/claro.frag; os outros, por shaders/vidro.frag.
enum GlassTone { day, night, smoked, clear }

/// Tudo o que define o desenho de uma peça.
@immutable
class GlassSpec {
  final GlassKind kind;

  /// Cantos, quanto a borda de baixo aparece e a largura do chanfro. Na névoa,
  /// [thick] e [radius] são as alturas em que ela é zero e em que é total.
  final double radius, thick, bevel;

  /// Força da luz, e quanto a face cobre o que está atrás.
  final double power, cover;

  /// Cor da peça; o alfa diz quanto ela pinta o vidro.
  final Color? tint;

  final GlassTone tone;

  /// Translúcida por cima de outra tela (janelas, menus, a barra de baixo): atrás dela
  /// não está a paisagem limpa.
  final bool over;

  const GlassSpec(this.kind, {this.radius = Radii.panel, this.thick = 4.5, this.bevel = 7, this.power = 1, this.cover = 1, this.tint, this.tone = GlassTone.day, this.over = false});

  const GlassSpec.well({double radius = 99, Color? tint, GlassTone tone = GlassTone.day}) : this(GlassKind.well, radius: radius, thick: 0, tint: tint, tone: tone);
  const GlassSpec.gem(Color color, {double radius = 99, double thick = 3, double power = 1, double cover = 1, GlassTone tone = GlassTone.day})
      : this(GlassKind.gem, radius: radius, thick: thick, bevel: 5, power: power, cover: cover, tint: color, tone: tone);
  const GlassSpec.blade({double radius = 99, double thick = 2.5, double power = 1, Color? tint, GlassTone tone = GlassTone.day})
      : this(GlassKind.blade, radius: radius, thick: thick, bevel: 5, power: power, tint: tint, tone: tone);

  bool get night => tone == GlassTone.night || tone == GlassTone.smoked;
  bool get smoked => tone == GlassTone.smoked;
  bool get clear => tone == GlassTone.clear;

  GlassSpec press(double by) => GlassSpec(kind, radius: radius, thick: math.max(0, thick - by), bevel: bevel, power: power, cover: cover, tint: tint, tone: tone, over: over);

  @override
  bool operator ==(Object other) =>
      other is GlassSpec && other.kind == kind && other.radius == radius && other.thick == thick && other.bevel == bevel && other.power == power && other.cover == cover && other.tint == tint && other.tone == tone && other.over == over;
  @override
  int get hashCode => Object.hash(kind, radius, thick, bevel, power, cover, tint, tone, over);
}

/// Os programas do vidro, carregados ao abrir o app.
class Glass {
  static ui.FragmentShader? _frosted, _clear;

  /// Avisa quando o programa chega (as peças já desenhadas se refazem).
  static final ready = ValueNotifier<bool>(false);

  static Future<void> load() async {
    if (ready.value) return;
    Future<ui.FragmentShader?> open(String name) async {
      try {
        return (await ui.FragmentProgram.fromAsset('shaders/$name.frag')).fragmentShader();
      } catch (_) {
        return null; // sem o programa, fica o desenho simples
      }
    }

    final both = await Future.wait([open('vidro'), open('claro')]);
    _frosted = both[0];
    _clear = both[1];
    ready.value = _frosted != null || _clear != null;
  }

  /// Inclinação do celular (-1 a 1): a luz e a paisagem de trás acompanham.
  static final tilt = ValueNotifier<Offset>(Offset.zero);

  /// O reflexo que ainda está entrando ([GlassEntrance]): zero quando já chegou.
  static final gleam = ValueNotifier<double>(0);

  static Size get _screen {
    final v = WidgetsBinding.instance.platformDispatcher.views.first;
    return v.physicalSize / v.devicePixelRatio;
  }

  static double get pixel => 1 / WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;

  /// Desenha uma peça com o canto em (0,0). [at] é onde ela está na tela, e
  /// [view], onde está o canto da paisagem de trás. [within]: a peça é translúcida e
  /// está dentro de uma janela, não sobre a paisagem.
  static void paint(Canvas g, Size s, GlassSpec spec, {Offset? at, Offset? view, Backdrop? back, double? px, Size? screen, bool within = false, double shine = 0}) {
    if (s.isEmpty) return;
    final clear = spec.clear, sh = clear ? _clear : _frosted, land = back ?? Backdrop.front, all = screen ?? _screen, t = tilt.value + Offset(shine, 0);
    if (sh == null) return _plain(g, s, spec, land);
    final o = at ?? Offset(0, all.height * 0.45), c = spec.tint, looks = clear && spec.kind != GlassKind.well && spec.kind != GlassKind.gem && spec.kind != GlassKind.blade;
    final from = view ?? (looks ? land.at(null) : Offset.zero);
    final v = [
      s.width, s.height, o.dx, o.dy, all.width, all.height, t.dx, t.dy, //
      spec.radius, spec.thick, spec.bevel, px ?? pixel,
      spec.kind.index.toDouble(), spec.power, clear ? (spec.over ? 1.0 : (within ? 2.0 : 0.0)) : (spec.night ? (spec.smoked ? 2.0 : 1.0) : 0.0), spec.cover,
      c?.r ?? 0, c?.g ?? 0, c?.b ?? 0, c?.a ?? 0,
      from.dx, from.dy, land.area.width, land.area.height,
      land.edge.r, land.edge.g, land.edge.b, 1.0,
      land.sun.r, land.sun.g, land.sun.b, land.side,
      if (clear) ...[land.deep.r, land.deep.g, land.deep.b, land.sharp == null ? 0.0 : 1.0],
    ];
    for (var i = 0; i < v.length; i++) {
      sh.setFloat(i, v[i]);
    }
    sh.setImageSampler(0, clear ? land.veil : land.image, filterQuality: FilterQuality.low);
    if (clear) sh.setImageSampler(1, land.sharp ?? land.veil, filterQuality: FilterQuality.low);
    // Folga em volta para a sombra e a luz que cai embaixo: só até onde elas chegam.
    final area = switch (spec.kind) {
      GlassKind.page || GlassKind.mist => Offset.zero & s,
      GlassKind.well => (Offset.zero & s).inflate(1),
      GlassKind.gem => Rect.fromLTRB(-12, -4, s.width + 12, s.height + 19 + spec.thick),
      GlassKind.blade => Rect.fromLTRB(-12, -5, s.width + 12, s.height + 21 + spec.thick),
      GlassKind.sheet => Rect.fromLTRB(0, -25, s.width, s.height),
      _ => Rect.fromLTRB(-23, -7, s.width + 23, s.height + 39 + spec.thick),
    };
    g.drawRect(area, Paint()..shader = sh);
  }
}

// ---------------------------------------------------------------------------
// Camada que acompanha a rolagem
// ---------------------------------------------------------------------------

/// O vidro de uma peça grande, numa camada só dele: refaz-se com a rolagem sem
/// redesenhar o conteúdo que está por cima.
class GlassLayer extends StatelessWidget {
  final GlassSpec spec;
  const GlassLayer(this.spec, {super.key});

  @override
  Widget build(BuildContext context) {
    final moves = <Listenable>[Glass.ready, Glass.tilt, if (spec.clear) Glass.gleam];
    // O poço e a gema não deixam ver a paisagem (e o botão translúcido só tem o véu):
    // não precisam seguir nada.
    final loose = spec.kind == GlassKind.well || spec.kind == GlassKind.gem || (spec.clear && spec.kind == GlassKind.blade);
    var s = loose ? null : Scrollable.maybeOf(context);
    while (s != null) {
      moves.add(s.position);
      s = Scrollable.maybeOf(s.context);
    }
    final scope = BackdropScope.of(context);
    final back = scope?.$1.backdrop ?? Backdrop.hour;
    return _GlassLayer(spec, back, scope?.$2, scope?.$1.rest ?? Alignment.topLeft, scope?.$1.over ?? false, MediaQuery.devicePixelRatioOf(context), MediaQuery.sizeOf(context), [...moves, back]);
  }
}

class _GlassLayer extends LeafRenderObjectWidget {
  final GlassSpec spec;
  final Backdrop back;
  final RenderObject? Function()? host;
  final Alignment rest;
  final bool over;
  final double dpr;
  final Size screen;
  final List<Listenable> moves;
  const _GlassLayer(this.spec, this.back, this.host, this.rest, this.over, this.dpr, this.screen, this.moves);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlass(this);

  @override
  void updateRenderObject(BuildContext context, _RenderGlass r) => r.widget = this;
}

class _RenderGlass extends RenderBox {
  _GlassLayer _w;
  _RenderGlass(this._w);

  set widget(_GlassLayer v) {
    final old = _w;
    _w = v;
    if (attached && !listEquals(old.moves, v.moves)) {
      _drop(old);
      _hear();
    }
    markNeedsPaint();
  }

  void _hear() {
    for (final l in _w.moves) {
      l.addListener(markNeedsPaint);
    }
  }

  void _drop(_GlassLayer w) {
    for (final l in w.moves) {
      l.removeListener(markNeedsPaint);
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _hear();
  }

  @override
  void detach() {
    _drop(_w);
    super.detach();
  }

  @override
  bool get isRepaintBoundary => true;
  @override
  bool get sizedByParent => true;
  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;
  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final w = _w, g = context.canvas;
    final h = w.host?.call(), host = h is RenderBox && h.attached && h.hasSize ? h : null;
    var at = localToGlobal(Offset.zero, ancestor: host);
    if (host != null) at += w.rest.alongOffset(Offset(w.screen.width - host.size.width, w.screen.height - host.size.height));
    g.save();
    g.translate(offset.dx, offset.dy);
    Glass.paint(g, size, w.spec, at: at, view: w.back.at(w.over ? null : host), back: w.back, px: 1 / w.dpr, screen: w.screen, within: w.over, shine: w.spec.clear ? Glass.gleam.value : 0);
    g.restore();
  }
}

// ---------------------------------------------------------------------------
// A peça
// ---------------------------------------------------------------------------

/// Quanto uma peça está afundada pelo dedo (0 solta, 1 no fundo).
class Press extends StatefulWidget {
  final Widget Function(BuildContext context, double down, void Function(bool) touch) builder;
  const Press({super.key, required this.builder});

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 90), reverseDuration: const Duration(milliseconds: 280));

  void _touch(bool down) {
    if (!mounted || !motionOn(context)) return;
    if (down) {
      _c.forward();
    } else if (_c.status == AnimationStatus.forward && _c.value < 0.7) {
      // Toque rápido: chega ao fundo antes de voltar.
      _c.forward().whenComplete(() => mounted ? _c.reverse() : null);
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final v = _c.status == AnimationStatus.reverse ? 1 - Curves.easeOutBack.transform(1 - _c.value) : Curves.easeOut.transform(_c.value);
          return widget.builder(context, v, _touch);
        },
      );
}

/// Uma peça de vidro com conteúdo. Com [onTap] ela afunda no toque e volta com
/// um pulinho.
class GlassPiece extends StatelessWidget {
  final GlassSpec spec;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Corta o conteúdo nos cantos (listas com linhas de ponta a ponta).
  final bool clip;
  const GlassPiece({super.key, required this.spec, required this.child, this.padding = EdgeInsets.zero, this.onTap, this.clip = true});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(spec.radius);
    Widget piece(GlassSpec s, void Function(bool)? touch) => Stack(
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            if (s.clear && s.over) Positioned.fill(child: GlassBlur(radius: r)),
            Positioned.fill(child: GlassLayer(s)),
            Material(
              type: MaterialType.transparency,
              borderRadius: r,
              clipBehavior: clip ? Clip.antiAlias : Clip.none,
              child: onTap == null
                  ? Padding(padding: padding, child: child)
                  : InkWell(onTap: onTap, borderRadius: r, onHighlightChanged: touch, child: Padding(padding: padding, child: child)),
            ),
          ],
        );
    if (onTap == null) return piece(spec, null);
    return Press(builder: (context, v, touch) {
      final by = math.min(spec.thick, 5) * 0.8 * v;
      return Transform.translate(offset: Offset(0, by), child: piece(v == 0 ? spec : spec.press(by), touch));
    });
  }
}

/// O vidro como decoração, para peças pequenas (não segue a rolagem).
class GlassDeco extends Decoration {
  final GlassSpec spec;

  /// Pega a cor do ponto da tela em que está (atrás de listas compridas, que se
  /// redesenham ao rolar).
  final bool follow;
  const GlassDeco(this.spec, {this.follow = false});

  RRect _shape(Size s) => RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(math.min(spec.radius, s.shortestSide / 2)));

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _DecoPainter(spec, follow, onChanged);
  @override
  Path getClipPath(Rect rect, TextDirection textDirection) => Path()..addRRect(_shape(rect.size).shift(rect.topLeft));
  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) => _shape(size).contains(position);

  /// Entre duas peças (animações), troca no meio do caminho; entre cores de uma
  /// mesma peça, mistura.
  @override
  Decoration? lerpFrom(Decoration? a, double t) => a is GlassDeco ? _mix(a, this, t) : super.lerpFrom(a, t);
  @override
  Decoration? lerpTo(Decoration? b, double t) => b is GlassDeco ? _mix(this, b, t) : super.lerpTo(b, t);
  static GlassDeco _mix(GlassDeco a, GlassDeco b, double t) {
    final x = a.spec, y = b.spec;
    if (x.kind != y.kind || x.tone != y.tone) return t < 0.5 ? a : b;
    double n(double p, double q) => p + (q - p) * t;
    return GlassDeco(GlassSpec(x.kind,
        radius: n(x.radius, y.radius),
        thick: n(x.thick, y.thick),
        bevel: n(x.bevel, y.bevel),
        power: n(x.power, y.power),
        cover: n(x.cover, y.cover),
        tint: Color.lerp(x.tint, y.tint, t),
        tone: x.tone,
        over: x.over));
  }

  @override
  bool operator ==(Object other) =>
      other is GlassDeco && other.spec == spec && other.follow == follow;
  @override
  int get hashCode => Object.hash(spec, follow);
}

class _DecoPainter extends BoxPainter {
  final GlassSpec spec;
  final bool follow;
  _DecoPainter(this.spec, this.follow, VoidCallback? onChanged) : super(onChanged) {
    if (onChanged != null) Glass.ready.addListener(onChanged);
  }

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    Glass.paint(canvas, configuration.size!, spec, at: follow ? offset : Offset(offset.dx, Glass._screen.height * 0.45));
    canvas.restore();
  }

  @override
  void dispose() {
    if (onChanged != null) Glass.ready.removeListener(onChanged!);
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// Folha, página, névoa e barra
// ---------------------------------------------------------------------------

/// O painel grande que sobe por cima da paisagem. O vidro passa do pé dele, para
/// nunca acabar antes da tela.
class GlassSheet extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  const GlassSheet({super.key, required this.child, this.padding = EdgeInsets.zero, this.radius = Radii.sheet});

  @override
  Widget build(BuildContext context) {
    final tone = Pal.of(context).tone, foot = -MediaQuery.sizeOf(context).height;
    final over = tone == GlassTone.clear && (BackdropScope.of(context)?.$1.over ?? false);
    Widget fill(Widget child) => Positioned(left: 0, right: 0, top: 0, bottom: foot, child: child);
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        if (over) fill(GlassBlur(radius: BorderRadius.vertical(top: Radius.circular(radius)))),
        fill(GlassLayer(GlassSpec(GlassKind.sheet, radius: radius, thick: 0, bevel: 9, tone: tone, over: over))),
        Material(type: MaterialType.transparency, child: Padding(padding: padding, child: child)),
      ],
    );
  }
}

/// Quando uma tela de vidro translúcido aparece, a luz passa por ela: o reflexo entra
/// pela esquerda e escorrega até o lugar dele, acendendo as beiradas no caminho.
class GlassEntrance extends StatefulWidget {
  final Widget child;
  const GlassEntrance({super.key, required this.child});

  @override
  State<GlassEntrance> createState() => _GlassEntranceState();
}

class _GlassEntranceState extends State<GlassEntrance> with SingleTickerProviderStateMixin {
  /// A tela que está passando a luz agora: só ela mexe em [Glass.gleam].
  static _GlassEntranceState? _now;

  late final AnimationController _c;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1250))
      ..addListener(() {
        if (identical(_now, this)) Glass.gleam.value = -2.6 * (1 - Curves.easeOutCubic.transform(_c.value));
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = TickerMode.valuesOf(context).enabled;
    if (on == _shown) return;
    _shown = on;
    if (!on) return _stop();
    if (!Pal.of(context).clear || !motionOn(context)) return;
    _now = this;
    _c.forward(from: 0);
  }

  void _stop() {
    _c.stop();
    if (!identical(_now, this)) return;
    _now = null;
    Glass.gleam.value = 0;
  }

  @override
  void dispose() {
    _stop();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Fundo das páginas sem cenário: a paisagem de agora atrás do vidro. No fosco, só as
/// cores dela, lá longe; no translúcido, ela mesma, com o lago se mexendo.
class GlassPage extends StatelessWidget {
  final Widget child;
  const GlassPage({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    Backdrop.hour.sync(context);
    final clear = Pal.of(context).clear;
    final page = Stack(
      fit: StackFit.expand,
      children: [
        GlassLayer(GlassSpec(GlassKind.page, thick: 0, tone: clear ? GlassTone.clear : GlassTone.day)),
        Material(type: MaterialType.transparency, child: child),
      ],
    );
    return BackdropScope(
      backdrop: Backdrop.hour,
      child: GlassEntrance(child: clear ? LandscapePage(back: Backdrop.hour, child: page) : page),
    );
  }
}

/// Névoa da cor do vidro: cobre tudo até [solid] e some nos [fade] dp seguintes.
/// Com [up], ela sai do pé. No translúcido ela é a própria paisagem; com [soft],
/// desfocada, para esconder também o que está escrito na cena.
class GlassMist extends StatelessWidget {
  final double solid, fade;
  final bool on, up, soft;
  const GlassMist({super.key, required this.solid, this.fade = 18, this.on = true, this.up = false, this.soft = false});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedOpacity(
          opacity: on ? 1 : 0,
          duration: Duration(milliseconds: motionOn(context) ? 180 : 0),
          child: SizedBox(
            height: solid + fade,
            child: GlassLayer(GlassSpec(GlassKind.mist, radius: up ? fade : solid, thick: up ? 0 : solid + fade, tone: Pal.of(context).clear ? GlassTone.clear : GlassTone.day, over: soft)),
          ),
        ),
      );
}

/// Névoa no pé da tela: o que rola some antes de chegar aos botões do Android. Nas
/// abas ele some por trás da barra, que flutua sobre o vidro limpo.
class FootMist extends StatelessWidget {
  final bool on;
  const FootMist({super.key, this.on = true});

  /// Altura da barra das abas, com a folga de cima.
  static const bar = 76.0;

  @override
  Widget build(BuildContext context) {
    final foot = MediaQuery.paddingOf(context).bottom;
    final Widget mist;
    if (foot >= bar) {
      // Cheia até quase a barra; acaba na metade dela.
      mist = GlassMist(solid: foot - bar - 4, fade: 40, up: true, on: on);
    } else {
      mist = foot < 1 ? const SizedBox() : GlassMist(solid: foot * 0.8, fade: foot * 0.7, up: true, on: on);
    }
    return Positioned(left: 0, right: 0, bottom: 0, child: mist);
  }
}

/// Desfoca, aviva e escurece o que está atrás de uma peça translúcida que fica por cima
/// de outra tela. [light] diz quanta luz passa.
class GlassBlur extends StatelessWidget {
  final BorderRadius radius;
  final bool bar;

  /// Uma janela precisa esconder bem o texto de trás; na barra de baixo, [bar], ainda se
  /// vê o que passa.
  const GlassBlur({super.key, required this.radius, this.bar = false});

  static final _window = _dusk(22, 0.92, 6), _bar = _dusk(8, 0.80, 3);

  static ui.ImageFilter _dusk(double blur, double light, double lift) {
    // Cores 25% mais vivas, com a luz já reduzida.
    const r = -0.05315, g = -0.1788, b = -0.01805;
    double k(double v) => v * light;
    return ui.ImageFilter.compose(
      outer: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: TileMode.clamp),
      inner: ColorFilter.matrix(<double>[
        k(1.25 + r), k(g), k(b), 0, lift, //
        k(r), k(1.25 + g), k(b), 0, lift, //
        k(r), k(g), k(1.25 + b), 0, lift, //
        0, 0, 0, 1, 0, //
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: radius, child: BackdropFilter(filter: bar ? _bar : _window, child: const SizedBox.expand()));
}

/// Vidro solto sobre o que está passando atrás, desfocado de verdade.
class GlassFloat extends StatelessWidget {
  final Widget child;
  final double radius;
  const GlassFloat({super.key, required this.child, this.radius = 34});

  /// Desfoca, aviva a cor e clareia: assim os nomes leem bem até sobre a mata à
  /// noite.
  static final _filter = ui.ImageFilter.compose(
    outer: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18, tileMode: TileMode.clamp),
    inner: const ColorFilter.matrix(<double>[
      0.64, -0.14, -0.05, 0, 140, //
      -0.08, 0.58, -0.05, 0, 140, //
      -0.08, -0.14, 0.67, 0, 140, //
      0, 0, 0, 1, 0, //
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius), clear = Pal.of(context).clear;
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: clear
              ? GlassBlur(radius: r, bar: true)
              : ClipRRect(
                  borderRadius: r,
                  child: BackdropFilter(filter: _filter, child: const SizedBox.expand()),
                ),
        ),
        Positioned.fill(
          child: GlassLayer(clear
              ? GlassSpec(GlassKind.float, radius: radius, thick: 4, bevel: 9, tone: GlassTone.clear, over: true)
              : GlassSpec(GlassKind.float, radius: radius, thick: 4, bevel: 9, cover: 0.62)),
        ),
        child,
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Bordas para o tema: campos, janelas e menus
// ---------------------------------------------------------------------------

/// Campo de texto: um rebaixo no vidro; o foco e o erro acendem a beirada.
class WellBorder extends OutlineInputBorder {
  final GlassTone tone;
  const WellBorder({super.borderRadius = const BorderRadius.all(Radius.circular(Radii.tile)), super.borderSide = BorderSide.none, super.gapPadding, this.tone = GlassTone.day});

  /// O nome do campo fica dentro do rebaixo, e não cortando a beirada.
  @override
  bool get isOutline => false;

  @override
  WellBorder copyWith({BorderSide? borderSide, BorderRadius? borderRadius, double? gapPadding}) =>
      WellBorder(borderSide: borderSide ?? this.borderSide, borderRadius: borderRadius ?? this.borderRadius, gapPadding: gapPadding ?? this.gapPadding, tone: tone);
  @override
  WellBorder scale(double t) => WellBorder(borderSide: borderSide.scale(t), borderRadius: borderRadius * t, gapPadding: gapPadding * t, tone: tone);
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is WellBorder ? _mix(a, this, t) : super.lerpFrom(a, t);
  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is WellBorder ? _mix(this, b, t) : super.lerpTo(b, t);
  static WellBorder _mix(WellBorder a, WellBorder b, double t) => WellBorder(
        borderRadius: BorderRadius.lerp(a.borderRadius, b.borderRadius, t)!,
        borderSide: BorderSide.lerp(a.borderSide, b.borderSide, t),
        gapPadding: b.gapPadding,
        tone: b.tone,
      );

  @override
  void paint(Canvas canvas, Rect rect, {double? gapStart, double gapExtent = 0.0, double gapPercentage = 0.0, TextDirection? textDirection}) {
    canvas.save();
    canvas.translate(rect.left, rect.top);
    Glass.paint(canvas, rect.size, GlassSpec.well(radius: borderRadius.topLeft.x, tone: tone));
    canvas.restore();
    if (borderSide.style == BorderStyle.none || borderSide.width <= 0) return;
    canvas.drawRRect(
      borderRadius.toRRect(rect).deflate(borderSide.width / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderSide.width
        ..color = borderSide.color,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WellBorder && other.borderSide == borderSide && other.borderRadius == borderRadius && other.gapPadding == gapPadding && other.tone == tone;
  @override
  int get hashCode => Object.hash(borderSide, borderRadius, gapPadding, tone);
}

/// Contorno das janelas e menus do sistema: fio de luz no alto, grossura e
/// sombra embaixo. A face é a cor da própria janela.
class GlassShape extends RoundedRectangleBorder {
  final double thick;
  final bool night;
  const GlassShape({super.borderRadius = const BorderRadius.all(Radius.circular(Radii.sheet)), this.thick = 4, this.night = false});

  @override
  GlassShape copyWith({BorderSide? side, BorderRadiusGeometry? borderRadius}) => GlassShape(borderRadius: borderRadius ?? this.borderRadius, thick: thick, night: night);
  @override
  ShapeBorder scale(double t) => GlassShape(borderRadius: borderRadius * t, thick: thick * t, night: night);
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => this;
  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is GlassShape ? b : super.lerpTo(b, t);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final rr = borderRadius.resolve(textDirection).toRRect(rect);
    final edge = night ? Color.lerp(Backdrop.front.edge, Colors.black, 0.45)! : Backdrop.front.edge;
    if (thick > 0) {
      canvas.save();
      canvas.clipPath(Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(90))
        ..addRRect(rr));
      canvas.drawRRect(
        rr.shift(Offset(0, thick + 13)),
        Paint()
          ..color = const Color(0xFF062018).withValues(alpha: night ? 0.6 : 0.24)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20),
      );
      canvas.drawRRect(
        rr.shift(Offset(0, thick)),
        Paint()..shader = ui.Gradient.linear(rect.centerLeft, rect.centerRight, [edge, Color.lerp(edge, Colors.white, 0.42)!]),
      );
      canvas.restore();
    }
    canvas.drawRRect(
      rr.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, night ? const [Color(0x6BFFFFFF), Color(0x1AFFFFFF)] : const [Color(0xFFFFFFFF), Color(0x140B3A2C)]),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GlassShape && other.borderRadius == borderRadius && other.thick == thick && other.night == night;
  @override
  int get hashCode => Object.hash(borderRadius, thick, night);
}

// ---------------------------------------------------------------------------
// Desenho simples, para quando o programa não carrega
// ---------------------------------------------------------------------------

/// O translúcido sem o programa: um véu escuro e um fio de luz em volta.
void _plainClear(Canvas g, Size s, GlassSpec spec, Backdrop land) {
  final rect = Offset.zero & s, deep = land.deep;
  final rr = RRect.fromRectAndRadius(rect, Radius.circular(math.min(spec.radius, s.shortestSide / 2)));
  void rim(double a) => g.drawRRect(
        rr.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white.withValues(alpha: a),
      );
  switch (spec.kind) {
    case GlassKind.page:
      g.drawRect(rect, Paint()..color = deep.withValues(alpha: 0.45));
    case GlassKind.mist:
      g.drawRect(rect, Paint()..shader = ui.Gradient.linear(Offset(0, spec.radius), Offset(0, spec.thick), [deep, deep.withValues(alpha: 0)]));
    case GlassKind.sheet:
      final top = RRect.fromRectAndCorners(rect, topLeft: Radius.circular(spec.radius), topRight: Radius.circular(spec.radius));
      g.drawRRect(top, Paint()..color = deep.withValues(alpha: 0.5));
      g.drawRRect(
        top.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white.withValues(alpha: 0.6),
      );
    case GlassKind.well:
      g.drawRRect(rr, Paint()..color = deep.withValues(alpha: 0.4));
      if (spec.tint != null) g.drawRRect(rr, Paint()..color = spec.tint!);
      rim(0.14);
    case GlassKind.gem:
      final c = spec.tint ?? Greens.mint.vivid;
      if (spec.thick > 0) g.drawRRect(rr.shift(Offset(0, spec.thick)), Paint()..color = Color.lerp(c, Colors.black, 0.36)!);
      g.drawRRect(rr, Paint()..color = c.withValues(alpha: spec.cover));
      rim(0.4);
    case GlassKind.pane || GlassKind.blade || GlassKind.float:
      if (spec.thick > 0) g.drawRRect(rr.shift(Offset(0, spec.thick)), Paint()..color = land.edge.withValues(alpha: 0.5));
      g.drawRRect(rr, Paint()..color = deep.withValues(alpha: spec.kind == GlassKind.blade ? 0.45 : 0.6));
      if (spec.tint != null) g.drawRRect(rr, Paint()..color = spec.tint!);
      rim(0.5);
  }
}

void _plain(Canvas g, Size s, GlassSpec spec, Backdrop land) {
  if (spec.clear) return _plainClear(g, s, spec, land);
  final rect = Offset.zero & s, dark = spec.night;
  final rr = RRect.fromRectAndRadius(rect, Radius.circular(math.min(spec.radius, s.shortestSide / 2)));
  ui.Gradient down(Color a, Color b) => ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [a, b]);
  final paper = dark ? PaceColors.bgDark : Color.lerp(PaceColors.bgLight, land.edge, 0.10)!;
  void rim(Color a, Color b) => g.drawRRect(
        rr.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = down(a, b),
      );

  switch (spec.kind) {
    case GlassKind.page:
      g.drawRect(rect, Paint()..color = paper);
    case GlassKind.mist:
      final a = Offset(0, spec.radius), b = Offset(0, spec.thick);
      g.drawRect(rect, Paint()..shader = ui.Gradient.linear(a, b, [paper, paper.withValues(alpha: 0)]));
    case GlassKind.sheet:
      final top = RRect.fromRectAndCorners(rect, topLeft: Radius.circular(spec.radius), topRight: Radius.circular(spec.radius));
      g.drawRRect(top, Paint()..color = paper);
      g.drawRRect(
        top.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white.withValues(alpha: dark ? 0.3 : 1),
      );
    case GlassKind.well:
      g.drawRRect(rr, Paint()..shader = dark ? down(const Color(0x66000000), const Color(0x38000000)) : down(const Color(0x1C0C1614), const Color(0x0C0C1614)));
      if (spec.tint != null) g.drawRRect(rr, Paint()..color = spec.tint!);
      rim(dark ? const Color(0x59000000) : const Color(0x1F000000), dark ? const Color(0x2EFFFFFF) : const Color(0xE6FFFFFF));
    case GlassKind.gem:
      final c = spec.tint ?? Greens.mint.vivid;
      if (spec.thick > 0) g.drawRRect(rr.shift(Offset(0, spec.thick)), Paint()..color = Color.lerp(c, Colors.black, 0.36)!);
      g.drawRRect(rr, Paint()..shader = down(Color.lerp(c, Colors.white, 0.2)!, c));
      rim(const Color(0x99FFFFFF), const Color(0x00FFFFFF));
    case GlassKind.pane || GlassKind.blade || GlassKind.float:
      if (spec.thick > 0) {
        g.drawRRect(
          rr.shift(Offset(0, spec.thick + 6)).deflate(3),
          Paint()
            ..color = Colors.black.withValues(alpha: dark ? 0.45 : 0.12)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
        );
        g.drawRRect(rr.shift(Offset(0, spec.thick)), Paint()..color = dark ? Color.lerp(land.edge, Colors.black, 0.55)! : land.edge);
      }
      final face = dark ? PaceColors.cardDark : Colors.white;
      g.drawRRect(rr, Paint()..color = face.withValues(alpha: spec.cover < 1 ? 0.86 : 1));
      if (spec.tint != null) g.drawRRect(rr, Paint()..color = spec.tint!);
      rim(dark ? const Color(0x70FFFFFF) : const Color(0xFFFFFFFF), dark ? const Color(0x14FFFFFF) : const Color(0x18000000));
  }
}
