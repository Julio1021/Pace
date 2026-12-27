import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/goals.dart';
import '../../state/app_state.dart';
import 'pace_ui.dart';
import 'settings.dart';

/// Metas da semana, do mês e do ano: três raias, cada uma com um marcador de
/// onde você deveria estar hoje.
class GoalsCard extends StatelessWidget {
  const GoalsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final now = DateTime.now();
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, p) in GoalPeriod.values.indexed) ...[
            if (i > 0) const SizedBox(height: 22),
            _GoalRow(g: app.goal(p, now)),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => editGoals(context),
              child: const Text('Ajustar metas'),
            ),
          ),
        ],
      ),
    );
  }
}

class _GoalRow extends StatelessWidget {
  final GoalStatus g;
  const _GoalRow({required this.g});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final off = g.targetKm <= 0;
    final name = switch (g.period) { GoalPeriod.week => 'Esta semana', GoalPeriod.month => 'Este mês', GoalPeriod.year => 'Este ano' };
    final String hint;
    if (off) {
      hint = 'Sem meta';
    } else if (g.done) {
      hint = g.progress >= 1.2 ? 'Meta batida, com sobra' : 'Meta batida';
    } else {
      final proj = g.projectedKm;
      final need = g.period == GoalPeriod.week ? null : g.neededPerWeek;
      hint = [
        'Faltam ${Fmt.kmShort(g.leftKm * 1000)} km',
        if (need != null) '${Fmt.integer(need)} km por semana',
        if (proj != null) 'nesse ritmo, chega a ${Fmt.integer(proj)}',
      ].join(', ');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: p.ink))),
            Text(Fmt.kmShort(g.doneKm * 1000), style: numStyle(28, color: p.ink, height: 1)),
            const SizedBox(width: 5),
            Text(off ? 'km' : 'de ${Fmt.integer(g.targetKm)} km', style: TextStyle(fontSize: 14.5, color: p.muted, fontWeight: FontWeight.w500)),
          ],
        ),
        if (!off) ...[
          const SizedBox(height: 10),
          LaneBar(progress: g.progress, pacer: g.done ? null : g.elapsed, color: g.done ? PaceColors.gold : PaceColors.mint),
        ],
        const SizedBox(height: 8),
        Text(hint, style: TextStyle(fontSize: 14, height: 1.35, color: p.muted)),
      ],
    );
  }
}

/// Folha para ajustar as metas (semana, mês e ano).
Future<void> editGoals(BuildContext context) async {
  final app = context.read<AppState>();
  var w = app.profile.weeklyGoalKm;
  var m = app.profile.monthlyGoalKm;
  var y = app.profile.yearlyGoalKm;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        Widget row(String label, double v, double step, double max, void Function(double) on) => _GoalStepper(
              label: label,
              value: v,
              onMinus: v <= 0 ? null : () => set(() => on((v - step).clamp(0, max))),
              onPlus: v >= max ? null : () => set(() => on((v + step).clamp(0, max))),
            );
        return SheetBody(
          title: 'Metas',
          subtitle: 'Só as corridas contam. A meta da semana é a volta na pista do Início.',
          footer: FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingGroup(children: [
                row('Semana', w, 1, 200, (v) => w = v),
                row('Mês', m, 5, 800, (v) => m = v),
                row('Ano', y, 50, 8000, (v) => y = v),
              ]),
              if (w > 0) ...[
                const SizedBox(height: 16),
                Text('Calcular a partir da semana', style: TextStyle(fontSize: 14.5, color: Pal.of(ctx).muted)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PickPill(text: 'Mês de ${Fmt.integer((w * 4.3 / 5).round() * 5.0)} km', selected: false, onTap: () => set(() => m = (w * 4.3 / 5).round() * 5.0)),
                    PickPill(text: 'Ano de ${Fmt.integer((w * 52 / 50).round() * 50.0)} km', selected: false, onTap: () => set(() => y = (w * 52 / 50).round() * 50.0)),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    ),
  );
  if (saved == true) {
    await app.saveProfile(app.profile.copyWith(weeklyGoalKm: w, monthlyGoalKm: m, yearlyGoalKm: y));
  }
}

/// Linha com − e +; segurar repete.
class _GoalStepper extends StatefulWidget {
  final String label;
  final double value;
  final VoidCallback? onMinus, onPlus;
  const _GoalStepper({required this.label, required this.value, required this.onMinus, required this.onPlus});

  @override
  State<_GoalStepper> createState() => _GoalStepperState();
}

class _GoalStepperState extends State<_GoalStepper> {
  Timer? _t;

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Widget _btn(IconData icon, String tip, VoidCallback? Function() on) {
    final p = Pal.of(context);
    final enabled = on() != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: '$tip ${widget.label.toLowerCase()}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          on()?.call();
        },
        onLongPressStart: (_) => _t = Timer.periodic(const Duration(milliseconds: 110), (_) => on()?.call()),
        onLongPressEnd: (_) => _t?.cancel(),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(shape: BoxShape.circle, color: enabled ? p.mintSoft : p.faint),
          child: Icon(icon, color: enabled ? p.mintText : p.muted.withValues(alpha: 0.5)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final v = widget.value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 10),
      child: Row(
        children: [
          Expanded(child: Text(widget.label, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: p.ink))),
          _btn(Icons.remove_rounded, 'Diminuir', () => widget.onMinus),
          SizedBox(
            width: 92,
            child: v <= 0
                ? Text('sem meta', textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: p.muted))
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: Fmt.integer(v), style: numStyle(30, color: p.ink, height: 1)),
                      TextSpan(text: ' km', style: TextStyle(fontSize: 13.5, color: p.muted)),
                    ])),
                  ),
          ),
          _btn(Icons.add_rounded, 'Aumentar', () => widget.onPlus),
        ],
      ),
    );
  }
}
