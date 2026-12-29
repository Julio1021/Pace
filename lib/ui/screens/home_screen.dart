import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/coach.dart';
import '../../domain/home_widget_data.dart';
import '../../domain/models.dart';
import '../../domain/stats.dart';
import '../../domain/year_review.dart';
import '../../services/weather.dart';
import '../../state/app_state.dart';
import '../shell.dart';
import '../widgets/common.dart';
import '../widgets/goals_card.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import '../widgets/route_widgets.dart';
import '../widgets/scene_scroll.dart';
import '../widgets/week_road.dart';
import '../world/sky_now.dart';
import 'activity_detail_screen.dart';
import 'import_screen.dart';
import 'plans_screen.dart';
import 'year_review_screen.dart';

/// Início: a trilha do lago na hora de agora, com a semana virando um caminho da
/// placa da entrada até a chegada; por baixo, uma folha com a semana, o mês e o
/// último treino.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  /// Permite fixar o horário nas prints de teste.
  static DateTime Function() clock = DateTime.now;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scene = GlobalKey<WeekRoadState>();

  /// A folha e os dias da semana nela: no vidro translúcido, as vitórias-régias do lago
  /// ficam nos dias sem corrida.
  final _paper = GlobalKey(), _days = GlobalKey();
  double? _shelf;

  void _measure() {
    RenderBox? box(GlobalKey k) => switch (k.currentContext?.findRenderObject()) { final RenderBox b when b.attached && b.hasSize => b, _ => null };
    if (!mounted) return;
    final paper = box(_paper), days = box(_days);
    final at = paper == null || days == null ? null : days.localToGlobal(Offset(0, days.size.height), ancestor: paper).dy - _WeekBars.names(context);
    if (at == _shelf || (at != null && _shelf != null && (at - _shelf!).abs() < 0.5)) return;
    setState(() => _shelf = at);
  }

  static String _greeting(DateTime now) {
    if (now.hour >= 4 && now.hour < 12) return 'Bom dia';
    if (now.hour >= 12 && now.hour < 18) return 'Boa tarde';
    return 'Boa noite';
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final now = HomeScreen.clock();
    final first = app.profile.name.trim().split(' ').first;
    final week = app.weekStats(now);
    final goal = app.profile.weeklyGoalKm;
    final mood = _Mood.of(app, now, first);
    final from = Periods.weekStart(now);
    final runs = Periods.between(app.activities, from, DateTime(from.year, from.month, from.day + 7)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final sky = skyNow(app, now).sky;
    final clear = Pal.of(context).clear;

    return Scaffold(
      body: LayoutBuilder(builder: (context, c) {
        final layout = WeekRoadLayout(c.maxWidth, MediaQuery.paddingOf(context).top), shelf = _shelf;
        if (clear) WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
        return SceneScroll(
          sky: sky,
          sceneHeight: layout.height,
          sheetTop: layout.sheetTop,
          onRefresh: app.reload,
          onTapScene: (at) => _scene.currentState?.tapAt(at),
          scene: WeekRoad(
            key: _scene,
            sky: sky,
            layout: layout,
            depth: SceneScroll.depth(context, layout.height),
            pads: !clear
                ? const []
                : layout.pads(
                    shelf: layout.sheetTop + (shelf == null ? 176 : 26 + shelf),
                    week: shelf != null,
                    text: MediaQuery.textScalerOf(context).scale(10) / 10,
                    busy: {for (final a in runs) a.start.toLocal().weekday - 1},
                  ),
            km: week.distanceM / 1000,
            goalKm: goal,
            pose: mood.pose,
            format: (v) => v < 0.05 ? '0' : Fmt.km(v * 1000, decimals: 1),
            caption: goal > 0 ? 'de ${Fmt.kmShort(goal * 1000)} km' : 'km',
            lines: mood.lines,
            action: mood.callsToRun ? 'Correr agora' : null,
            onAction: mood.callsToRun ? () => HomeShell.of(context)?.go(2) : null,
          ),
          header: Padding(
            padding: EdgeInsets.fromLTRB(20, layout.topPad + 14, 20, 0),
            child: _Greeting(
              date: Fmt.weekdayDate(now.toUtc()),
              text: first.isEmpty ? _greeting(now) : '${_greeting(now)}, $first',
              weather: app.weather,
            ),
          ),
          sheet: KeyedSubtree(key: _paper, child: app.allActivities.isEmpty ? const _FirstRun() : _Sheet(app: app, now: now, runs: runs, week: week, days: _days)),
        );
      }),
    );
  }
}

