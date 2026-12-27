import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/plans.dart';
import '../../state/app_state.dart';
import '../shell.dart';
import '../widgets/common.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import '../widgets/settings.dart';
import '../widgets/sub_page.dart';
import '../widgets/workout_shape.dart';

/// Lista de planos de treino e o plano em andamento.
class PlansScreen extends StatelessWidget {
  const PlansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final p = Pal.of(context);
    final active = app.plan?.plan == null ? null : app.plan;
    return SubPage(
      title: 'Planos de treino',
      intro: active == null
          ? 'Escolha um objetivo. O treino do dia aparece pronto na tela Correr e é marcado sozinho quando você completa.'
          : null,
      art: active == null ? const Guara(pose: GuaraPose.stretch, size: 92) : null,
      children: [
        const SizedBox(height: 18),
        if (active != null) ...[
          PlanProgressCard(active: active, onTap: () => _open(context, active.plan!)),
          const SectionTitle('Outros planos'),
        ],
        for (final plan in TrainingPlan.all)
          if (plan.id != active?.planId)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Panel(
                onTap: () => _open(context, plan),
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(plan.name, style: wideStyle(19, color: p.ink))),
                        Icon(Icons.chevron_right_rounded, color: p.muted),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text('${plan.level}, ${_length(plan)}', style: TextStyle(fontSize: 14.5, height: 1.35, color: p.muted)),
                    const SizedBox(height: 14),
                    PlanLoad(plan),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 4),
        Text('As barras mostram o quanto se corre em cada semana do plano.', style: TextStyle(fontSize: 14, height: 1.4, color: p.muted)),
      ],
    );
  }

  static String _length(TrainingPlan p) => '${p.weeks} semanas, 3 treinos por semana';

  static void _open(BuildContext context, TrainingPlan p) => Navigator.push(context, MaterialPageRoute(builder: (_) => PlanDetailScreen(plan: p)));
}

/// Cartão com o progresso do plano e o próximo treino (usado também no Início).
class PlanProgressCard extends StatelessWidget {
  final ActivePlan active;
  final VoidCallback? onTap;
  final bool showStart;

  /// Mostra o nome do plano (dispensável na página do próprio plano).
  final bool named;
  const PlanProgressCard({super.key, required this.active, this.onTap, this.showStart = true, this.named = true});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final plan = active.plan!;
    final next = active.nextIndex;
    final s = next == null ? null : plan.sessions[next];
    final total = plan.sessions.length;
    final done = active.done.length;
    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: Text(named ? plan.name : 'Treinos feitos', style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w600, color: p.ink))),
              Text('$done', style: numStyle(27, color: p.ink, height: 1)),
              Text(' de $total', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: p.muted)),
            ],
          ),
          const SizedBox(height: 9),
          LaneBar(progress: total == 0 ? 0 : done / total, height: 12),
          const SizedBox(height: 18),
          if (s == null)
            Row(
              children: [
                const Guara(pose: GuaraPose.celebrate, size: 74),
                const SizedBox(width: 12),
                Expanded(child: Text('Plano concluído. Você foi até o fim.', style: wideStyle(19, color: p.ink))),
              ],
            )
          else ...[
            Text('Semana ${s.week}, treino ${s.n}', style: TextStyle(fontSize: 14.5, height: 1.3, color: p.muted)),
            const SizedBox(height: 2),
            Text(s.title, style: wideStyle(20, color: p.ink)),
            const SizedBox(height: 14),
            WorkoutShape(s.shape, height: 46),
            const SizedBox(height: 11),
            Text(s.detail, style: TextStyle(fontSize: 15.5, height: 1.42, color: p.ink)),
            if (active.weekNow(DateTime.now()) > s.week + 1) ...[
              const SizedBox(height: 8),
              Text('Você está um pouco atrás do calendário. Tudo bem: siga no seu ritmo.', style: TextStyle(fontSize: 14.5, height: 1.4, color: p.youText)),
            ],
            if (showStart) ...[
              const SizedBox(height: 16),
              FilledButton(style: goStyle, onPressed: () => startSession(context, next!), child: const Text('Fazer este treino')),
            ],
          ],
        ],
      ),
    );
  }

  /// Carrega o treino na tela Correr.
  static void startSession(BuildContext context, int index) {
    context.read<AppState>().usePlanSession(index);
    Navigator.of(context).popUntil((r) => r.isFirst);
    HomeShell.of(context)?.go(2);
  }
}

