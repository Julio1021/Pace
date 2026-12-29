import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../glass/backdrop.dart';
import '../world/sky.dart';
import 'pace_ui.dart';

/// Tela com uma cena no alto e uma folha de vidro que sobe por cima dela. A cena
/// rola mais devagar que a folha e continua por trás do vidro: desfocada no fosco,
/// ela mesma no translúcido. No fosco, a barra de status troca de cor quando a folha
/// chega ao topo.
class SceneScroll extends StatefulWidget {
  /// Céu da cena: o vidro pega a luz dele.
  final SkyInfo sky;

  /// Cena, desenhada no alto da tela.
  final Widget scene;
  final double sceneHeight;

  /// Onde a folha começa.
  final double sheetTop;

  /// Texto sobre a cena (rola junto com a folha).
  final Widget header;
  final Widget sheet;
  final EdgeInsets sheetPadding;

  /// Toque na cena, já nas coordenadas dela.
  final void Function(Offset at)? onTapScene;
  final Future<void> Function()? onRefresh;

  /// Barra presa no alto (voltar, título); recebe se a folha já chegou nela.
  final Widget Function(BuildContext context, bool onPaper)? bar;

  /// Quanto a cena anda em relação à folha.
  static const _drift = 0.4;

  /// Altura em que a cena deve ser feita: a de sempre, [base], ou, no vidro
  /// translúcido, o bastante para aparecer atrás da folha inteira até o fim da rolagem
  /// (null = a de sempre).
  static double? depth(BuildContext context, double base) => Pal.of(context).clear ? math.max(base, MediaQuery.sizeOf(context).height + base * _drift + 4) : null;

  const SceneScroll({
    super.key,
    required this.sky,
    required this.scene,
    required this.sceneHeight,
    required this.sheetTop,
    required this.header,
    required this.sheet,
    this.sheetPadding = const EdgeInsets.fromLTRB(20, 26, 20, 32),
    this.onTapScene,
    this.onRefresh,
    this.bar,
  });

  @override
  State<SceneScroll> createState() => _SceneScrollState();
}

class _SceneScrollState extends State<SceneScroll> {
  final _scroll = ScrollController();
  final _offset = ValueNotifier<double>(0);
  final _onPaper = ValueNotifier<bool>(false);

  /// A folha já cobriu a cena toda: ela para de se mexer.
  final _covered = ValueNotifier<bool>(false);

  /// A folha já chegou ao pé da tela: ali o que rola some na névoa.
  final _low = ValueNotifier<bool>(false);

  double get _shift => _offset.value.clamp(0.0, widget.sceneHeight) * SceneScroll._drift;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      _offset.value = _scroll.offset;
      _onPaper.value = _scroll.offset > widget.sheetTop - MediaQuery.paddingOf(context).top - (widget.bar == null ? 8 : 56);
      _covered.value = _scroll.offset > widget.sheetTop + Radii.sheet;
      _look();
    });
  }

  void _look() {
    if (!mounted) return;
    final foot = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).bottom - 8;
    _low.value = widget.sheetTop + Radii.sheet - _offset.value < foot;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _offset.dispose();
    _onPaper.dispose();
    _covered.dispose();
    _low.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final pad = MediaQuery.paddingOf(context), top = pad.top;
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
    Widget list = ListView(
      controller: _scroll,
      padding: EdgeInsets.zero,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: widget.onTapScene == null ? null : (d) => widget.onTapScene!(d.localPosition - Offset(0, _offset.value - _shift)),
          child: SizedBox(height: widget.sheetTop, child: Align(alignment: Alignment.topCenter, child: widget.header)),
        ),
        GlassSheet(padding: widget.sheetPadding + EdgeInsets.only(bottom: pad.bottom), child: widget.sheet),
      ],
    );
    if (widget.onRefresh != null) {
      list = RefreshIndicator(color: p.mintText, backgroundColor: p.card, edgeOffset: top, onRefresh: widget.onRefresh!, child: list);
    }
    return SceneGlass(
      sky: widget.sky,
      builder: (context, scene) => ValueListenableBuilder<bool>(
        valueListenable: _onPaper,
        builder: (context, paper, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemBars(lightStatus: p.clear || !paper, nav: p.bg),
          child: Stack(
            children: [
              child!,
              // Com a folha no topo, o que rola some na névoa antes da barra.
              Positioned(top: 0, left: 0, right: 0, child: GlassMist(solid: widget.bar == null ? top : top + 48, on: paper)),
              if (widget.bar != null)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Padding(padding: EdgeInsets.fromLTRB(6, top + 4, 12, 4), child: widget.bar!(context, paper)),
                ),
            ],
          ),
        ),
        child: Stack(
          children: [
            ValueListenableBuilder<double>(
              valueListenable: _offset,
              builder: (context, _, child) => Positioned(top: -_shift, left: 0, right: 0, child: child!),
              child: ValueListenableBuilder<bool>(
                valueListenable: _covered,
                // Atrás do vidro translúcido ela continua à vista.
                builder: (context, covered, child) => TickerMode(enabled: p.clear || !covered, child: child!),
                child: scene(widget.scene),
              ),
            ),
            list,
            ValueListenableBuilder<bool>(valueListenable: _low, builder: (context, on, _) => FootMist(on: on)),
          ],
        ),
      ),
    );
  }
}

/// Põe a folha no pé da tela e sobe a cena o quanto ela ocupar: na cena, o
/// vidro sempre começa na altura [anchor]. Filhos: 'scene' e 'sheet'. Com [through],
/// a cena vai até o pé da tela, atrás da folha translúcida.
class SceneOverSheet extends MultiChildLayoutDelegate {
  final double anchor;
  final bool through;
  SceneOverSheet(this.anchor, {this.through = false});

  @override
  void performLayout(Size size) {
    final sheet = layoutChild('sheet', BoxConstraints(minWidth: size.width, maxWidth: size.width, maxHeight: size.height));
    final top = size.height - sheet.height;
    positionChild('sheet', Offset(0, top));
    final up = (top - anchor).clamp(-size.height, 0.0);
    layoutChild('scene', BoxConstraints.tight(Size(size.width, size.height - (through ? up : 0))));
    positionChild('scene', Offset(0, up));
  }

  @override
  bool shouldRelayout(SceneOverSheet o) => o.anchor != anchor || o.through != through;
}
