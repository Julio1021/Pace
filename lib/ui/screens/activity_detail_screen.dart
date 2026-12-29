import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Split;
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/exporters.dart';
import '../../domain/calc.dart';
import '../../domain/coach.dart';
import '../../domain/models.dart';
import '../../domain/records.dart';
import '../../domain/route_profile.dart';
import '../../state/app_state.dart';
import '../glass/backdrop.dart';
import '../glass/landscape.dart';
import '../glass/menu.dart';
import '../widgets/achievement_widgets.dart';
import '../widgets/common.dart';
import '../widgets/effort_chart.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import '../widgets/route_widgets.dart';
import '../widgets/settings.dart';
import '../widgets/share_card.dart';
import '../world/sculpture.dart';
import '../world/sky.dart';
import 'achievements_screen.dart';
import 'records_screen.dart';

/// Um treino: o percurso vira uma maquete no palco escuro, com o Guará
/// refazendo o caminho; embaixo, no vidro, os números e as parciais.
class ActivityDetailScreen extends StatefulWidget {
  final int activityId;
  final bool justFinished;

  const ActivityDetailScreen({super.key, required this.activityId, this.justFinished = false});

  @override
  State<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends State<ActivityDetailScreen> with SingleTickerProviderStateMixin {
  ActivityBundle? _b;
  RouteProfile? _profile;
  bool _loading = true;
  bool _map = false;
  late final TextEditingController _notes;

  /// Posição do Guará no percurso (0 a 1), comum à maquete, ao mapa e ao gráfico.
  final _cursor = ValueNotifier<double>(1);
  final _running = ValueNotifier<bool>(false);
  late final AnimationController _replay = AnimationController(vsync: this, duration: const Duration(milliseconds: 7000))
    ..addListener(() => _cursor.value = Curves.easeInOutSine.transform(_replay.value))
    ..addStatusListener((s) => _running.value = s == AnimationStatus.forward);
  Timer? _auto;

  final _scroll = ScrollController();

  /// Vidro translúcido: atrás da folha, o lago na luz da hora em que você correu.
  HourBackdrop? _then;
  final _onPaper = ValueNotifier<bool>(false);

  /// A folha já aparece no pé da tela (dá a cor da barra de navegação).
  final _footOnPaper = ValueNotifier<bool>(false);
  final _stageKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _notes = TextEditingController();
    _scroll.addListener(_followSheet);
    _load();
  }

  void _followSheet() {
    if (!mounted || !_scroll.hasClients) return;
    final h = (_stageKey.currentContext?.findRenderObject() as RenderBox?)?.size.height ?? 500;
    _onPaper.value = _scroll.offset > h - MediaQuery.paddingOf(context).top - kToolbarHeight + 14;
    _footOnPaper.value = _scroll.offset + _scroll.position.viewportDimension > h + 24;
  }

