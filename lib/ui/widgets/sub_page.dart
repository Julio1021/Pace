import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';

/// Página aberta a partir de outra: voltar, título grande que encolhe para a
/// barra quando a página rola, e o conteúdo.
class SubPage extends StatefulWidget {
  final String title;
  final String? intro;
  final List<Widget> children;
  final List<Widget> actions;

  /// Recuo lateral do conteúdo (0 quando ele mesmo cuida disso).
  final double side;

  /// Preso no pé da tela.
  final Widget? footer;

  /// À direita do título.
  final Widget? art;

  const SubPage({
    super.key,
    required this.title,
    this.intro,
    required this.children,
    this.actions = const [],
    this.side = 20,
    this.footer,
    this.art,
  });

  @override
  State<SubPage> createState() => _SubPageState();
}

class _SubPageState extends State<SubPage> {
  final _scroll = ScrollController();
  final _small = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _small.value = _scroll.offset > 34);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _small.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final pad = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBars(lightStatus: false, nav: p.bg),
      child: Scaffold(
        body: Column(
          children: [
            SizedBox(height: pad.top),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 12, 0),
              child: Row(
                children: [
                  IconButton(tooltip: 'Voltar', onPressed: () => Navigator.maybePop(context), icon: Icon(Icons.arrow_back_rounded, color: p.ink)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _small,
                      builder: (context, on, child) => AnimatedOpacity(opacity: on ? 1 : 0, duration: const Duration(milliseconds: 160), child: child),
                      // Título comprido encolhe um pouco em vez de sair cortado.
                      child: ExcludeSemantics(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(widget.title, maxLines: 1, style: wideStyle(18, color: p.ink)),
                        ),
                      ),
                    ),
                  ),
                  ...widget.actions,
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(widget.side, 2, widget.side, 36 + (widget.footer == null ? pad.bottom : 0)),
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20 - widget.side),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(header: true, child: Text(widget.title, style: wideStyle(27, color: p.ink, height: 1.12))),
                              if (widget.intro != null) ...[
                                const SizedBox(height: 6),
                                Text(widget.intro!, style: TextStyle(fontSize: 15.5, height: 1.42, color: p.muted)),
                              ],
                            ],
                          ),
                        ),
                        if (widget.art != null) ...[const SizedBox(width: 12), widget.art!],
                      ],
                    ),
                  ),
                  ...widget.children,
                ],
              ),
            ),
            if (widget.footer != null)
              Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 12 + pad.bottom), child: SizedBox(width: double.infinity, child: widget.footer)),
          ],
        ),
      ),
    );
  }
}
