import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';
import '../../domain/stats.dart';
import '../../state/app_state.dart';
import '../shell.dart';
import '../widgets/activity_tile.dart';
import '../widgets/common.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import '../widgets/route_widgets.dart';
import '../widgets/run_calendar.dart';
import '../widgets/settings.dart';
import '../world/sculpture.dart';
import 'activity_detail_screen.dart';
import 'import_screen.dart';

enum _Dist { all, upTo5, from5to10, from10to21, over21 }

enum _Source { all, recorded, imported }

enum _Sort { recent, oldest, longest, fastest, longestTime }

enum _View { list, wall, calendar }

/// Histórico: a lista mês a mês, o mural com o desenho de cada percurso e o
/// calendário. Busca, período, ordem e filtros valem para lista e mural.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  /// 'all', 'd30', 'd90', 'm12' ou 'y2025'.
  String _period = 'all';
  int? _month; // 1..12 dentro do ano escolhido
  _Dist _dist = _Dist.all;
  String? _type;
  Sport? _sportF; // nulo = corridas e pedais
  _Source _source = _Source.all;
  _Sort _sort = _Sort.recent;
  String _query = '';
  _View _view = _View.list;
  bool _searching = false;
  final _search = TextEditingController();

  static const _distLabels = {
    _Dist.all: 'Qualquer distância',
    _Dist.upTo5: 'Até 5 km',
    _Dist.from5to10: '5 a 10 km',
    _Dist.from10to21: '10 a 21 km',
    _Dist.over21: 'Acima de 21 km',
  };
  static const _sourceLabels = {_Source.all: 'Todas', _Source.recorded: 'Gravadas no PACE', _Source.imported: 'Importadas'};
  static const _sortLabels = {
    _Sort.recent: 'Mais recentes',
    _Sort.oldest: 'Mais antigas',
    _Sort.longest: 'Mais longas',
    _Sort.longestTime: 'Mais tempo',
    _Sort.fastest: 'Mais rápidas',
  };
  static const _months = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'];

  int? get _year => _period.startsWith('y') ? int.tryParse(_period.substring(1)) : null;

  String get _periodLabel => switch (_period) {
        'all' => 'Todo o período',
        'd30' => 'Últimos 30 dias',
        'd90' => 'Últimos 90 dias',
        'm12' => 'Últimos 12 meses',
        _ => _month == null ? '$_year' : '${_months[_month! - 1]} de $_year',
      };

  /// Filtros da folha "Filtros" (período e ordem têm botão próprio).
  int get _sheetFilters => (_dist != _Dist.all ? 1 : 0) + (_type != null ? 1 : 0) + (_sportF != null ? 1 : 0) + (_source != _Source.all ? 1 : 0);

  bool get _filtered => _period != 'all' || _sheetFilters > 0 || _query.isNotEmpty;

  void _clear() => setState(() {
        _period = 'all';
        _month = null;
        _dist = _Dist.all;
        _type = null;
        _sportF = null;
        _source = _Source.all;
        _query = '';
        _search.clear();
        _searching = false;
      });

  /// Já rolou: o que passa do alto some na névoa.
  final _moved = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _moved.dispose();
    _search.dispose();
    super.dispose();
  }

  bool _matches(Activity a, DateTime now) {
    final l = a.start.toLocal();
    final y = _year;
    final okPeriod = switch (_period) {
      'all' => true,
      'd30' => l.isAfter(now.subtract(const Duration(days: 30))),
      'd90' => l.isAfter(now.subtract(const Duration(days: 90))),
      'm12' => l.isAfter(DateTime(now.year - 1, now.month, now.day)),
      _ => l.year == y && (_month == null || l.month == _month),
    };
    if (!okPeriod) return false;
    final km = a.distanceM / 1000;
    final okDist = switch (_dist) {
      _Dist.all => true,
      _Dist.upTo5 => km < 5,
      _Dist.from5to10 => km >= 5 && km < 10,
      _Dist.from10to21 => km >= 10 && km < 21,
      _Dist.over21 => km >= 21,
    };
    if (!okDist) return false;
    if (_sportF != null && a.sport != _sportF) return false;
    if (_type != null && a.type != _type) return false;
    if (_source == _Source.recorded && a.source != ActivitySource.recorded) return false;
    if (_source == _Source.imported && a.source == ActivitySource.recorded) return false;
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      final hay = '${a.sport.label} ${a.type} ${a.notes} ${Fmt.date(a.start)} ${Fmt.weekdayDate(a.start)} ${Fmt.km(a.distanceM)}'.toLowerCase();
      if (!hay.contains(q)) return false;
    }
    return true;
  }

  Future<void> _pickPeriod(List<Activity> all, List<int> years) async {
    final v = await pickChoice<String>(
      context,
      title: 'Período',
      value: _period,
      options: [
        (value: 'all', label: 'Todo o período', hint: null),
        (value: 'd30', label: 'Últimos 30 dias', hint: null),
        (value: 'd90', label: 'Últimos 90 dias', hint: null),
        (value: 'm12', label: 'Últimos 12 meses', hint: null),
        for (final y in years) (value: 'y$y', label: '$y', hint: null),
      ],
    );
    if (v == null || !mounted) return;
    setState(() {
      _period = v.value;
      _month = null;
    });
    final y = _year;
    if (y == null) return;
    // Ano escolhido: oferece os meses em que houve treino.
    final months = {for (final a in all) if (a.start.toLocal().year == y) a.start.toLocal().month}.toList()..sort();
    if (months.length < 2) return;
    final m = await pickChoice<int>(
      context,
      title: 'Mês de $y',
      value: 0,
      options: [(value: 0, label: 'O ano todo', hint: null), for (final m in months) (value: m, label: _months[m - 1], hint: null)],
    );
    if (m != null && mounted) setState(() => _month = m.value == 0 ? null : m.value);
  }

  Future<void> _pickSort() async {
    final v = await pickChoice<_Sort>(
      context,
      title: 'Ordenar por',
      value: _sort,
      options: [for (final e in _sortLabels.entries) (value: e.key, label: e.value, hint: null)],
    );
    if (v != null && mounted) setState(() => _sort = v.value);
  }

  Future<void> _openFilters(AppState app) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        void upd(VoidCallback f) {
          setState(f);
          set(() {});
        }

        final types = {for (final a in app.allActivities) if (_sportF == null || a.sport == _sportF) a.type}.toList()..sort();
        Widget group(String title, List<Widget> pills, {bool first = false}) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [SectionTitle(title, top: first ? 2 : 24), Wrap(spacing: 8, runSpacing: 11, children: pills)],
            );
        return SheetBody(
          title: 'Filtros',
          footer: Row(
            children: [
              Expanded(
                child: BladeButton(
                  onPressed: _sheetFilters == 0
                      ? null
                      : () => upd(() {
                            _dist = _Dist.all;
                            _type = null;
                            _sportF = null;
                            _source = _Source.all;
                          }),
                  child: const Text('Limpar'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: GemButton(onPressed: () => Navigator.pop(ctx), child: const Text('Pronto'))),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (app.rides.isNotEmpty)
                group('Modalidade', [
                  for (final (v, t) in const [(null, 'Todas'), (Sport.run, 'Corridas'), (Sport.bike, 'Pedais')])
                    PickPill(
                      text: t,
                      selected: _sportF == v,
                      onTap: () => upd(() {
                        _sportF = v;
                        _type = null;
                      }),
                    ),
                ], first: true),
              group('Distância', [for (final e in _distLabels.entries) PickPill(text: e.value, selected: _dist == e.key, onTap: () => upd(() => _dist = e.key))], first: app.rides.isEmpty),
              if (types.length > 1)
                group('Tipo de treino', [
                  PickPill(text: 'Todos', selected: _type == null, onTap: () => upd(() => _type = null)),
                  for (final t in types) PickPill(text: t, selected: _type == t, onTap: () => upd(() => _type = t)),
                ]),
              group('Origem', [for (final e in _sourceLabels.entries) PickPill(text: e.value, selected: _source == e.key, onTap: () => upd(() => _source = e.key))]),
              const SizedBox(height: 10),
            ],
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final p = Pal.of(context);
    final pad = MediaQuery.paddingOf(context);
    final now = DateTime.now();
    final all = app.allActivities;
    final list = all.where((a) => _matches(a, now)).toList();
    switch (_sort) {
      case _Sort.recent:
        break;
      case _Sort.oldest:
        list.sort((a, b) => a.start.compareTo(b.start));
      case _Sort.longest:
        list.sort((a, b) => b.distanceM.compareTo(a.distanceM));
      case _Sort.longestTime:
        list.sort((a, b) => b.movingSec.compareTo(a.movingSec));
      case _Sort.fastest:
        list.removeWhere((a) => a.distanceM < 1000 || a.paceSecPerKm == null);
        // Ranking por modalidade: pedal pela velocidade; corrida pelo pace.
        if (_sportF == Sport.bike) {
          list.sort((a, b) => a.paceSecPerKm!.compareTo(b.paceSecPerKm!));
        } else {
          list.removeWhere((a) => a.isBike);
          list.sort((a, b) => a.paceSecPerKm!.compareTo(b.paceSecPerKm!));
        }
    }
    final total = PeriodStats.of(list);
    final years = {for (final a in all) a.start.toLocal().year}.toList()..sort((a, b) => b.compareTo(a));
    final byDate = _sort == _Sort.recent || _sort == _Sort.oldest;
    final recordIds = {for (final r in app.records.list) if (r.activityId != null) r.activityId!};

    void open(Activity a) => Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityDetailScreen(activityId: a.id!)));

    final Widget body;
    if (all.isEmpty) {
      body = Center(
        child: SingleChildScrollView(
          child: EmptyState(
            icon: Icons.history,
            art: const Guara(pose: GuaraPose.stretch, size: 170),
            title: 'Nenhum treino ainda',
            message: 'As corridas gravadas e importadas aparecem aqui, organizadas por mês.',
            actions: [
              GemButton(style: goStyle, onPressed: () => HomeShell.of(context)?.go(2), child: const Text('Correr agora')),
              BladeButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ImportScreen())),
                child: const Text('Importar .tcx ou .gpx'),
              ),
            ],
          ),
        ),
      );
    } else {
      body = CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: pad.top)),
          SliverToBoxAdapter(child: _head(app)),
          if (_view == _View.calendar)
            SliverToBoxAdapter(child: RunCalendar(activities: all))
          else ...[
            SliverToBoxAdapter(child: _filters(app, all, years)),
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 6, 20, 0), child: _Total(total: total, list: list))),
            if (list.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.filter_alt_off,
                  art: const Guara(pose: GuaraPose.sleep, size: 140),
                  title: 'Nada por aqui',
                  message: 'Nenhum treino com esses filtros.',
                  actions: [BladeButton(onPressed: _clear, child: const Text('Limpar filtros'))],
                ),
              )
            else if (_view == _View.wall)
              ..._wall(list, byDate, open)
            else if (byDate)
              ..._byMonth(list, recordIds, open)
            else
              _card(
                SliverList.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Groove(indent: 18),
                  itemBuilder: (_, i) => RunRow(a: list[i], rank: i + 1, record: recordIds.contains(list[i].id), onTap: () => open(list[i])),
                ),
              ),
          ],
          SliverToBoxAdapter(child: SizedBox(height: 26 + pad.bottom)),
        ],
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBars(lightStatus: p.clear, nav: p.bg),
      child: Scaffold(
        body: GlassPage(
          child: Stack(
            children: [
              NotificationListener<ScrollUpdateNotification>(
                onNotification: (n) {
                  if (n.depth == 0 && n.metrics.axis == Axis.vertical) _moved.value = n.metrics.pixels > 1;
                  return false;
                },
                child: body,
              ),
              const FootMist(),
              Positioned(top: 0, left: 0, right: 0, child: ValueListenableBuilder<bool>(valueListenable: _moved, builder: (context, on, _) => GlassMist(solid: pad.top, on: on))),
            ],
          ),
        ),
      ),
    );
  }

  /// Cartão de vidro em volta de uma lista comprida, montada aos poucos.
  Widget _card(Widget sliver, {double top = 14}) => SliverPadding(
        padding: EdgeInsets.fromLTRB(14, top, 14, 4),
        sliver: DecoratedSliver(
          decoration: GlassDeco(GlassSpec(GlassKind.pane, tone: Pal.of(context).tone), follow: true),
          sliver: SliverPadding(padding: const EdgeInsets.symmetric(vertical: 5), sliver: sliver),
        ),
      );

  Widget _head(AppState app) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: Text('Histórico', style: wideStyle(27, color: Pal.of(context).ink))),
                if (_view != _View.calendar)
                  IconButton(
                    tooltip: _searching ? 'Fechar busca' : 'Buscar',
                    icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded, size: 26),
                    onPressed: () => setState(() {
                      _searching = !_searching;
                      if (!_searching) {
                        _query = '';
                        _search.clear();
                      }
                    }),
                  ),
                IconButton(
                  tooltip: 'Importar histórico',
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.file_download_outlined, size: 26),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ImportScreen())),
                ),
              ],
            ),
            const SizedBox(height: 10),
            LaneSwitch<_View>(
              options: const [
                (value: _View.list, label: 'Lista', icon: null),
                (value: _View.wall, label: 'Mural', icon: null),
                (value: _View.calendar, label: 'Calendário', icon: null),
              ],
              value: _view,
              onChanged: (v) => setState(() => _view = v),
            ),
            if (_searching && _view != _View.calendar) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _search,
                autofocus: true,
                onChanged: (v) => setState(() => _query = v.trim()),
                decoration: const InputDecoration(hintText: 'Data, tipo ou observação', prefixIcon: Icon(Icons.search_rounded)),
              ),
            ],
          ],
        ),
      );

  Widget _filters(AppState app, List<Activity> all, List<int> years) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Row(
          children: [
            PickPill(drop: true, text: _periodLabel, selected: _period != 'all', onTap: () => _pickPeriod(all, years)),
            const SizedBox(width: 8),
            PickPill(drop: true, text: _sortLabels[_sort]!, selected: _sort != _Sort.recent, onTap: _pickSort),
            const SizedBox(width: 8),
            PickPill(drop: true, text: _sheetFilters == 0 ? 'Filtros' : 'Filtros ($_sheetFilters)', selected: _sheetFilters > 0, onTap: () => _openFilters(app)),
            if (_filtered) TextButton(onPressed: _clear, child: const Text('Limpar')),
          ],
        ),
      );

  /// Lista por mês: o nome do mês e o total, depois os treinos.
  List<Widget> _byMonth(List<Activity> list, Set<int> recordIds, void Function(Activity) open) {
    final p = Pal.of(context);
    final groups = <({DateTime month, List<Activity> items})>[];
    for (final a in list) {
      final m = Periods.monthStart(a.start.toLocal());
      if (groups.isEmpty || groups.last.month != m) groups.add((month: m, items: []));
      groups.last.items.add(a);
    }
    final thisYear = DateTime.now().year;
    return [
      SliverList.builder(
        itemCount: groups.length,
        itemBuilder: (context, i) {
          final g = groups[i];
          final st = PeriodStats.of(g.items);
          return Padding(
            padding: EdgeInsets.fromLTRB(14, i == 0 ? 16 : 6, 14, 14),
            child: Panel(
              padding: const EdgeInsets.only(bottom: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Text(
                            g.month.year == thisYear ? Fmt.cap(Fmt.month(g.month)) : '${Fmt.cap(Fmt.month(g.month))} de ${g.month.year}',
                            style: wideStyle(20, color: p.ink, weight: FontWeight.w600),
                          ),
                        ),
                        Text(Fmt.km(st.distanceM, decimals: 1), style: numStyle(28, color: p.ink, height: 1)),
                        const SizedBox(width: 4),
                        Text('km', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: p.muted)),
                      ],
                    ),
                  ),
                  for (final (k, a) in g.items.indexed) ...[
                    if (k > 0) const Groove(indent: 18),
                    RunRow(a: a, record: recordIds.contains(a.id), onTap: () => open(a)),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    ];
  }

  /// Mural: o desenho de cada percurso, com a cor do ritmo.
  List<Widget> _wall(List<Activity> list, bool byDate, void Function(Activity) open) {
    final p = Pal.of(context);
    final paces = [for (final a in list) if (!a.isBike && a.paceSecPerKm != null) a.paceSecPerKm!]..sort();
    final fast = paces.isEmpty ? 0.0 : paces[(paces.length * 0.05).floor()];
    final slow = paces.isEmpty ? 1.0 : paces[(paces.length * 0.95).floor().clamp(0, paces.length - 1)];
    Color tone(Activity a) {
      final v = a.paceSecPerKm;
      if (a.isBike || v == null || slow - fast < 1) return p.greens.deep;
      return effortColor(((slow - v) / (slow - fast)).clamp(0.0, 1.0), p.greens.ramp);
    }

    final groups = <({int year, List<Activity> items})>[];
    for (final a in list) {
      final y = byDate ? a.start.toLocal().year : 0;
      if (groups.isEmpty || groups.last.year != y) groups.add((year: y, items: []));
      groups.last.items.add(a);
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Row(
            children: [
              Text('ritmo mais lento', style: TextStyle(fontSize: 13.5, color: p.muted)),
              Expanded(
                child: Container(
                  height: 8,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), gradient: LinearGradient(colors: p.greens.ramp)),
                ),
              ),
              Text('mais rápido', style: TextStyle(fontSize: 13.5, color: p.muted)),
            ],
          ),
        ),
      ),
      for (final (k, g) in groups.indexed)
        _card(
          top: k == 0 ? 16 : 14,
          SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 11, 18, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(child: Text(byDate ? '${g.year}' : _sortLabels[_sort]!, style: wideStyle(20, color: p.ink, weight: FontWeight.w600))),
                      Text(Fmt.integer(PeriodStats.of(g.items).distanceM / 1000), style: numStyle(28, color: p.ink, height: 1)),
                      const SizedBox(width: 4),
                      Text('km', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: p.muted)),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 86, mainAxisExtent: 82 + MediaQuery.textScalerOf(context).scale(20)),
                  itemCount: g.items.length,
                  itemBuilder: (context, i) {
                    final a = g.items[i];
                    return Semantics(
                      button: true,
                      label: '${Fmt.date(a.start)}, ${Fmt.kmUnit(a.distanceM)}',
                      excludeSemantics: true,
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(Radii.tile),
                          onTap: () => open(a),
                          child: Column(
                            children: [
                              const SizedBox(height: 6),
                              RouteThumbnail(points: cachedPreview(a), size: 64, strokeWidth: 2.7, color: tone(a)),
                              const SizedBox(height: 3),
                              Text(Fmt.km(a.distanceM, decimals: 1), style: numStyle(16, color: p.ink, height: 1.1)),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
    ];
  }
}

/// Total do que está na tela: a distância em placar e uma frase com o resto.
class _Total extends StatelessWidget {
  final PeriodStats total;
  final List<Activity> list;
  const _Total({required this.total, required this.list});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final bikes = [for (final a in list) if (a.isBike) a];
    final runs = [for (final a in list) if (!a.isBike) a];
    // Só pedais: velocidade média. Com corridas: ritmo médio só das corridas.
    final b = PeriodStats.of(bikes);
    final effort = runs.isEmpty
        ? 'média de ${Fmt.kmh(b.movingSec > 0 ? b.distanceM / b.movingSec * 3.6 : null)} km/h'
        : 'ritmo médio ${Fmt.pace(PeriodStats.of(runs).avgPace)}';
    final what = bikes.isEmpty
        ? (total.count == 1 ? 'corrida' : 'corridas')
        : runs.isEmpty
            ? (total.count == 1 ? 'pedal' : 'pedais')
            : 'treinos';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(Fmt.km(total.distanceM, decimals: total.distanceM >= 1000000 ? 0 : 1), style: numStyle(66, color: p.ink, height: 1.05)),
              const SizedBox(width: 7),
              Text('km', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: p.muted)),
            ],
          ),
        ),
        Text(
          total.count == 0 ? 'Nenhum treino' : '${Fmt.integer(total.count)} $what em ${Fmt.durationLong(total.movingSec)}, $effort',
          style: TextStyle(fontSize: 15, height: 1.4, color: p.muted),
        ),
      ],
    );
  }
}