  @override
  void dispose() {
    _auto?.cancel();
    _replay.dispose();
    _cursor.dispose();
    _running.dispose();
    _scroll.dispose();
    _then?.dispose();
    _onPaper.dispose();
    _footOnPaper.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final b = await context.read<AppState>().db.getBundle(widget.activityId);
    if (!mounted) return;
    setState(() {
      _b = b;
      _profile = b == null ? null : RouteProfile.of(b.points, minPace: b.activity.isBike ? 40 : 120);
      _loading = false;
      _notes.text = b?.activity.notes ?? '';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _followSheet());
    // Assim que a maquete sobe, o Guará refaz o percurso uma vez.
    if (_profile != null && motionOn(context)) {
      _cursor.value = 0;
      _auto = Timer(const Duration(milliseconds: 1300), () {
        if (mounted && !_running.value) _replay.forward(from: 0);
      });
    }
  }

  void _toggleReplay() {
    _auto?.cancel();
    HapticFeedback.selectionClick();
    if (_replay.isAnimating) {
      _replay.stop();
      _running.value = false;
    } else {
      _replay.forward(from: _cursor.value >= 0.995 ? 0 : _replay.value);
    }
  }

  void _scrub(double f) {
    _auto?.cancel();
    if (_replay.isAnimating) _replay.stop();
    _running.value = false;
    _cursor.value = f;
  }

  Future<void> _save(Activity a) async {
    await context.read<AppState>().updateActivity(a);
    if (!mounted) return;
    setState(() => _b = ActivityBundle(activity: a, points: _b!.points, splits: _b!.splits, laps: _b!.laps));
  }

  Future<void> _pickType() async {
    final a = _b!.activity;
    final v = await pickChoice<String>(
      context,
      title: 'Tipo de treino',
      options: [for (final t in a.sport.types) (value: t, label: t, hint: null)],
      value: a.type,
    );
    if (v != null && v.value != a.type) await _save(a.copyWith(type: v.value));
  }

  Future<void> _saveNotes() async {
    final a = _b!.activity;
    if (_notes.text.trim() == a.notes) return;
    await _save(a.copyWith(notes: _notes.text.trim()));
    if (mounted) showSnack(context, 'Observações salvas');
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: _b!.activity.isBike ? 'Excluir pedal?' : 'Excluir corrida?',
      message: '${_b!.activity.isBike ? 'O pedal' : 'A corrida'} de ${Fmt.date(_b!.activity.start)}, com ${Fmt.kmUnit(_b!.activity.distanceM)}, some do histórico. '
          'Isso não pode ser desfeito.',
      confirm: 'Excluir',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await context.read<AppState>().deleteActivity(widget.activityId);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _export(String ext) async {
    final b = _b!;
    final text = ext == 'gpx' ? GpxWriter.write(b) : TcxWriter.write(b);
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/${exportFileName(b.activity, ext)}');
    await f.writeAsString(text);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(f.path, mimeType: ext == 'gpx' ? 'application/gpx+xml' : 'application/vnd.garmin.tcx+xml')],
      text: '${b.activity.sport.label} de ${Fmt.date(b.activity.start)}, ${Fmt.kmUnit(b.activity.distanceM)}',
    ));
  }

  void _shareImage() {
    final app = context.read<AppState>();
    String? highlight;
    if (!_b!.activity.isBike && app.efforts.containsKey(widget.activityId)) {
      for (final b in Records.brokenBy(widget.activityId, app.activities, app.efforts)) {
        if (b.before != null) {
          highlight = 'Novo recorde: ${b.now.label}';
          break;
        }
      }
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => ShareRunScreen(activity: _b!.activity, highlight: highlight)));
  }

  /// Corrigir a modalidade (ex.: arquivo de pedal importado como corrida).
  Future<void> _switchSport() async {
    final a = _b!.activity;
    final to = a.isBike ? Sport.run : Sport.bike;
    final ok = await confirmDialog(
      context,
      title: 'Mudar para ${to.label.toLowerCase()}?',
      message: to == Sport.bike
          ? 'Este treino passa a contar como pedal: sai dos recordes, medalhas e metas de corrida.'
          : 'Este treino passa a contar como corrida, inclusive em recordes, medalhas e metas.',
      confirm: 'Mudar',
    );
    if (!ok || !mounted) return;
    final w = context.read<AppState>().profile.weightForCalc;
    await _save(a.copyWith(
      sport: to,
      type: to.types.contains(a.type) ? a.type : to.types.first,
      calories: Calc.caloriesFor(to, w, a.distanceM, a.movingSec.toDouble()),
    ));
  }

  Future<void> _editNotes() async {
    final a = _b!.activity;
    _notes.text = a.notes;
    final ok = await showGlass<bool>(
      context: context,
      builder: (c) => GlassDialog(
        title: const Text('Observações'),
        content: TextField(
          controller: _notes,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Como se sentiu, clima, tênis, percurso…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          GemButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salvar')),
        ],
      ),
    );
    if (ok == true) await _saveNotes();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(backgroundColor: PaceColors.bgDark);
    final b = _b;
    if (b == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('Treino não encontrado.')));
    }
    final a = b.activity;
    // Aqui não há cenário: atrás do vidro da folha fica a paisagem da hora (no fosco,
    // só as cores da de agora).
    final clear = Pal.of(context).clear;
    final HourBackdrop back;
    if (clear) {
      final at = b.points.firstOrNull;
      back = _then ??= HourBackdrop(SkyInfo.at(a.start.toLocal(), lat: at?.lat ?? SkyInfo.defaultLat, lon: at?.lon ?? SkyInfo.defaultLon));
    } else {
      back = Backdrop.hour;
    }
    back.sync(context);
    return Scaffold(
      backgroundColor: Pal.of(context).bg,
      body: BackdropScope(
        backdrop: back,
        child: _behind(
          clear ? back : null,
          Stack(
          children: [
            SingleChildScrollView(
              controller: _scroll,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KeyedSubtree(key: _stageKey, child: _stage(b)),
                  GlassSheet(padding: EdgeInsets.fromLTRB(20, 32, 20, 40 + MediaQuery.paddingOf(context).bottom), child: _sheet(b)),
                ],
              ),
            ),
            ValueListenableBuilder<bool>(valueListenable: _onPaper, builder: (context, on, _) => Stack(children: [if (on) const FootMist()])),
            _bar(a, b),
          ],
          ),
        ),
      ),
    );
  }

  Widget _behind(HourBackdrop? back, Widget page) => back == null ? page : LandscapePage(back: back, seen: _footOnPaper, child: page);

  /// Barra de cima: transparente no palco; quando a folha chega nela, o que rola
  /// some na névoa.
  Widget _bar(Activity a, ActivityBundle b) => ListenableBuilder(
        listenable: Listenable.merge([_onPaper, _footOnPaper]),
        builder: (context, _) {
          final p = Pal.of(context);
          final paper = _onPaper.value;
          final ink = paper ? p.ink : Colors.white;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: systemBars(lightStatus: p.clear || !paper, nav: _footOnPaper.value ? p.bg : PaceColors.bgDark),
            child: Stack(
              children: [
                GlassMist(solid: MediaQuery.paddingOf(context).top + 48, on: paper),
                Padding(
                  padding: EdgeInsets.fromLTRB(6, MediaQuery.paddingOf(context).top + 4, 6, 4),
                  child: Row(
                    children: [
                      IconButton(tooltip: 'Voltar', onPressed: () => Navigator.maybePop(context), icon: Icon(Icons.arrow_back_rounded, color: ink)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: AnimatedOpacity(
                          opacity: paper ? 1 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: Text('${Fmt.km(a.distanceM)} km', style: numStyle(24, color: ink)),
                        ),
                      ),
                      IconButton(tooltip: 'Compartilhar imagem', onPressed: _shareImage, icon: Icon(Icons.ios_share_rounded, color: ink)),
                      GlassMenuButton<String>(
                        tooltip: 'Mais opções',
                        color: ink,
                        onSelected: (v) {
                          switch (v) {
                            case 'gpx':
                              _export('gpx');
                            case 'tcx':
                              _export('tcx');
                            case 'delete':
                              _delete();
                          }
                        },
                        options: [
                          if (b.points.isNotEmpty) (value: 'gpx', icon: Icons.route_rounded, label: 'Exportar .gpx', danger: false),
                          (value: 'tcx', icon: Icons.timer_outlined, label: 'Exportar .tcx', danger: false),
                          (value: 'delete', icon: Icons.delete_outline_rounded, label: a.isBike ? 'Excluir pedal' : 'Excluir corrida', danger: true),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );

  // ---------------- Palco ----------------

  Widget _stage(ActivityBundle b) {
    final a = b.activity;
    final profile = _profile;
    final top = MediaQuery.paddingOf(context).top + 56, clear = Pal.of(context).clear;
    return Theme(
      data: nightTheme(context),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // O escuro continua um pouco abaixo, por trás dos cantos da folha. Se ela é
          // translúcida, ele se desfaz aos poucos e a paisagem aparece.
          if (clear)
            const Positioned(
              left: 0,
              right: 0,
              bottom: -190,
              height: 190,
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [PaceColors.bgDark, Color(0x0007140F)])),
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: clear ? 0 : -40,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(center: Alignment(0, -0.13), radius: 1.05, colors: [Color(0xFF16473A), PaceColors.bgDark]),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(padding: EdgeInsets.fromLTRB(20, top, 20, 0), child: _headline(a, profile != null)),
              if (profile != null) ...[
                LayoutBuilder(builder: (context, c) {
                  return SizedBox(height: (c.maxWidth * 0.95).clamp(300.0, 480.0), child: _map ? _mapView(b) : _model(profile));
                }),
                Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 0), child: _legend(profile)),
                Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 4), child: _readout(profile, a.isBike)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  child: EffortChart(profile: profile, cursor: _cursor, onScrub: _scrub),
                ),
              ] else
                const SizedBox(height: 28),
            ],
          ),
        ],
      ),
    );
  }

  Widget _headline(Activity a, bool hasRoute) {
    const soft = Color(0xFFB5CBC2);
    Widget side(String v, String l) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(v, style: numStyle(31, color: Colors.white, height: 1.12)),
        const SizedBox(width: 6),
        Text(l, style: const TextStyle(fontSize: 14, color: soft, fontWeight: FontWeight.w500)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${Fmt.day(a.start, DateTime.now())}, ${Fmt.time(a.start)}', style: const TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w600, color: Colors.white)),
        Text(a.type, style: const TextStyle(fontSize: 14.5, height: 1.35, color: soft)),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              flex: 11,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(Fmt.km(a.distanceM), style: numStyle(92, color: Colors.white, height: 0.98)),
                    const SizedBox(width: 7),
                    const Text('km', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: soft)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 9,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.bottomLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      side(Fmt.duration(a.movingSec), 'tempo'),
                      a.isBike ? side(Fmt.kmh(a.kmh), 'km/h') : side(Fmt.pace(a.paceSecPerKm), 'por km'),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        if (!hasRoute)
          Align(
            alignment: Alignment.centerRight,
            child: Guara(pose: widget.justFinished ? GuaraPose.celebrate : GuaraPose.run, size: 128, shadow: false),
          ),
      ],
    );
  }

  Widget _model(RouteProfile profile) => RouteSculpture(profile: profile, cursor: _cursor, running: _running, celebrate: widget.justFinished);

  Widget _mapView(ActivityBundle b) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.sheet),
          child: ValueListenableBuilder<double>(
            valueListenable: _cursor,
            builder: (context, f, _) {
              final q = _profile!.at(f);
              return RouteMap(
                points: [for (final p in b.points) if (!p.paused) LatLng(p.lat, p.lon)],
                cursor: LatLng(q.lat, q.lon),
              );
            },
          ),
        ),
      );

  Widget _legend(RouteProfile profile) {
    const soft = TextStyle(fontSize: 13, height: 1.3, color: Color(0xFFB5CBC2), fontWeight: FontWeight.w500);
    return Row(
      children: [
        Expanded(
          child: _map
              ? const SizedBox()
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      children: [
                        const Text('lento', style: soft),
                        Container(
                          width: 56,
                          height: 6,
                          margin: const EdgeInsets.symmetric(horizontal: 7),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), gradient: LinearGradient(colors: Pal.of(context).greens.ramp)),
                        ),
                        const Text('rápido', style: soft),
                      ],
                    ),
                  ),
                  Text(
                    switch (profile.height) {
                      RouteHeight.altitude => 'A altura é a do terreno',
                      RouteHeight.pace => 'Mais alto, mais rápido',
                      RouteHeight.laps => 'Cada volta sobe um andar',
                    },
                    style: soft,
                  ),
                ],
              ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 108,
          child: LaneSwitch<bool>(
            onScene: true,
            iconsOnly: true,
            height: 46,
            options: const [
              (value: false, label: 'Maquete', icon: Icons.view_in_ar_rounded),
              (value: true, label: 'Mapa', icon: Icons.map_rounded),
            ],
            value: _map,
            onChanged: (v) => setState(() => _map = v),
          ),
        ),
      ],
    );
  }

  /// Leitura do ponto em que o cursor está.
  Widget _readout(RouteProfile profile, bool bike) => ValueListenableBuilder<double>(
        valueListenable: _cursor,
        builder: (context, f, _) {
          final q = profile.at(f), greens = Pal.of(context).greens;
          return Row(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: _running,
                builder: (context, on, _) => Semantics(
                  button: true,
                  label: on ? 'Pausar' : 'Refazer o percurso',
                  child: GlassTap(
                    spec: GlassSpec.gem(greens.bright, tone: GlassTone.night),
                    onTap: _toggleReplay,
                    child: SizedBox.square(dimension: 50, child: Icon(on ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 30, color: PaceColors.onVivid)),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(child: Figure(value: Fmt.km(q.km * 1000), label: 'km', size: 30)),
              Expanded(
                child: bike
                    ? Figure(value: Fmt.kmh(3600 / q.pace), label: 'km/h', size: 30, color: effortColor(profile.effort(q.pace), greens.ramp))
                    : Figure(value: Fmt.pace(q.pace), label: 'por km', size: 30, color: effortColor(profile.effort(q.pace), greens.ramp)),
              ),
              Expanded(child: Figure(value: q.alt == null ? '–' : '${q.alt!.round()}', label: 'm de altitude', size: 30)),
            ],
          );
        },
      );

  // ---------------- Folha ----------------

  Widget _sheet(ActivityBundle b) {
    final a = b.activity;
    final bike = a.isBike;
    final p = Pal.of(context);
    // No pedal longo, parciais a cada 5 km (a lista por km fica enorme).
    final chunk = bike && a.distanceM >= 10000 ? 5 : 1;
    final speeds = bike ? Calc.paceSeries(b.points, minPace: 40) : const <({double km, double pace})>[];
    final maxKmh = speeds.isEmpty ? null : 3600 / speeds.map((e) => e.pace).reduce(math.min);
    final figures = <Widget>[
      if (bike) Figure(value: Fmt.kmh(maxKmh), label: 'km/h de máxima') else Figure(value: a.bestKmSec == null ? '–' : Fmt.duration(a.bestKmSec!), label: 'melhor km'),
      Figure(value: a.calories == null ? '–' : Fmt.integer(a.calories!), label: 'kcal, estimadas'),
      Figure(value: Fmt.integer(a.elevGain), label: 'm de subida'),
      if (bike && a.elevLoss >= 1) Figure(value: Fmt.integer(a.elevLoss), label: 'm de descida'),
      if (a.elapsedSec > a.movingSec + 30) Figure(value: Fmt.duration(a.elapsedSec), label: 'com as paradas'),
      if (a.avgHr != null) Figure(value: '${a.avgHr}', label: 'bpm de média'),
      if (a.maxHr != null) Figure(value: '${a.maxHr}', label: 'bpm de máxima'),
      if (a.avgCad != null) Figure(value: '${a.avgCad}', label: bike ? 'rpm' : 'passos por min'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.justFinished) ...[
          Text(CoachPhrases.resultTitles[a.id! % CoachPhrases.resultTitles.length], style: wideStyle(25, color: p.ink)),
          const SizedBox(height: 4),
          Text(
            '${CoachPhrases.resultLines[a.id! % CoachPhrases.resultLines.length]} ${bike ? 'Seu pedal já está' : 'Sua corrida já está'} no histórico.',
            style: TextStyle(fontSize: 16, height: 1.4, color: p.muted),
          ),
          const SizedBox(height: 22),
        ],
        if (!bike) _Highlights(activityId: a.id!, fresh: widget.justFinished),
        if (a.gpsPartial)
          const _Note(
            'O arquivo original cobre só parte do treino. Distância e tempo vêm do resumo da atividade, por isso não há parciais por km.',
          )
        else if (_profile == null)
          const _Note('Este treino não tem trajeto de GPS.'),
        FigureGrid(children: figures),
        if (b.splits.isNotEmpty) ...[
          SectionTitle(chunk == 1 ? 'Parciais por km' : 'Parciais a cada $chunk km'),
          _Splits(splits: _group(b.splits, chunk), bike: bike, chunkM: chunk * 1000.0),
        ],
        if (b.laps.isNotEmpty) ...[
          const SectionTitle('Voltas'),
          SettingGroup(
            children: [
              for (final l in b.laps)
                SettingRow(
                  leading: SizedBox(width: 26, child: Text('${l.index}', style: numStyle(24, color: p.muted))),
                  title: '${Fmt.km(l.distM)} km em ${Fmt.duration(l.sec)}',
                  subtitle: l.manual ? 'Marcada por você' : 'Automática',
                  trailing: Text(Fmt.effort(l.paceSecPerKm, bike: bike), style: numStyle(20, color: p.ink)),
                ),
            ],
          ),
        ],
        const SectionTitle('Sobre este treino'),
        SettingGroup(
          indent: SettingGroup.gems,
          children: [
            SettingRow(leading: const GemIcon(Icons.edit_note_rounded, Bloom.goldIpe), title: 'Observações', subtitle: a.notes.isEmpty ? 'Anote como foi' : a.notes, onTap: _editNotes, opens: true),
            SettingRow(leading: GemIcon(bike ? Icons.directions_bike_rounded : Icons.directions_run_rounded, Bloom.guara), title: 'Tipo de treino', subtitle: a.type, onTap: _pickType, opens: true),
            SettingRow(leading: const GemIcon(Icons.category_rounded, Bloom.hydrangea), title: 'Modalidade', subtitle: a.sport.label, onTap: _switchSport, trailing: Icon(Icons.swap_horiz_rounded, color: p.muted)),
            SettingRow(leading: const GemIcon(Icons.smartphone_rounded, Bloom.lake), title: 'Origem', subtitle: a.sourceFile == null ? a.source.label : '${a.source.label}: ${a.sourceFile}'),
          ],
        ),
      ],
    );
  }
}

