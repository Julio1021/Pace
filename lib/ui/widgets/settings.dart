import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../glass/backdrop.dart';
import '../glass/menu.dart';
import 'pace_ui.dart';

export '../glass/glass.dart';
export '../glass/pieces.dart';

/// Grupo de ajustes: um cartão de vidro com as linhas separadas por riscos.
class SettingGroup extends StatelessWidget {
  final List<Widget> children;

  /// Onde os riscos começam: junto com o texto ([gems], com uma pedra na frente).
  final double indent;
  const SettingGroup({super.key, required this.children, this.indent = 18});

  static const gems = 68.0;

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            for (final (i, c) in children.indexed) ...[
              if (i > 0) Padding(padding: EdgeInsets.only(left: indent, right: 18), child: const Groove()),
              c,
            ],
          ],
        ),
      );
}

/// Linha de ajuste ou de navegação.
class SettingRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Mostra a seta de "abre outra tela".
  final bool opens;
  final Color? color;

  /// Folga à direita, quando não é a de sempre.
  final double? end;

  const SettingRow({super.key, required this.title, this.subtitle, this.leading, this.trailing, this.onTap, this.opens = false, this.color, this.end});

  /// O que está à direita termina junto com o risco entre as linhas (18). Ícones e
  /// a chave têm folga própria; botões, a área do toque.
  double get _end => opens
      ? 10
      : switch (trailing) {
          GlassSwitch() || Icon() => 16,
          ButtonStyleButton() => 6,
          IconButton() => 3,
          GlassMenuButton() => 0,
          _ => 18,
        };

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: EdgeInsets.fromLTRB(leading is GemIcon ? 15 : 18, 11, end ?? _end, 11),
          child: Row(
            children: [
              if (leading != null) ...[leading!, SizedBox(width: leading is GemIcon ? 15 : 14)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w600, color: color ?? p.ink)),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(Fmt.tie(subtitle!), style: TextStyle(fontSize: 14, height: 1.35, color: p.muted)),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 12), trailing!],
              if (opens) ...[const SizedBox(width: 6), Icon(Icons.chevron_right_rounded, color: p.muted)],
            ],
          ),
        ),
      ),
    );
  }
}

/// Linha com liga/desliga; a linha inteira responde ao toque.
class SettingSwitch extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const SettingSwitch({super.key, required this.title, this.subtitle, this.leading, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: SettingRow(
          title: title,
          subtitle: subtitle,
          leading: leading,
          onTap: onChanged == null ? null : () => onChanged!(!value),
          trailing: GlassSwitch(value: value, onChanged: onChanged),
        ),
      );
}

/// Opção de uma escolha: valor, nome e explicação.
typedef Choice<T> = ({T value, String label, String? hint});

/// Linha que mostra o valor atual e abre a lista de opções.
class SettingChoice<T> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final T value;
  final List<Choice<T>> options;
  final ValueChanged<T> onChanged;

  const SettingChoice({super.key, required this.title, this.subtitle, this.leading, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final cur = options.where((o) => o.value == value).firstOrNull ?? options.first;
    return SettingRow(
      title: title,
      subtitle: subtitle,
      leading: leading,
      onTap: () async {
        final v = await pickChoice<T>(context, title: title, options: options, value: cur.value);
        if (v != null) onChanged(v.value);
      },
      end: 12,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: Text(cur.label, textAlign: TextAlign.end, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600, color: p.greenText)),
          ),
          const SizedBox(width: 2),
          Icon(Icons.unfold_more_rounded, size: 20, color: p.muted),
        ],
      ),
    );
  }
}