/// Um plano: semanas, treinos, começar/encerrar, marcar como feito.
class PlanDetailScreen extends StatelessWidget {
  final TrainingPlan plan;
  const PlanDetailScreen({super.key, required this.plan});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final p = Pal.of(context);
    final active = app.plan?.planId == plan.id ? app.plan : null;
    final next = active?.nextIndex;
    final weeks = <int, List<(int, PlanSession)>>{};
    for (final (i, s) in plan.sessions.indexed) {
      weeks.putIfAbsent(s.week, () => []).add((i, s));
    }
    return SubPage(
      title: plan.name,
      intro: plan.forWho,
      footer: active == null ? FilledButton(onPressed: () => _start(context), child: const Text('Começar este plano')) : null,
      children: [
        const SizedBox(height: 20),
        if (active != null) PlanProgressCard(active: active, named: false),
        const SizedBox(height: 22),
        PlanLoad(plan, height: 58, now: active == null || next == null ? null : plan.sessions[next].week),
        const SizedBox(height: 9),
        Text(
          active == null
              ? '${plan.level}, ${PlansScreen._length(plan)}. Cada barra é uma semana.'
              : 'Cada barra é uma semana. Você começou em ${Fmt.dayMonth(active.start)} e está na semana ${active.weekNow(DateTime.now())} do calendário.',
          style: TextStyle(fontSize: 14.5, height: 1.4, color: p.muted),
        ),
        for (final w in weeks.entries) ...[
          SectionTitle(
            'Semana ${w.key}',
            trailing: active != null && w.value.every((e) => active.done.containsKey(e.$1)) ? Text('completa', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.mintText)) : null,
          ),
          SettingGroup(
            children: [
              for (final (i, s) in w.value)
                _Session(
                  s: s,
                  done: active?.done.containsKey(i) ?? false,
                  next: i == next,
                  onToggle: active == null
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          app.toggleSession(i);
                        },
                  onStart: i == next ? () => PlanProgressCard.startSession(context, i) : null,
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Text(
          'Uma corrida conta para o próximo treino quando chega a 80% do alvo. Você também pode marcar e desmarcar à mão.',
          style: TextStyle(fontSize: 14, height: 1.42, color: p.muted),
        ),
        if (active != null) ...[
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: p.bad, padding: EdgeInsets.zero),
              onPressed: () => _stop(context),
              child: const Text('Encerrar plano'),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _start(BuildContext context) async {
    final app = context.read<AppState>();
    if (app.plan != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Trocar de plano?'),
          content: Text('O plano "${app.plan!.plan?.name}" será encerrado e o progresso dele será perdido.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Trocar')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await app.startPlan(plan.id, DateTime.now());
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Plano iniciado'), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _stop(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Encerrar plano?'),
        content: const Text('Suas corridas continuam salvas; só o acompanhamento do plano é removido.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Encerrar')),
        ],
      ),
    );
    if (ok == true && context.mounted) await context.read<AppState>().stopPlan();
  }
}

/// Treino na lista da semana: marcar, o que é, e o desenho dele.
class _Session extends StatelessWidget {
  final PlanSession s;
  final bool done, next;
  final VoidCallback? onToggle, onStart;
  const _Session({required this.s, required this.done, required this.next, this.onToggle, this.onStart});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(onToggle == null ? 18 : 6, 8, 14, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onToggle != null)
            IconButton(
              tooltip: done ? 'Desmarcar' : 'Marcar como feito',
              onPressed: onToggle,
              icon: Icon(
                done ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 27,
                color: done ? p.mintBar : (next ? p.you : const Color(0xFFA9BDB4)),
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(2, 6, 0, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(s.title, style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w600, color: done ? p.muted : p.ink))),
                      const SizedBox(width: 10),
                      WorkoutShape(s.shape, width: 78, height: 26, dim: done),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(s.detail, style: TextStyle(fontSize: 14.5, height: 1.4, color: p.muted)),
                  if (onStart != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 4),
                      child: FilledButton(style: goStyle, onPressed: onStart, child: const Text('Fazer este treino')),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