/// Aviso discreto, no tom do papel.
class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_rounded, size: 22, color: p.youText),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 15, height: 1.4, color: p.ink))),
        ],
      ),
    );
  }
}

/// Parciais em barras: quanto mais longa, mais rápido o trecho.
class _Splits extends StatelessWidget {
  final List<Split> splits;
  final bool bike;
  final double chunkM;
  const _Splits({required this.splits, required this.bike, required this.chunkM});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final full = [for (final s in splits) if (s.distM >= chunkM - 1) s.paceSecPerKm];
    final fastest = full.isEmpty ? 0.0 : full.reduce(math.min);
    final slowest = full.isEmpty ? 1.0 : full.reduce(math.max);
    final range = math.max(1.0, slowest - fastest);
    final bestAt = full.length < 2 ? -1 : splits.indexWhere((s) => s.distM >= chunkM - 1 && s.paceSecPerKm == fastest);
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    return Column(
      children: [
        for (final (i, s) in splits.indexed)
          Builder(builder: (context) {
            final whole = s.distM >= chunkM - 1;
            final pace = s.paceSecPerKm;
            final frac = whole ? 0.42 + 0.58 * (1 - (pace - fastest) / range).clamp(0.0, 1.0) : 0.42 * (s.distM / chunkM).clamp(0.18, 1.0);
            final best = i == bestAt;
            final prev = i > 0 ? splits[i - 1].paceSecPerKm : null;
            final diff = prev == null ? null : (pace - prev).round();
            final name = whole ? '${s.km}' : Fmt.km(s.distM);
            return Semantics(
              label: 'km $name: ${Fmt.effort(pace, bike: bike)}${best ? ', o mais rápido' : ''}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3.5),
                child: Row(
                  children: [
                    SizedBox(width: 40 * k, child: Text(name, style: numStyle(20, color: p.muted))),
                    Expanded(
                      child: LayoutBuilder(builder: (context, c) {
                        final w = c.maxWidth * frac;
                        // Faixa curta demais para o número: ele vai ao lado.
                        final inside = w >= 72 * k;
                        final text = Text(bike ? Fmt.kmh(3600 / pace) : Fmt.pace(pace), style: numStyle(21, color: inside ? PaceColors.ink : p.ink, height: 1));
                        return Row(
                          children: [
                            SizedBox(
                              width: w,
                              height: 34 * k.clamp(1.0, 1.4),
                              child: Gel(
                                radius: 22,
                                color: best ? p.greens.vivid : p.greens.wash,
                                child: inside ? Container(alignment: Alignment.centerRight, padding: const EdgeInsets.symmetric(horizontal: 13), child: text) : null,
                              ),
                            ),
                            if (!inside) Padding(padding: const EdgeInsets.only(left: 8), child: text),
                          ],
                        );
                      }),
                    ),
                    SizedBox(
                      width: 58 * k,
                      child: Text(
                        bike ? Fmt.duration(s.sec) : (diff == null ? '' : (diff == 0 ? 'igual' : '${diff > 0 ? '+' : '−'}${diff.abs()} s')),
                        textAlign: TextAlign.end,
                        style: numStyle(18, color: bike || diff == null || diff == 0 ? p.muted : (diff < 0 ? p.greenText : p.youText), weight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

/// Recordes e medalhas desta corrida (com destaque quando acabou de terminar).
class _Highlights extends StatelessWidget {
  final int activityId;
  final bool fresh;
  const _Highlights({required this.activityId, required this.fresh});

  /// A marca que valia antes. Semana e mês crescem a cada treino: se a marca
  /// anterior já era deste mesmo período, o que conta é quanto ele tinha sem este.
  static String _beforeText(PersonalRecord now, PersonalRecord? before) {
    if (before == null) return 'Primeira vez nessa distância';
    final period = now.kind == RecordKind.biggestWeek || now.kind == RecordKind.biggestMonth;
    if (period && now.date.isAtSameMomentAs(before.date)) return 'Sem este treino eram ${recordValue(before)}';
    return 'Antes: ${recordValue(before)}, ${recordWhen(before).toLowerCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (!app.efforts.containsKey(activityId)) {
      return fresh && app.effortsBusy
          ? const Padding(padding: EdgeInsets.only(bottom: 18), child: LaneBusy())
          : const SizedBox.shrink();
    }
    final p = Pal.of(context);
    final broken = Records.brokenBy(activityId, app.activities, app.efforts);
    final brokenKeys = {for (final b in broken) b.now.key};
    final held = [
      for (final r in app.records.list)
        if (r.activityId == activityId && !brokenKeys.contains(r.key)) r
    ];
    final medals = [for (final b in app.badges) if (b.activityId == activityId) b];
    final hasOthers = app.activities.length > 1;
    final rows = <Widget>[
      for (final b in broken)
        if (b.before != null || hasOthers)
          _Line(
            title: Fmt.tie(b.now.label),
            sub: _beforeText(b.now, b.before),
            value: recordValue(b.now),
            gold: true,
          ),
      for (final r in held) _Line(title: Fmt.tie(r.label), sub: 'Seu recorde até hoje', value: recordValue(r)),
    ];
    if (rows.isEmpty && medals.isEmpty) return const SizedBox.shrink();
    final news = broken.where((b) => b.before != null).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rows.isNotEmpty) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      news > 0 ? (news == 1 ? 'Recorde batido' : '$news recordes batidos') : 'Marcas desta corrida',
                      style: wideStyle(19, color: p.ink, weight: FontWeight.w600),
                    ),
                  ),
                  if (news > 0) const Icon(Icons.emoji_events_rounded, color: PaceColors.gold, size: 28),
                ],
              ),
              const SizedBox(height: 6),
              ...rows,
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecordsScreen())),
                  child: const Text('Ver todos os recordes'),
                ),
              ),
            ],
            if (medals.isNotEmpty) ...[
              if (rows.isNotEmpty) const Groove(height: 20),
              Text(medals.length == 1 ? 'Medalha conquistada' : 'Medalhas conquistadas', style: wideStyle(17, color: p.ink, weight: FontWeight.w600)),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (k, m) in medals.indexed)
                      GestureDetector(
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AchievementsScreen())),
                        child: SizedBox(
                          width: 104,
                          child: Column(
                            children: [
                              fresh ? MedalDrop(delayMs: k * 180, child: BadgeMedal(badge: m, size: 78, shine: true)) : BadgeMedal(badge: m, size: 78),
                              const SizedBox(height: 6),
                              Text(m.title, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(fontSize: 13.5, height: 1.25, fontWeight: FontWeight.w600, color: p.ink)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final String title, value;
  final String? sub;
  final bool gold;
  const _Line({required this.title, required this.value, this.sub, this.gold = false});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(width: 7, height: 38, child: Gel(color: gold ? PaceColors.gold : p.gel, radius: 4)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w600, color: p.ink)),
                if (sub != null) Text(sub!, style: TextStyle(fontSize: 14, height: 1.3, color: p.muted)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(value, style: numStyle(26, color: p.ink)),
        ],
      ),
    );
  }
}

/// Junta parciais de 1 km em blocos de [km] km (o último pode ser menor).
List<Split> _group(List<Split> splits, int km) {
  if (km <= 1) return splits;
  final out = <Split>[];
  var dist = 0.0, sec = 0.0, total = 0.0;
  for (final s in splits) {
    dist += s.distM;
    sec += s.sec;
    total += s.distM;
    if (dist >= km * 1000 - 1) {
      out.add(Split(km: (total / 1000).round(), distM: dist, sec: sec));
      dist = 0;
      sec = 0;
    }
  }
  if (dist >= 10) out.add(Split(km: (total / 1000).ceil(), distM: dist, sec: sec));
  return out;
}
