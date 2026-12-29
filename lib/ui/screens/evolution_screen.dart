import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';
import '../../domain/stats.dart';
import '../../domain/year_review.dart';
import '../../state/app_state.dart';
import '../shell.dart';
import '../widgets/achievement_widgets.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/goals_card.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import '../widgets/scene_scroll.dart';
import '../widgets/settings.dart';
import '../world/scene_rise.dart';
import '../world/sky_now.dart';
import '../world/world_paint.dart';
import '../world/world_scene.dart';
import '../world/year_range.dart';
import 'achievements_screen.dart';
import 'plans_screen.dart';
import 'records_screen.dart';
import 'year_review_screen.dart';

enum EvoPeriod { d7, d30, d90, m12, year, all }

/// Evolução: tudo o que você já correu vira uma serra, um ano por cadeia de
/// montanhas; na folha, o período escolhido em números.
class EvolutionScreen extends StatefulWidget {
  const EvolutionScreen({super.key});

  @override
  State<EvolutionScreen> createState() => _EvolutionScreenState();
}

class _EvolutionScreenState extends State<EvolutionScreen> {
  EvoPeriod _p = EvoPeriod.d30;
  int _year = DateTime.now().year;
  Sport _sport = Sport.run;

  final _range = GlobalKey<YearRangeState>();
  YearRidges? _ridges;
  Object? _ridgesKey;

  static const _labels = {
    EvoPeriod.d7: '7 dias',
    EvoPeriod.d30: '30 dias',
    EvoPeriod.d90: '90 dias',
    EvoPeriod.m12: '12 meses',
    EvoPeriod.year: 'Ano',
    EvoPeriod.all: 'Tudo',
  };

  /// Só refaz a serra quando os treinos mudam.
  YearRidges _ridgesFor(List<Activity> acts, DateTime now) {
    final key = (_sport, acts.length, acts.isEmpty ? 0 : acts.first.id, acts.fold<double>(0, (s, a) => s + a.distanceM).round(), now.year);
    if (_ridges == null || _ridgesKey != key) {
      _ridgesKey = key;
      _ridges = YearRidges.of(acts, now);
    }
    return _ridges!;
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.rides.isEmpty) _sport = Sport.run;
    final bike = _sport == Sport.bike;
    final acts = app.listFor(_sport);
    final life = PeriodStats.of(acts);
    final now = DateTime.now();
    final sky = skyNow(app, now).sky;
    final ridges = _ridgesFor(acts, now);
    final selected = switch (_p) { EvoPeriod.year => _year, EvoPeriod.all => 0, _ => now.year };