/// Data, saudação e a temperatura de agora, sobre o céu.
class _Greeting extends StatelessWidget {
  final String date, text;
  final WeatherNow? weather;
  const _Greeting({required this.date, required this.text, required this.weather});

  @override
  Widget build(BuildContext context) {
    final w = weather;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(date, style: const TextStyle(fontSize: 14.5, height: 1.25, fontWeight: FontWeight.w500, color: Colors.white)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(text, maxLines: 1, style: wideStyle(26, color: Colors.white)),
              ),
            ],
          ),
        ),
        if (w != null) ...[
          const SizedBox(width: 14),
          Semantics(
            label: 'Tempo agora: ${w.label}, ${w.tempC.round()} graus',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${w.tempC.round()}°', style: numStyle(34, color: Colors.white, height: 1)),
                Text(w.label, style: const TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w500, color: Colors.white)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Como o Guará está agora, e o que ele diz quando é tocado.
class _Mood {
  final GuaraPose pose;
  final List<String> lines;
  final bool callsToRun;
  const _Mood(this.pose, this.lines, {this.callsToRun = false});

  static _Mood of(AppState app, DateTime now, String first) {
    final h = now.hour;
    final goal = app.profile.weeklyGoalKm;
    final week = app.weekStats(now);
    final met = goal > 0 && week.distanceM / 1000 >= goal;
    final last = app.activities.isEmpty ? null : app.activities.first;
    final days = last == null ? 0 : now.toUtc().difference(last.start).inDays;
    final name = first.isEmpty ? '' : ', $first';
    if (last == null) {
      return _Mood(GuaraPose.ready, ['Prontos$name? A primeira corrida é nossa!', 'Comece leve: dá para conversar correndo.'], callsToRun: true);
    }
    if (h >= 22 || h < 4) {
      return const _Mood(GuaraPose.sleep, [
        'Zzz… descanso também é treino.',
        'Amanhã a gente corre!',
        'Dormir bem deixa o ritmo mais leve.',
      ]);
    }
    if (met) {
      return const _Mood(GuaraPose.celebrate, [
        'Meta da semana batida! Que semana!',
        'Você mandou muito bem.',
        'Agora é manter o ritmo, sem exagero.',
      ]);
    }
    if (days >= 3) {
      return _Mood(
        GuaraPose.ready,
        ['$days dias sem correr… bora?', 'Só 20 minutinhos já valem!', 'Seu tênis está com saudade.'],
        callsToRun: true,
      );
    }
    return _Mood(week.count == 0 ? GuaraPose.ready : GuaraPose.idle, [
      'Oi$name! Bora correr hoje?',
      ...CoachPhrases.daily.take(6),
    ]);
  }
}

class _FirstRun extends StatelessWidget {
  const _FirstRun();

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, c) {
          final title = wideStyle(22, color: p.ink);
          return Text(balanceLines('Sua primeira corrida começa aqui', title, c.maxWidth, MediaQuery.textScalerOf(context)), style: title);
        }),
        const SizedBox(height: 8),
        Text(
          'Grave uma corrida com o GPS ou traga seu histórico de outros apps (.tcx ou .gpx).',
          style: TextStyle(fontSize: 16, height: 1.4, color: p.muted),
        ),
        const SizedBox(height: 22),
        GemButton(style: goStyle, onPressed: () => HomeShell.of(context)?.go(2), child: const Text('Correr agora')),
        const SizedBox(height: 10),
        BladeButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ImportScreen())),
          child: const Text('Importar histórico'),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PlansScreen())),
          child: const Text('Seguir um plano de treino'),
        ),
      ],
    );
  }
}

class _Sheet extends StatelessWidget {
  final AppState app;
  final DateTime now;
  final List<Activity> runs;
  final PeriodStats week;
  final Key days;
  const _Sheet({required this.app, required this.now, required this.runs, required this.week, required this.days});