/// Folha com uma lista de opções; devolve a escolhida.
Future<Choice<T>?> pickChoice<T>(BuildContext context, {required String title, required List<Choice<T>> options, required T value}) {
  return showModalBottomSheet<Choice<T>>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      return SheetBody(
        title: title,
        child: SettingGroup(
          children: [
            for (final o in options)
              Semantics(
                selected: o.value == value,
                child: SettingRow(
                  title: o.label,
                  subtitle: o.hint,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.pop(ctx, o);
                  },
                  trailing: CheckGem(on: o.value == value),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Miolo padrão das folhas que sobem de baixo: título grande, conteúdo que
/// rola e, se houver, um botão preso no pé.
class SheetBody extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final Widget child;
  final Widget? footer;

  /// Fica preso no alto, fora da rolagem (abas, busca).
  final Widget? header;
  final double maxHeight;

  /// Puxador no alto da folha.
  final bool handle;
  const SheetBody({super.key, this.title, this.subtitle, required this.child, this.header, this.footer, this.maxHeight = 0.88, this.handle = true});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return BackdropScope(
      backdrop: Backdrop.front,
      over: true,
      rest: Alignment.bottomCenter,
      child: GlassSheet(
        padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: mq.size.height * maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (handle)
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 16, bottom: 13),
                    width: 44,
                    height: 5,
                    decoration: GlassDeco(GlassSpec.well(tone: Pal.of(context).tone, tint: Pal.of(context).clear ? const Color(0x66FFFFFF) : const Color(0x3351645D))),
                  ),
                ),
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: ScreenTitle(title!, subtitle: subtitle, size: 22),
                ),
              if (header != null) Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 4), child: header),
              Flexible(
                child: FadeEdges(
                  child: SingleChildScrollView(
                    // Sem puxador nem título, o conteúdo pendura na borda da folha.
                    padding: EdgeInsets.fromLTRB(20, handle || title != null || header != null ? 6 : 0, 20, footer == null ? 24 + mq.padding.bottom : 22),
                    child: child,
                  ),
                ),
              ),
              if (footer != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 18 + mq.padding.bottom),
                  child: footer,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fileira de cápsulas que rola de lado, de ponta a ponta da tela. A escolhida
/// entra sozinha na área visível.
class PillRow extends StatefulWidget {
  final List<({String text, bool selected, VoidCallback onTap})> items;

  /// Recuo lateral da página, que a fileira atravessa.
  final double bleed;
  const PillRow({super.key, required this.items, this.bleed = 20});

  @override
  State<PillRow> createState() => _PillRowState();
}

class _PillRowState extends State<PillRow> {
  final _scroll = ScrollController();
  final _rowKey = GlobalKey();
  final _selKey = GlobalKey();

  int get _on => widget.items.indexWhere((e) => e.selected);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(animate: false));
  }

  @override
  void didUpdateWidget(PillRow old) {
    super.didUpdateWidget(old);
    if (old.items.indexWhere((e) => e.selected) != _on || (_on >= 0 && old.items[_on].text != widget.items[_on].text)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show());
    }
  }

  void _show({bool animate = true}) {
    if (!mounted || !_scroll.hasClients) return;
    final row = _rowKey.currentContext?.findRenderObject() as RenderBox?;
    final box = _selKey.currentContext?.findRenderObject() as RenderBox?;
    if (row == null || box == null) return;
    final pos = _scroll.position;
    final x = box.localToGlobal(Offset.zero, ancestor: row).dx + widget.bleed + box.size.width / 2;
    final to = (x - pos.viewportDimension / 2).clamp(0.0, pos.maxScrollExtent);
    if (animate && motionOn(context)) {
      _scroll.animateTo(to, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
    } else {
      _scroll.jumpTo(to);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    return LayoutBuilder(
      builder: (context, c) => SizedBox(
        height: math.max(46, 20 + 18 * k),
        child: OverflowBox(
          maxWidth: c.maxWidth + widget.bleed * 2,
          minWidth: c.maxWidth + widget.bleed * 2,
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            // A fileira já vai de ponta a ponta: cortar só tiraria as sombras.
            clipBehavior: Clip.none,
            padding: EdgeInsets.symmetric(horizontal: widget.bleed),
            child: Row(
              key: _rowKey,
              children: [
                for (final (i, e) in widget.items.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  KeyedSubtree(key: i == _on ? _selKey : null, child: PickPill(text: e.text, selected: e.selected, onTap: e.onTap)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Atalho de escolha em cápsula: lâmina clara; a escolhida, cheia de menta.
class PickPill extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback onTap;

  /// Seta de "abre uma lista".
  final bool drop;
  const PickPill({super.key, required this.text, required this.selected, required this.onTap, this.drop = false});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final ink = selected ? PaceColors.onVivid : p.ink;
    return Semantics(
      button: true,
      selected: selected,
      child: GlassTap(
        spec: selected ? GlassSpec.gem(p.chosen, tone: p.tone) : GlassSpec.blade(thick: 3, tone: p.tone),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 48),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 10, drop ? 10 : 16, 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(child: Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.15, fontWeight: selected ? FontWeight.w700 : FontWeight.w600, color: ink))),
                if (drop) ...[const SizedBox(width: 3), Icon(Icons.expand_more_rounded, size: 20, color: ink)],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
