import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/achievements.dart';
import '../../domain/models.dart';
import '../../state/app_state.dart';
import '../widgets/achievement_widgets.dart';
import '../widgets/medal_rack.dart';
import '../widgets/pace_ui.dart';
import '../widgets/settings.dart';
import '../widgets/sub_page.dart';
import 'activity_detail_screen.dart';

/// Medalhas: um porta-medalhas por grupo, com o lugar vazio das que faltam.
class AchievementsScreen extends StatelessWidget {
  const AchievementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final p = Pal.of(context);
    final all = app.badges;
    final got = all.where((b) => b.unlocked).length;
    // A mais perto de sair: a que tem mais caminho andado.
    final next = ([for (final b in all) if (!b.unlocked && b.progress > 0) b]..sort((a, b) => b.progress.compareTo(a.progress))).firstOrNull;
    return SubPage(
      title: 'Medalhas',
      side: 0,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  CountUp(value: got.toDouble(), format: (v) => '${v.round()}', style: numStyle(84, color: p.ink, height: 1), ms: 900),
                  const SizedBox(width: 9),
                  Text('de ${all.length}', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: p.muted)),
                ],
              ),
              const SizedBox(height: 4),
              if (got == all.length)
                Text('Coleção completa. Não falta nenhuma.', style: TextStyle(fontSize: 16, height: 1.4, color: p.ink))
              else if (next != null)
                InkWell(
                  borderRadius: BorderRadius.circular(Radii.small),
                  onTap: () => _details(context, next),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(children: [
                            const TextSpan(text: 'A mais perto de sair é '),
                            TextSpan(text: next.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                            if (next.progressText != null) TextSpan(text: ': ${next.progressText!.replaceFirst('Seu melhor', 'seu melhor')}.', style: TextStyle(color: p.muted)),
                          ]),
                          style: TextStyle(fontSize: 16, height: 1.4, color: p.ink),
                        ),
                        const SizedBox(height: 9),
                        LaneBar(progress: next.progress, height: 12),
                      ],
                    ),
                  ),
                )
              else
                Text('Corra para pendurar a primeira.', style: TextStyle(fontSize: 16, height: 1.4, color: p.muted)),
            ],
          ),
        ),
        for (final g in BadgeGroup.values) ...[
          const SizedBox(height: 22),
          MedalRail(title: _names[g]!, items: [for (final b in all) if (b.group == g) b], onTap: (b) => _details(context, b)),
        ],
      ],
    );
  }

  static const _names = {
    BadgeGroup.firsts: 'Primeiros passos',
    BadgeGroup.distance: 'Distâncias',
    BadgeGroup.volume: 'Quilometragem',
    BadgeGroup.habit: 'Constância',
    BadgeGroup.speed: 'Velocidade',
  };

  static void _details(BuildContext context, Achievement b) {
    final app = context.read<AppState>();
    final run = b.activityId == null ? null : app.allActivities.where((a) => a.id == b.activityId).firstOrNull;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final p = Pal.of(ctx);
        return SheetBody(
          handle: false,
          footer: b.unlocked && run != null
              ? FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityDetailScreen(activityId: run.id!)));
                  },
                  child: const Text('Ver a corrida'),
                )
              : null,
          child: Column(
            children: [
              MedalCoin(badge: b, back: _engraving(app.profile, b, run)),
              const SizedBox(height: 18),
              Text(b.title, textAlign: TextAlign.center, style: wideStyle(24, color: p.ink)),
              const SizedBox(height: 6),
              Text(b.description, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.4, color: p.ink)),
              const SizedBox(height: 6),
              if (b.unlocked)
                Text('Conquistada em ${Fmt.date(b.unlockedAt!)}\nGire a medalha para ver as costas', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.4, color: p.muted))
              else ...[
                const SizedBox(height: 10),
                LaneBar(progress: b.progress),
                const SizedBox(height: 8),
                Text(b.progressText ?? 'Ainda não conquistada', style: TextStyle(fontSize: 15, height: 1.4, color: p.muted)),
              ],
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  /// O que vai gravado nas costas.
  static List<String> _engraving(UserProfile who, Achievement b, Activity? run) {
    final d = b.unlockedAt?.toLocal();
    if (d == null) return const [];
    return [
      who.name.trim().split(RegExp(r'\s+')).take(2).join(' '),
      run == null ? '${d.year}' : '${Fmt.km(run.distanceM)} km',
      if (run != null) Fmt.duration(run.movingSec),
      '${d.day} ${Fmt.monthShort(d).toLowerCase()} ${d.year}',
    ];
  }
}