  void _open(BuildContext context, Activity a) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityDetailScreen(activityId: a.id!)));

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final reviewYear = now.month == 12 ? now.year : now.year - 1;
    final showReview = (now.month == 12 || now.month == 1) && YearReview.years(app.allActivities).contains(reviewYear);
    final plan = app.plan;
    final prev = app.lastWeekSameSpan(now);
    final recent = app.allActivities.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GoalSentence(app: app, now: now, km: week.distanceM / 1000),
        const SizedBox(height: 18),
        _WeekBars(key: days, now: now, runs: runs, onTap: (a) => _open(context, a)),
        const SizedBox(height: 14),
        Text(
          [
            if (week.count == 0) 'Nenhuma corrida nesta semana ainda.' else '${Fmt.cap(Fmt.countWord(week.count))} ${week.count == 1 ? 'corrida' : 'corridas'} em ${Fmt.durationLong(week.movingSec)}.',
            if (prev.distanceM > 0) 'Na semana passada, até aqui, eram ${Fmt.kmShort(prev.distanceM)} km.',
          ].join(' '),
          style: TextStyle(fontSize: 14.5, height: 1.4, color: p.muted),
        ),
        if (showReview) ...[
          const SizedBox(height: 26),
          YearReviewBanner(year: reviewYear),
        ],
        if (plan?.plan != null && !plan!.finished) ...[
          const SectionTitle('Seu plano'),
          PlanProgressCard(
            active: plan,
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PlanDetailScreen(plan: plan.plan!))),
          ),
        ],
        SectionTitle(recent.isBike ? 'Último pedal' : 'Última corrida'),
        LastRunCard(a: recent, now: now, longest: !recent.isBike && app.activities.length > 1 && recent.distanceM >= app.lifetime.longestM - 0.5, onTap: () => _open(context, recent)),
        const SizedBox(height: 28),
        _MonthFigures(app: app, now: now),
      ],
    );
  }
}

/// O que falta para chegar à meta, dito como um treinador diria.
class _GoalSentence extends StatelessWidget {
  final AppState app;
  final DateTime now;
  final double km;
  const _GoalSentence({required this.app, required this.now, required this.km});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final goal = app.profile.weeklyGoalKm;
    final left = goal - km;
    final days = 8 - now.weekday; // contando hoje
    final String lead, rest;
    if (goal <= 0) {
      lead = 'Sem meta para a semana.';
      rest = 'Toque para escolher até onde o caminho vai.';
    } else if (left <= 0.049) {
      lead = 'Meta da semana batida.';
      final over = km - goal;
      rest = over >= 0.1 ? 'Você passou ${Fmt.kmShort(over * 1000)} km da linha de chegada.' : 'Chegou na medida.';
    } else {
      lead = 'Faltam ${Fmt.kmShort(left * 1000)} km.';
      // Quantas corridas do seu tamanho habitual fecham a semana.
      final last = app.activities.take(8).toList();
      final typical = last.isEmpty ? 5.0 : last.fold<double>(0, (s, a) => s + a.distanceM) / last.length / 1000;
      final n = math.max(1, (left / math.max(typical, 1.0)).round());
      if (n <= days) {
        rest = n == 1
            ? 'Uma corrida ${days == 1 ? 'hoje ' : ''}fecha a semana.'
            : '${Fmt.cap(Fmt.countWord(n))} corridas de ${Fmt.kmShort(left / n * 1000)} km fecham a semana.';
      } else if (days == 1) {
        rest = 'Hoje é o último dia da semana.';
      } else {
        rest = 'Restam ${days == 2 ? 'dois' : Fmt.countWord(days)} dias na semana.';
      }
    }
    return Semantics(
      button: true,
      hint: 'Ajustar metas',
      child: InkWell(
        onTap: () => editGoals(context),
        borderRadius: BorderRadius.circular(Radii.tile),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '$lead ', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: Fmt.tie(rest)),
                ]),
                style: TextStyle(fontSize: 18, height: 1.36, color: p.ink),
              ),
            ),
            const SizedBox(width: 12),
            Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.edit_rounded, size: 20, color: p.muted)),
          ],
        ),
      ),
    );
  }
}

/// Os sete dias da semana; o dia de hoje em laranja.
class _WeekBars extends StatelessWidget {
  final DateTime now;
  final List<Activity> runs;
  final void Function(Activity) onTap;
  const _WeekBars({super.key, required this.now, required this.runs, required this.onTap});