    return Scaffold(
      body: LayoutBuilder(builder: (context, c) {
        final k = MediaQuery.textScalerOf(context).scale(10) / 10;
        final layout = YearRangeLayout(
          width: c.maxWidth,
          topPad: MediaQuery.paddingOf(context).top,
          years: ridges.years.length,
          text: 14 + 33 * k + 6 + 92 + 4 + 22 * k,
        );
        final body = Offset(c.maxWidth * 0.84, layout.topPad + 104 * layout.k), depth = SceneScroll.depth(context, layout.height);
        // O céu fica um pouco para trás quando a serra sobe: o sol vai descendo atrás dela.
        Widget above(Widget child) => Positioned(top: 0, left: 0, right: 0, height: layout.height, child: UpperScene(child: Lag(by: 0.38, child: child)));
        return SceneScroll(
          sky: sky,
          sceneHeight: layout.height,
          sheetTop: layout.sheetTop,
          onRefresh: app.reload,
          onTapScene: (at) => _range.currentState?.pick(at),
          scene: SizedBox(
            height: depth ?? layout.height,
            child: Stack(
              children: [
                above(StillScene(sceneKey: (skyKey(sky), layout.horizon.round()), paint: (g, s) => paintSky(g, s, layout.horizon, sky, body: body))),
                above(LivingSky(info: sky, horizon: layout.horizon, birds: false, puffs: false)),
                Positioned.fill(
                  child: YearRange(
                    key: _range,
                    data: ridges,
                    layout: layout,
                    sky: sky,
                    depth: depth,
                    body: body,
                    selected: selected,
                    onSelect: (y) => setState(() {
                      _p = EvoPeriod.year;
                      _year = y;
                    }),
                  ),
                ),
              ],
            ),
          ),
          header: Padding(
            padding: EdgeInsets.fromLTRB(20, layout.topPad + 14, 20, 0),
            child: _Header(life: life, since: acts.isEmpty ? null : acts.last.start.toLocal(), sport: _sport, both: app.rides.isNotEmpty, onSport: (s) => setState(() => _sport = s)),
          ),
          sheet: app.allActivities.isEmpty ? const _Empty() : _sheet(app, acts, now, bike),
        );
      }),
    );
  }

  Widget _sheet(AppState app, List<Activity> acts, DateTime now, bool bike) {
    final p = Pal.of(context);
    final today = DateTime(now.year, now.month, now.day);
    final end = today.add(const Duration(days: 1));

    DateTime start;
    var stop = end;
    DateTime? prevStart;
    Bucket bucket;
    switch (_p) {
      case EvoPeriod.d7:
        start = today.subtract(const Duration(days: 6));
        bucket = Bucket.day;
      case EvoPeriod.d30:
        start = today.subtract(const Duration(days: 29));
        bucket = Bucket.week;
      case EvoPeriod.d90:
        start = today.subtract(const Duration(days: 89));
        bucket = Bucket.week;
      case EvoPeriod.m12:
        start = DateTime(now.year - 1, now.month + 1);
        bucket = Bucket.month;
      case EvoPeriod.year:
        start = DateTime(_year);
        final yEnd = DateTime(_year + 1);
        stop = yEnd.isBefore(end) ? yEnd : end;
        prevStart = DateTime(_year - 1);
        bucket = Bucket.month;
      case EvoPeriod.all:
        final first = acts.isEmpty ? today : acts.last.start.toLocal();
        // Muitos anos: uma barra por ano; senão, por mês.
        final months = (now.year - first.year) * 12 + now.month - first.month + 1;
        bucket = months > 30 ? Bucket.year : Bucket.month;
        start = bucket == Bucket.year ? DateTime(first.year) : DateTime(first.year, first.month);
    }
    final span = stop.difference(start);
    final cur = PeriodStats.of(Periods.between(acts, start, stop));
    final prev = _p == EvoPeriod.all
        ? null
        : _p == EvoPeriod.year
            // Ano anterior até o mesmo dia (comparação justa no ano em curso).
            ? PeriodStats.of(Periods.between(acts, prevStart!, _year == now.year ? DateTime(_year - 1, stop.month, stop.day) : DateTime(_year)))
            : PeriodStats.of(Periods.between(acts, start.subtract(span), start));
    final buckets = kmBuckets(acts, start, bucket == Bucket.month && _p == EvoPeriod.year ? DateTime(_year + 1) : stop, bucket);
    final data = [
      for (final b in buckets)
        (
          label: switch (bucket) {
            Bucket.day => Fmt.weekdayShort(b.start).toLowerCase(),
            Bucket.week => Fmt.dayMonth(b.start),
            Bucket.month => buckets.length > 14 ? '${Fmt.monthShort(b.start).toLowerCase()} ${b.start.year % 100}' : Fmt.monthShort(b.start).toLowerCase(),
            Bucket.year => '${b.start.year}',
          },
          km: b.km,
        ),
    ];
    final every = bucket == Bucket.year ? (data.length > 8 ? 2 : 1) : (data.length <= 13 ? 1 : (data.length / 6).ceil());
    final before = switch (_p) {
      EvoPeriod.all => null,
      EvoPeriod.year => _year == now.year ? 'Em ${_year - 1}, até o mesmo dia, foram' : 'Em ${_year - 1} foram',
      EvoPeriod.m12 => 'Nos 12 meses anteriores foram',
      _ => 'Nos ${_labels[_p]} anteriores foram',
    };
    final years = {now.year, for (final a in acts) a.start.toLocal().year}.toList()..sort((a, b) => b.compareTo(a));
    final review = YearReview.years(app.allActivities);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PillRow(
          items: [
            for (final e in _labels.entries)
              (
                text: e.key == EvoPeriod.year && _p == EvoPeriod.year ? '$_year' : e.value,
                selected: _p == e.key,
                onTap: () => e.key == EvoPeriod.year ? _pickYear(years) : setState(() => _p = e.key),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(Fmt.km(cur.distanceM, decimals: cur.distanceM >= 1000000 ? 0 : 1), style: numStyle(66, color: p.ink, height: 1)),
                    const SizedBox(width: 7),
                    Text('km', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: p.muted)),
                  ],
                ),
              ),
            ),
            if (prev != null) ...[
              const SizedBox(width: 14),
              Padding(padding: const EdgeInsets.only(bottom: 11), child: ChangeBadge(ratio: Periods.change(cur.distanceM, prev.distanceM))),
            ],
          ],
        ),
        if (before != null)
          Text('$before ${Fmt.kmShort(prev!.distanceM)} km.', style: TextStyle(fontSize: 15, height: 1.4, color: p.muted)),
        const SizedBox(height: 14),
        KmBars(data: data, labelEvery: every),
        const SizedBox(height: 6),
        Text(
          switch (bucket) {
            Bucket.day => 'Quilômetros por dia',
            Bucket.week => 'Quilômetros por semana, de segunda a domingo',
            Bucket.month => 'Quilômetros por mês',
            Bucket.year => 'Quilômetros por ano',
          },
          style: TextStyle(fontSize: 13.5, height: 1.3, color: p.muted),
        ),
        const SectionTitle('No período'),
        _CmpGrid(rows: _compare(cur, prev, bike)),
        const SectionTitle('Marcas e planos'),
        _Doors(app: app),
        const SectionTitle('Metas'),
        const GoalsCard(),
        if (review.isNotEmpty) ...[
          const SizedBox(height: 26),
          Builder(builder: (context) {
            final y = defaultReviewYear(now, review);
            return YearReviewBanner(year: y, otherYears: [for (final o in review) if (o != y) o]);
          }),
        ],
        SectionTitle(bike ? 'Seis meses de pedal' : 'Seis meses de corrida'),
        YearMosaic(kmByDay: _kmByDay(acts), today: now, weeks: 26),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: Text('Cada quadrado é um dia', style: TextStyle(fontSize: 13.5, color: p.muted))),
            Text('menos', style: TextStyle(fontSize: 13.5, color: p.muted)),
            for (final c in [p.faint, p.greenMid, p.greenStep, p.green])
              Container(
                width: 13,
                height: 13,
                margin: const EdgeInsets.only(left: 5),
                decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
              ),
            const SizedBox(width: 6),
            Text('mais', style: TextStyle(fontSize: 13.5, color: p.muted)),
          ],
        ),
      ],
    );
  }

  Future<void> _pickYear(List<int> years) async {
    final v = await pickChoice<int>(
      context,
      title: 'Escolha o ano',
      value: _year,
      options: [for (final y in years) (value: y, label: '$y', hint: null)],
    );
    if (v == null || !mounted) return;
    setState(() {
      _p = EvoPeriod.year;
      _year = v.value;
    });
  }

  static List<_Cmp> _compare(PeriodStats cur, PeriodStats? prev, bool bike) {
    double? ch(num a, num? b) => b == null ? null : Periods.change(a.toDouble(), b.toDouble());
    double? of(double? a, double? b) => a == null || b == null ? null : Periods.change(a, b);
    return bike
        ? [
            _Cmp('pedais', Fmt.integer(cur.count), ch(cur.count, prev?.count)),
            _Cmp('pedalando', Fmt.durationLong(cur.movingSec), ch(cur.movingSec, prev?.movingSec)),
            _Cmp('km/h de média', Fmt.speed(cur.avgSpeed), of(cur.avgSpeed, prev?.avgSpeed)),
            _Cmp('km/h na melhor média', cur.bestPace == null ? '–' : Fmt.kmh(3600 / cur.bestPace!)),
            _Cmp('km no mais longo', Fmt.km(cur.longestM)),
            _Cmp('no mais demorado', Fmt.duration(cur.longestSec)),
            _Cmp('dias de pedal', Fmt.integer(cur.activeDays)),
            _Cmp('m de subida', Fmt.integer(cur.elevGain)),
            _Cmp('kcal, estimadas', Fmt.integer(cur.calories)),
          ]
        : [
            _Cmp('corridas', Fmt.integer(cur.count), ch(cur.count, prev?.count)),
            _Cmp('correndo', Fmt.durationLong(cur.movingSec), ch(cur.movingSec, prev?.movingSec)),
            _Cmp('por km, em média', Fmt.pace(cur.avgPace), of(cur.avgPace, prev?.avgPace), false),
            _Cmp('por km, na melhor', Fmt.pace(cur.bestPace)),
            _Cmp('km na mais longa', Fmt.km(cur.longestM)),
            _Cmp('na mais demorada', Fmt.duration(cur.longestSec)),
            _Cmp('dias de corrida', Fmt.integer(cur.activeDays)),
            _Cmp('m de subida', Fmt.integer(cur.elevGain)),
            _Cmp('kcal, estimadas', Fmt.integer(cur.calories)),
          ];
  }

  static Map<DateTime, double> _kmByDay(List<Activity> acts) {
    final m = <DateTime, double>{};
    for (final a in acts) {
      final l = a.start.toLocal();
      final d = DateTime(l.year, l.month, l.day);
      m[d] = (m[d] ?? 0) + a.distanceM / 1000;
    }
    return m;
  }
}

