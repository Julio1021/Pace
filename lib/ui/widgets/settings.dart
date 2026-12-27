import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import 'pace_ui.dart';

/// Grupo de ajustes: uma folha branca com as linhas separadas por fios.
class SettingGroup extends StatelessWidget {
  final List<Widget> children;
  const SettingGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            for (final (i, c) in children.indexed) ...[
              if (i > 0) const Divider(height: 1, indent: 18, endIndent: 18),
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

  const SettingRow({super.key, required this.title, this.subtitle, this.leading, this.trailing, this.onTap, this.opens = false, this.color});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 11, 14, 11),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 14)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w600, color: color ?? p.ink)),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle!, style: TextStyle(fontSize: 14, height: 1.35, color: p.muted)),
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
  final bool value;
  final ValueChanged<bool>? onChanged;
  const SettingSwitch({super.key, required this.title, this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: SettingRow(
          title: title,
          subtitle: subtitle,
          onTap: onChanged == null ? null : () => onChanged!(!value),
          trailing: Switch(value: value, onChanged: onChanged),
        ),
      );
}

/// Opção de uma escolha: valor, nome e explicação.
typedef Choice<T> = ({T value, String label, String? hint});

/// Linha que mostra o valor atual e abre a lista de opções.
class SettingChoice<T> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final T value;
  final List<Choice<T>> options;
  final ValueChanged<T> onChanged;

  const SettingChoice({super.key, required this.title, this.subtitle, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final cur = options.where((o) => o.value == value).firstOrNull ?? options.first;
    return SettingRow(
      title: title,
      subtitle: subtitle,
      onTap: () async {
        final v = await pickChoice<T>(context, title: title, options: options, value: cur.value);
        if (v != null) onChanged(v.value);
      },
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: Text(cur.label, textAlign: TextAlign.end, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600, color: p.mintText)),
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
      final p = Pal.of(ctx);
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
                  trailing: o.value == value
                      ? Icon(Icons.check_circle_rounded, color: p.mintBar)
                      : Icon(Icons.circle_outlined, color: p.border),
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
    final p = Pal.of(context);
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: mq.size.height * maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (handle) Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 14),
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: p.dark ? const Color(0xFF48695D) : const Color(0xFFB9C9C3), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: ScreenTitle(title!, subtitle: subtitle, size: 22),
              ),
            if (header != null) Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 6), child: header),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 0, 20, footer == null ? 20 + mq.padding.bottom : 16),
                child: child,
              ),
            ),
            if (footer != null)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + mq.padding.bottom),
                child: footer,
              ),
          ],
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

/// Atalho de escolha em cápsula.
class PickPill extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback onTap;
  const PickPill({super.key, required this.text, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final on = p.dark ? PaceColors.mintBright : PaceColors.mintInk;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? on : p.card,
        shape: StadiumBorder(side: BorderSide(color: selected ? on : (p.dark ? const Color(0xFF48695D) : const Color(0xFFC9D7D1)), width: 1.2)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
              child: Center(
                widthFactor: 1,
                child: Text(
                  text,
                  style: TextStyle(fontSize: 14.5, height: 1.15, fontWeight: selected ? FontWeight.w700 : FontWeight.w600, color: selected ? (p.dark ? PaceColors.bgDark : Colors.white) : p.ink),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