  static const _names = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];

  /// Altura dos nomes dos dias, embaixo das calhas.
  static double names(BuildContext context) => 7 + 1.2 * MediaQuery.textScalerOf(context).scale(13);

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final by = List.generate(7, (_) => <Activity>[]);
    for (final a in runs) {
      by[a.start.toLocal().weekday - 1].add(a);
    }
    final km = [for (final d in by) d.fold<double>(0, (s, a) => s + a.distanceM / 1000)];
    final top = math.max(8.0, km.reduce(math.max));
    const tall = 72.0;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 7; i++) ...[
          if (i > 0) const SizedBox(width: 7),
          Expanded(
            child: Builder(builder: (context) {
              final today = i == now.weekday - 1;
              final has = km[i] > 0;
              final col = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (has)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(Fmt.kmShort(km[i] * 1000), maxLines: 1, style: numStyle(19, color: today ? p.youText : p.ink, height: 1.1)),
                    ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: has ? 16 + (tall - 16) * km[i] / top : 7,
                    width: double.infinity,
                    child: has ? Gel(color: today ? PaceColors.go : PaceColors.mint) : (today ? const Gel(color: PaceColors.go, radius: 4) : const Gel(color: null, radius: 4)),
                  ),
                  const SizedBox(height: 7),
                  Text(_names[i],
                      maxLines: 1,
                      style: TextStyle(fontSize: 13, height: 1.2, fontWeight: today ? FontWeight.w700 : FontWeight.w500, color: today ? p.youText : p.muted)),
                ],
              );
              if (!has) return Semantics(label: '${_names[i]}: sem corrida', excludeSemantics: true, child: col);
              return Semantics(
                button: true,
                label: '${_names[i]}: ${Fmt.kmShort(km[i] * 1000)} km',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(by[i].reduce((a, b) => a.distanceM >= b.distanceM ? a : b)),
                  child: col,
                ),
              );
            }),
          ),
        ],
      ],
    );
    // No translúcido o vão dos dias sem corrida é uma janela para o lago: tem sempre a
    // mesma altura, até numa semana que ainda não começou.
    if (!p.clear) return row;
    return ConstrainedBox(constraints: BoxConstraints(minHeight: tall + 25 + names(context)), child: Align(alignment: Alignment.bottomCenter, heightFactor: 1, child: row));
  }
}

/// Três números que o caminho e o último treino não mostram.
class _MonthFigures extends StatelessWidget {
  final AppState app;
  final DateTime now;
  const _MonthFigures({required this.app, required this.now});

  @override
  Widget build(BuildContext context) {
    final runs = app.activities;
    final to = now.add(const Duration(days: 1));
    final month = PeriodStats.of(Periods.between(runs, Periods.monthStart(now), to));
    final last30 = PeriodStats.of(Periods.between(runs, Periods.dayStart(now).subtract(const Duration(days: 29)), to));
    final weeks = HomeWidgetData.streakWeeks(runs, now);
    return FigureRow(
      children: [
        Figure(value: Fmt.km(month.distanceM, decimals: 1), label: 'km em ${Fmt.month(now)}'),
        Figure(value: Fmt.pace(last30.avgPace), label: 'por km, em 30 dias'),
        Figure(value: Fmt.integer(weeks), label: weeks == 1 ? 'semana correndo' : 'semanas seguidas'),
      ],
    );
  }
}

/// O treino mais recente: distância de placar e o desenho do percurso.
class LastRunCard extends StatelessWidget {
  final Activity a;
  final DateTime now;
  final bool longest;
  final VoidCallback onTap;
  const LastRunCard({super.key, required this.a, required this.now, required this.onTap, this.longest = false});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final big = MediaQuery.textScalerOf(context).scale(10) > 11.5;
    return Panel(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${Fmt.day(a.start, now)}, ${Fmt.time(a.start)}', style: TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w600, color: p.ink)),
                    Text(a.type, style: TextStyle(fontSize: 14.5, height: 1.35, color: p.muted)),
                    SizedBox(height: big ? 10 : 18),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(Fmt.km(a.distanceM), style: numStyle(72, color: p.ink, height: 0.95)),
                          const SizedBox(width: 6),
                          Text('km', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: p.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (a.previewPoints.length > 1)
                SizedBox(
                  width: big ? 104 : 124,
                  height: big ? 104 : 124,
                  child: CustomPaint(painter: RoutePainter(a.previewPoints, PaceColors.mint, 4.5, pad: 10, ends: true, lifted: true)),
                ),
            ],
          ),
          if (longest) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.emoji_events_rounded, size: 19, color: PaceColors.you),
                const SizedBox(width: 6),
                Expanded(child: Text('Sua corrida mais longa até hoje', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.youText))),
              ],
            ),
          ],
          const SizedBox(height: 16),
          FigureRow(
            children: [
              Figure(value: Fmt.duration(a.movingSec), label: 'tempo', size: 28),
              a.isBike ? Figure(value: Fmt.kmh(a.kmh), label: 'km/h', size: 28) : Figure(value: Fmt.pace(a.paceSecPerKm), label: 'por km', size: 28),
              if (a.elevGain >= 1)
                Figure(value: Fmt.integer(a.elevGain), label: 'm de subida', size: 28)
              else
                Figure(value: a.calories == null ? '–' : Fmt.integer(a.calories!), label: 'kcal', size: 28),
            ],
          ),
        ],
      ),
    );
  }
}