/// Título, total da vida e desde quando, sobre o céu.
class _Header extends StatelessWidget {
  final PeriodStats life;
  final DateTime? since;
  final Sport sport;
  final bool both;
  final ValueChanged<Sport> onSport;
  const _Header({required this.life, required this.since, required this.sport, required this.both, required this.onSport});

  @override
  Widget build(BuildContext context) {
    final s = since;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text('Evolução', style: wideStyle(25, color: Colors.white))),
            if (both)
              SizedBox(
                width: 104,
                height: 40,
                child: LaneSwitch<Sport>(
                  onScene: true,
                  iconsOnly: true,
                  height: 40,
                  options: const [
                    (value: Sport.run, label: 'Corrida', icon: Icons.directions_run_rounded),
                    (value: Sport.bike, label: 'Pedal', icon: Icons.directions_bike_rounded),
                  ],
                  value: sport,
                  onChanged: onSport,
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        SizedBox(
          height: 92,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: CountUp(
              value: life.distanceM / 1000,
              format: (v) => life.distanceM < 100000 ? Fmt.km(v * 1000, decimals: 1) : Fmt.integer(v),
              style: numStyle(96, color: Colors.white, height: 0.96),
              ms: 1500,
            ),
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            s == null ? 'quilômetros' : 'quilômetros desde ${Fmt.month(s)} de ${s.year}',
            style: const TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w600, color: Colors.white),
          ),
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => EmptyState(
        icon: Icons.insights,
        art: const Guara(pose: GuaraPose.stretch, size: 160),
        title: 'A serra começa vazia',
        message: 'Cada semana de corrida ergue um pedaço dela. Grave ou importe treinos para ver a sua.',
        actions: [GemButton(style: goStyle, onPressed: () => HomeShell.of(context)?.go(2), child: const Text('Correr agora'))],
      );
}

/// Número do período com a variação sobre o anterior.
class _Cmp {
  final String label, value;
  final double? ratio;
  final bool higherIsBetter;
  const _Cmp(this.label, this.value, [this.ratio, this.higherIsBetter = true]);
}

class _CmpGrid extends StatelessWidget {
  final List<_Cmp> rows;
  const _CmpGrid({required this.rows});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    Widget cell(_Cmp c, {bool big = false}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: (big ? 41 : 31) * MediaQuery.textScalerOf(context).scale(10) / 10,
              child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  Text.rich(numSpan(c.value, big ? 38 : 29, color: p.ink)),
                  if (c.ratio != null) ...[const SizedBox(width: 8), ChangeBadge(ratio: c.ratio, higherIsBetter: c.higherIsBetter)],
                ],
              ),
            )),
            const SizedBox(height: 1),
            Text(c.label, style: TextStyle(fontSize: 13.5, height: 1.25, fontWeight: FontWeight.w500, color: p.muted)),
          ],
        );
    // As comparáveis vêm primeiro, maiores, duas por linha; o resto em três.
    return Column(
      children: [
        FigureRow(children: [cell(rows[0], big: true), cell(rows[1], big: true)]),
        const Groove(height: 28),
        FigureRow(children: [cell(rows[2], big: true), cell(rows[3], big: true)]),
        const Groove(height: 28),
        FigureRow(children: [for (final r in rows.sublist(4, 6)) cell(r)]),
        const Groove(height: 28),
        FigureRow(children: [for (final r in rows.sublist(6)) cell(r)]),
      ],
    );
  }
}

