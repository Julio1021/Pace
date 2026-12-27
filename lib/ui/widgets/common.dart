import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'pace_ui.dart';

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
          art ??
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.1), shape: BoxShape.circle),
                child: Icon(icon, size: 36, color: cs.primary),
              ),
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
    final color = neutral ? cs.onSurfaceVariant : (good ? Pal.of(context).mintText : Pal.of(context).bad);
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
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: const Color(0xFFB3261E), foregroundColor: Colors.white) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return r ?? false;
}

void showSnack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}
