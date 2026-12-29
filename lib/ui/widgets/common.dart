import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../glass/glass.dart';
import '../glass/pieces.dart';

/// Título de seção.
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;

  /// Respiro acima do título.
  final double top;

  const SectionTitle(this.text, {super.key, this.trailing, this.top = 30});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(0, top, 0, 12),
      child: Row(
        children: [
          Expanded(child: Text(text, style: wideStyle(19, weight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurface))),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Estado vazio que orienta o próximo passo.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;

  /// Ilustração no lugar do ícone (ex.: o mascote).
  final Widget? art;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actions = const [],
    this.art,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          art ?? GemIcon(icon, Bloom.leaf, size: 72, round: true),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 20),
            ...actions.map((a) => Padding(padding: const EdgeInsets.only(bottom: 8), child: a)),
          ],
        ],
      ),
    );
  }
}

/// Selo de variação (+12% / −5%) com cor.
class ChangeBadge extends StatelessWidget {
  /// Acima de +100% vira multiplicador ("4×"), mais fácil de entender que "297%".
  static String _label(double r, int v) {
    if (v < 100) return '${v.abs()}%';
    final x = r + 1;
    final t = x >= 10 ? x.round().toString() : x.toStringAsFixed(1).replaceAll('.', ',').replaceAll(',0', '');
    return '$t×';
  }

  final double? ratio;
  final bool higherIsBetter;
  final String suffix;

  const ChangeBadge({super.key, required this.ratio, this.higherIsBetter = true, this.suffix = ''});

  @override
  Widget build(BuildContext context) {
    final r = ratio;
    if (r == null) return const SizedBox.shrink();
    final v = (r * 100).round();
    final good = higherIsBetter ? v > 0 : v < 0;
    final neutral = v == 0;
    final cs = Theme.of(context).colorScheme;
    final color = neutral ? cs.onSurfaceVariant : (good ? Pal.of(context).greenText : Pal.of(context).bad);
    final icon = neutral ? Icons.remove_rounded : (v > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded);
    return Semantics(
      label: neutral ? 'sem variação' : '${v > 0 ? 'subiu' : 'caiu'} ${_label(r, v)}$suffix',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 2),
          Text(_label(r, v) + suffix, style: numStyle(17, color: color, height: 1.1)),
        ],
      ),
    );
  }
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirm = 'Confirmar',
  bool destructive = false,
}) async {
  final r = await showGlass<bool>(
    context: context,
    builder: (c) => GlassDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        GemButton(
          style: destructive ? dangerStyle : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Recado de erro de um campo de número, mais abaixo que o normal: a alça do cursor
/// fica pendurada bem ali.
Widget? fieldError(BuildContext context, String? text) {
  if (text == null) return null;
  final t = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(text, style: t.textTheme.bodySmall?.copyWith(fontSize: 13.5, color: t.colorScheme.error)),
  );
}

void showSnack(BuildContext context, String msg) {
  final p = Pal.of(context);
  final bar = p.clear
      // No translúcido o aviso também é uma peça de vidro, sobre a tela desfocada.
      ? SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.transparent,
          elevation: 0,
          padding: EdgeInsets.zero,
          clipBehavior: Clip.none,
          shape: const RoundedRectangleBorder(),
          content: GlassPiece(
            spec: const GlassSpec(GlassKind.pane, radius: 20, thick: 4, tone: GlassTone.clear, over: true),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
            child: Text(msg, style: TextStyle(fontSize: 15, height: 1.35, fontWeight: FontWeight.w600, color: p.ink)),
          ),
        )
      : SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(bar);
}