/// Portas para Recordes, Medalhas e Planos, já com o número que interessa.
class _Doors extends StatelessWidget {
  final AppState app;
  const _Doors({required this.app});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final r5 = app.records.byKey('effort_5000');
    final badges = app.badges;
    final got = badges.where((b) => b.unlocked).length;
    final plan = app.plan;
    void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    Widget value(String v) => Text(v, style: numStyle(24, color: p.ink, height: 1));
    return SettingGroup(
      indent: SettingGroup.gems,
      children: [
        SettingRow(
          leading: const GemIcon(Icons.timer_rounded, Bloom.goldIpe),
          title: 'Recordes',
          subtitle: r5 == null ? 'Suas melhores marcas' : 'Melhor tempo nos 5 km',
          trailing: r5 == null ? null : value(recordValue(r5)),
          opens: true,
          onTap: () => open(const RecordsScreen()),
        ),
        SettingRow(
          leading: const GemIcon(Icons.military_tech_rounded, Bloom.pinkIpe),
          title: 'Medalhas',
          subtitle: 'De ${badges.length} possíveis',
          trailing: value('$got'),
          opens: true,
          onTap: () => open(const AchievementsScreen()),
        ),
        SettingRow(
          leading: const GemIcon(Icons.event_note_rounded, Bloom.leaf),
          title: 'Plano de treino',
          subtitle: plan?.plan == null ? 'Escolha um objetivo' : plan!.plan!.name,
          trailing: plan?.plan == null ? null : value('${plan!.done.length} de ${plan.plan!.sessions.length}'),
          opens: true,
          onTap: () => open(const PlansScreen()),
        ),
      ],
    );
  }
}
