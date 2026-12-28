import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/calc.dart';
import '../../domain/coach.dart';
import '../../domain/ghost.dart';
import '../../domain/home_widget_data.dart';
import '../../domain/models.dart';
import '../../domain/stats.dart';
import '../../services/recorder.dart';
import '../../services/weather.dart';
import '../../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/goal_editor.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import '../widgets/route_widgets.dart';
import '../widgets/settings.dart';
import '../widgets/start_button.dart';
import '../widgets/start_countdown.dart';
import '../widgets/voice_every.dart';
import '../world/brush.dart';
import '../world/front.dart';
import '../world/sky_now.dart';
import '../world/world_paint.dart';
import '../world/world_scene.dart';
import 'live_run_screen.dart';

/// Cenário da largada: rua nos dias úteis, parque no fim de semana e estrada no
/// pedal. [spot] é o trecho do bairro que aparece na contagem.
enum _Place {
  street(StartCountdown.street),
  park(StartCountdown.park),
  road(StartCountdown.avenue);

  final double spot;
  const _Place(this.spot);

  static _Place of(Sport sport, DateTime now) => sport == Sport.bike ? road : (now.weekday >= DateTime.saturday ? park : street);
}

/// Preparação do treino: a rua (ou o parque, no fim de semana) à sua frente e o
/// botão embaixo. Permissões, sinal de GPS e opções ficam à mão.
class RunSetupScreen extends StatefulWidget {
  /// Se a aba está visível (liga a prévia do GPS só quando necessário).
  final bool active;
  const RunSetupScreen({super.key, this.active = true});

  /// Permite fixar o horário nas prints de teste.
  static DateTime Function() clock = DateTime.now;

  @override
  State<RunSetupScreen> createState() => _RunSetupScreenState();
}

class _RunSetupScreenState extends State<RunSetupScreen> with WidgetsBindingObserver {
  GoalType _goal = GoalType.none;
  double _goalKm = 5;
  int _goalMin = 30;
  double _autoLap = 0;
  bool _autoPause = true;
  bool _voice = true;
  final Map<Sport, String> _typeBy = {Sport.run: trainingTypes.first, Sport.bike: bikeTypes.first};
  Sport get _sport => context.read<AppState>().sport;
  String get _type => _typeBy[_sport]!;
  set _type(String v) => _typeBy[_sport] = v;

  LocationPermission? _perm;
  bool _serviceOn = true;
  bool? _batteryOk;
  double? _accuracy;
  StreamSubscription<Position>? _preview;
  bool _visible = false;
  bool _starting = false;
  RunPreset? _applied;
  bool _restored = false;
  String? _savedSnap;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatus();
    _restore();
    // Atualiza o céu a cada minuto (cores mudam aos poucos).
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && widget.active) setState(() {});
    });
  }

  /// Volta os últimos ajustes usados (tipo, meta e opções da corrida).
  Future<void> _restore() async {
    try {
      final raw = await context.read<AppState>().db.getKv('run_setup');
      if (raw != null && mounted) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        setState(() {
          final ty = j['type'] as String?;
          if (ty != null && trainingTypes.contains(ty)) _typeBy[Sport.run] = ty;
          final tb = j['type_bike'] as String?;
          if (tb != null && bikeTypes.contains(tb)) _typeBy[Sport.bike] = tb;
          _goal = GoalType.values[((j['goal'] as num?) ?? 0).toInt().clamp(0, GoalType.values.length - 1)];
          _goalKm = ((j['km'] as num?) ?? 5).toDouble();
          _goalMin = ((j['min'] as num?) ?? 30).toInt();
          _autoLap = ((j['lap'] as num?) ?? 0).toDouble();
          _autoPause = j['pause'] != false;
          _voice = j['voice'] != false;
          _ghostMode = ((j['ghost'] as num?) ?? 0).toInt().clamp(0, 2);
          _ghostRunId = (j['ghost_run'] as num?)?.toInt();
          _ghostRunLabel = j['ghost_label'] as String?;
          _targetPace = ((j['target_pace'] as num?) ?? 330).toDouble();
          if (_ghostMode == 1 && _ghostRunId == null) _ghostMode = 0;
        });
      }
    } catch (_) {}
    _restored = true;
  }

  /// Guarda os ajustes sempre que mudam (exceto quando vieram de um treino do plano).
  void _persist(AppState app) {
    if (!_restored || _applied != null) return;
    final snap = jsonEncode({
      'type': _typeBy[Sport.run],
      'type_bike': _typeBy[Sport.bike],
      'goal': _goal.index,
      'km': _goalKm,
      'min': _goalMin,
      'lap': _autoLap,
      'pause': _autoPause,
      'voice': _voice,
      'ghost': _ghostMode,
      'ghost_run': _ghostRunId,
      'ghost_label': _ghostRunLabel,
      'target_pace': _targetPace,
    });
    if (snap == _savedSnap) return;
    _savedSnap = snap;
    app.db.setKv('run_setup', snap);
  }

  /// O treino escolhido, em uma frase curta.
  String _summary(AppState app) => [
        _type,
        switch (_goal) {
          GoalType.none => null,
          GoalType.distance => 'meta de ${Fmt.kmShort(_goalKm * 1000)} km',
          GoalType.time => 'meta de $_goalMin min',
        },
        if (_ghostMode == 1 && _ghostRunId != null) 'contra o fantasma',
        if (_ghostMode == 2) 'alvo ${Fmt.pace(_targetPace)}',
        if (!_voice) 'sem voz' else 'voz a cada ${app.sport == Sport.bike ? app.bikeVoiceEveryKm : app.voiceEveryKm} km',
      ].nonNulls.join(', ');

  // ---------------- Fantasma ----------------

  /// 0 = sem adversário · 1 = treino anterior · 2 = ritmo-alvo.
  int _ghostMode = 0;
  int? _ghostRunId;
  String? _ghostRunLabel;
  double _targetPace = 330;

  static String _ghostLabelFor(Activity a) => 'Seu treino de ${Fmt.dayMonth(a.start.toLocal())}';

  /// Escolhe o treino anterior: sugestão (seu melhor na distância da meta) e recentes.
  Future<void> _pickGhostRun(void Function(VoidCallback) upd) async {
    final app = context.read<AppState>();
    final all = app.listFor(app.sport).where((a) => a.preview.isNotEmpty && a.distanceM >= 300).toList();
    if (all.isEmpty) {
      showSnack(context, 'Ainda não há treinos com trajeto para usar como fantasma.');
      return;
    }
    final target = _goal == GoalType.distance ? _goalKm * 1000 : null;
    Activity? best;
    if (target != null) {
      for (final a in all) {
        if ((a.distanceM - target).abs() <= target * 0.15 && a.paceSecPerKm != null) {
          if (best == null || a.paceSecPerKm! < best.paceSecPerKm!) best = a;
        }
      }
    }
    final recent = all.take(40).toList();
    final picked = await showModalBottomSheet<Activity>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SheetBody(
        title: 'Correr contra qual treino?',
        subtitle: 'O fantasma refaz esse treino no mesmo ritmo, metro a metro, e aparece no mapa.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (best != null) ...[
              Text('Seu melhor perto de ${Fmt.kmShort(target!)} km', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Pal.of(ctx).muted)),
              const SizedBox(height: 8),
              SettingGroup(children: [_GhostRunTile(a: best, selected: best.id == _ghostRunId, onTap: () => Navigator.pop(ctx, best))]),
              const SizedBox(height: 20),
              Text('Treinos recentes', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Pal.of(ctx).muted)),
              const SizedBox(height: 8),
            ],
            SettingGroup(children: [
              for (final a in recent) _GhostRunTile(a: a, selected: a.id == _ghostRunId, onTap: () => Navigator.pop(ctx, a)),
            ]),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    upd(() {
      _ghostMode = 1;
      _ghostRunId = picked.id;
      _ghostRunLabel = _ghostLabelFor(picked);
    });
  }

  /// Clima para as frases do Guará (só se a leitura for recente).
  static CoachWeather _coachWeather(WeatherNow? w) {
    if (w == null || DateTime.now().difference(w.fetchedAt).inMinutes > 90) return CoachWeather.none;
    if (w.wet) return CoachWeather.rain;
    if (w.tempC >= 29) return CoachWeather.hot;
    if (w.tempC <= 13) return CoachWeather.cold;
    return CoachWeather.none;
  }

  /// Monta o fantasma escolhido (lendo o trajeto do treino anterior).
  Future<Ghost?> _buildGhost() async {
    if (_ghostMode == 2) return Ghost.pace(_targetPace);
    final id = _ghostRunId;
    if (_ghostMode != 1 || id == null) return null;
    final app = context.read<AppState>();
    try {
      final a = await app.db.getActivity(id);
      if (a == null) return null;
      final g = Ghost.fromRun(a, await app.db.getPoints(id), label: _ghostLabelFor(a));
      if (g == null && mounted) showSnack(context, 'Esse treino não tem trajeto suficiente para o fantasma.');
      return g;
    } catch (_) {
      return null;
    }
  }

  /// Treino e ajustes numa folha que sobe de baixo (duas abas).
  Future<void> _openSettings() async {
    HapticFeedback.selectionClick();
    var tab = 0;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(builder: (context, setSheet) {
        void upd(VoidCallback fn) {
          setState(fn);
          setSheet(() {});
        }

        final app = context.watch<AppState>();
        return SheetBody(
          footer: FilledButton(onPressed: () => Navigator.pop(sheetCtx), child: const Text('Pronto')),
          header: LaneSwitch<int>(
            options: [
              (value: 0, label: 'Treino', icon: null),
              (value: 1, label: app.sport == Sport.bike ? 'Ajustes do pedal' : 'Ajustes da corrida', icon: null),
            ],
            value: tab,
            onChanged: (v) => setSheet(() => tab = v),
          ),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: tab == 0 ? _trainingTab(app, upd) : _optionsTab(app, upd),
          ),
        );
      }),
    );
  }

  Widget _trainingTab(AppState app, void Function(VoidCallback) upd) {
    final p = Pal.of(context);
    final bike = app.sport == Sport.bike;
    final note = TextStyle(fontSize: 14.5, height: 1.4, color: p.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Tipo de treino'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final ty in app.sport.types) PickPill(text: ty, selected: ty == _type, onTap: () => upd(() => _type = ty))],
        ),
        const SectionTitle('Meta'),
        LaneSwitch<GoalType>(
          options: const [
            (value: GoalType.none, label: 'Livre', icon: null),
            (value: GoalType.distance, label: 'Distância', icon: null),
            (value: GoalType.time, label: 'Tempo', icon: null),
          ],
          value: _goal,
          onChanged: (g) => upd(() => _goal = g),
        ),
        const SizedBox(height: 10),
        switch (_goal) {
          GoalType.distance => GoalEditor(byTime: false, value: _goalKm, onChanged: (v) => upd(() => _goalKm = v)),
          GoalType.time => GoalEditor(byTime: true, value: _goalMin.toDouble(), onChanged: (v) => upd(() => _goalMin = v.round())),
          GoalType.none => Text(bike ? 'Pedale o quanto quiser e encerre quando der.' : 'Corra o quanto quiser e encerre quando der.', style: note),
        },
        const SectionTitle('Adversário'),
        LaneSwitch<int>(
          options: const [
            (value: 0, label: 'Nenhum', icon: null),
            (value: 1, label: 'Fantasma', icon: null),
            (value: 2, label: 'Ritmo-alvo', icon: null),
          ],
          value: _ghostMode,
          onChanged: (m) {
            if (m == 1 && _ghostRunId == null) {
              _pickGhostRun(upd);
            } else {
              upd(() => _ghostMode = m);
            }
          },
        ),
        const SizedBox(height: 10),
        if (_ghostMode == 0) Text('Só você e o relógio. Ou desafie um treino seu, ou um ritmo.', style: note),
        if (_ghostMode == 1)
          SettingGroup(children: [
            SettingRow(
              title: _ghostRunLabel ?? 'Escolher treino',
              subtitle: 'Você vê quem está na frente, e o fantasma corre no mapa',
              onTap: () => _pickGhostRun(upd),
              trailing: Text('Trocar', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.mintText)),
            ),
          ]),
        if (_ghostMode == 2)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                _PaceStep(icon: Icons.remove_rounded, label: 'Mais rápido', onTap: _targetPace <= 150 ? null : () => upd(() => _targetPace = (_targetPace - 5).clamp(150, 900))),
                Expanded(
                  child: Column(
                    children: [
                      Text(Fmt.pace(_targetPace), style: numStyle(64, color: p.ink, height: 1)),
                      Text(bike ? 'por km, ou ${Fmt.kmh(3600 / _targetPace)} km/h' : 'por km', style: TextStyle(fontSize: 14.5, color: p.muted)),
                    ],
                  ),
                ),
                _PaceStep(icon: Icons.add_rounded, label: 'Mais devagar', onTap: _targetPace >= 900 ? null : () => upd(() => _targetPace = (_targetPace + 5).clamp(150, 900))),
              ],
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _optionsTab(AppState app, void Function(VoidCallback) upd) {
    final bike = app.sport == Sport.bike;
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: SettingGroup(
        children: [
          SettingSwitch(
            title: 'Modo prioridade',
            subtitle: 'Confere GPS preciso, bateria e notificações antes de iniciar',
            value: app.priorityMode,
            onChanged: (v) => upd(() => app.setPriorityMode(v)),
          ),
          SettingSwitch(
            title: 'Pausa automática',
            subtitle: 'Pausa quando você para no semáforo',
            value: _autoPause,
            onChanged: (v) => upd(() => _autoPause = v),
          ),
          SettingChoice<double>(
            title: 'Volta automática',
            value: _autoLap,
            options: [
              (value: 0.0, label: 'Desligada', hint: null),
              (value: 1000.0, label: 'A cada 1 km', hint: null),
              (value: 5000.0, label: 'A cada 5 km', hint: null),
              if (bike || _autoLap == 10000) (value: 10000.0, label: 'A cada 10 km', hint: null),
            ],
            onChanged: (v) => upd(() => _autoLap = v),
          ),
          SettingSwitch(
            title: 'Avisos por voz',
            subtitle: bike ? 'Tempo, distância, velocidade e incentivo' : 'Tempo, distância, ritmo e incentivo',
            value: _voice,
            onChanged: (v) => upd(() => _voice = v),
          ),
          if (_voice)
            bike
                ? VoiceEveryRow(value: app.bikeVoiceEveryKm, onChanged: app.setBikeVoiceEveryKm, options: VoiceEveryRow.bikeOptions)
                : VoiceEveryRow(value: app.voiceEveryKm, onChanged: app.setVoiceEveryKm),
          SettingChoice<CoachStyle>(
            title: 'Incentivo',
            subtitle: app.coachStyle.hint,
            value: app.coachStyle,
            options: [for (final s in CoachStyle.values) (value: s, label: s.label.split(' ').first, hint: s.hint)],
            onChanged: app.setCoachStyle,
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _preview?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
      context.read<AppState>().cloudTick();
    } else if (state == AppLifecycleState.paused) {
      _stopPreview();
    }
  }

  bool get _isTabVisible => widget.active;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPreview();
  }

  @override
  void didUpdateWidget(RunSetupScreen old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _syncPreview();
  }

  void _syncPreview() {
    final rec = context.read<Recorder>();
    final shouldRun = _isTabVisible && _hasPermission && _serviceOn && !rec.isActive;
    if (shouldRun && _preview == null) {
      _preview = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 0),
      ).listen((p) {
        if (mounted) setState(() => _accuracy = p.accuracy);
      }, onError: (Object _) {});
    } else if (!shouldRun && _preview != null) {
      _stopPreview();
    }
    _visible = shouldRun;
  }

  void _stopPreview() {
    _preview?.cancel();
    _preview = null;
  }

  bool get _hasPermission => _perm == LocationPermission.always || _perm == LocationPermission.whileInUse;

  Future<void> _refreshStatus() async {
    LocationPermission perm;
    bool on;
    try {
      perm = await Geolocator.checkPermission();
      on = await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      return; // plataforma sem GPS (ex.: testes)
    }
    bool? battery;
    try {
      battery = await ph.Permission.ignoreBatteryOptimizations.isGranted;
    } catch (_) {
      battery = null;
    }
    if (!mounted) return;
    setState(() {
      _perm = perm;
      _serviceOn = on;
      _batteryOk = battery;
    });
    _syncPreview();
  }

  Future<void> _askLocation() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.location_on_outlined),
        title: const Text('Localização durante a corrida'),
        content: const Text(
          'O PACE usa o GPS para medir a distância e o ritmo e desenhar o percurso. '
          'A localização só é usada enquanto uma corrida está sendo gravada e fica salva apenas no seu celular.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Agora não')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Permitir')),
        ],
      ),
    );
    if (ok != true) return;
    final perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.deniedForever) {
      await Geolocator.openAppSettings();
    } else {
      await Geolocator.requestPermission();
    }
    try {
      await ph.Permission.notification.request();
    } catch (_) {}
    await _refreshStatus();
  }

  /// Confere o que costuma fazer uma corrida "não gravar" e ajuda a corrigir:
  /// localização precisa, bateria sem restrição e notificação permitida.
  Future<bool> _priorityCheck() async {
    Future<List<_Check>> run() async {
      var precise = true;
      try {
        precise = await Geolocator.getLocationAccuracy() != LocationAccuracyStatus.reduced;
      } catch (_) {}
      var battery = true;
      try {
        battery = await ph.Permission.ignoreBatteryOptimizations.isGranted;
      } catch (_) {}
      var notif = true;
      try {
        notif = await ph.Permission.notification.isGranted;
      } catch (_) {}
      var always = false;
      try {
        always = await Geolocator.checkPermission() == LocationPermission.always;
      } catch (_) {}
      return [
        _Check(
          'Localização precisa',
          precise ? 'Ativada' : 'Está como "aproximada": o GPS não consegue medir a distância',
          precise,
          critical: true,
          fix: () async {
            await Geolocator.openAppSettings();
          },
          fixLabel: 'Abrir ajustes',
        ),
        _Check(
          'Bateria sem restrição',
          battery ? 'O celular não vai fechar o PACE no meio do treino' : 'A economia de bateria pode fechar o PACE com a tela bloqueada',
          battery,
          critical: true,
          fix: () async {
            try {
              await ph.Permission.ignoreBatteryOptimizations.request();
            } catch (_) {
              await ph.openAppSettings();
            }
          },
          fixLabel: 'Permitir',
        ),
        _Check(
          'Notificação do treino',
          notif ? 'Mantém a gravação ativa com a tela bloqueada' : 'Sem ela o Android pode parar o GPS em segundo plano',
          notif,
          critical: true,
          fix: () async {
            final r = await ph.Permission.notification.request();
            if (r.isPermanentlyDenied) await ph.openAppSettings();
          },
          fixLabel: 'Permitir',
        ),
        _Check(
          'Localização "o tempo todo"',
          always ? 'Ativada' : 'Recomendado: em alguns celulares evita a pausa do GPS (Ajustes › Permissões › Localização)',
          always,
          critical: false,
          fix: () async {
            await Geolocator.openAppSettings();
          },
          fixLabel: 'Abrir ajustes',
        ),
      ];
    }

    var checks = await run();
    if (checks.every((c) => c.ok || !c.critical)) return true;
    if (!mounted) return false;
    final go = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final p = Pal.of(ctx);
        final pending = checks.where((c) => !c.ok && c.critical).length;
        return SheetBody(
          title: 'Para gravar até o fim',
          subtitle: pending == 0
              ? 'Tudo pronto. O treino não vai se perder no meio.'
              : 'Falta ajustar ${pending == 1 ? 'um item' : '$pending itens'} no celular.',
          footer: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(style: goStyle, onPressed: () => Navigator.pop(ctx, true), child: Text(pending == 0 ? 'Iniciar' : 'Iniciar mesmo assim')),
              TextButton(
                onPressed: () async {
                  final again = await run();
                  set(() => checks = again);
                },
                child: const Text('Conferir de novo'),
              ),
            ],
          ),
          child: SettingGroup(
            children: [
              for (final c in checks)
                SettingRow(
                  leading: Icon(
                    c.ok ? Icons.check_circle_rounded : (c.critical ? Icons.error_rounded : Icons.info_rounded),
                    size: 28,
                    color: c.ok ? p.mintBar : (c.critical ? p.you : p.muted),
                  ),
                  title: c.title,
                  subtitle: c.detail,
                  trailing: c.ok
                      ? null
                      : TextButton(
                          onPressed: () async {
                            await c.fix();
                            // Volta dos ajustes do sistema: confere de novo.
                            await Future<void>.delayed(const Duration(milliseconds: 400));
                            final again = await run();
                            set(() => checks = again);
                          },
                          child: Text(c.fixLabel),
                        ),
                ),
            ],
          ),
        );
      }),
    );
    await _refreshStatus();
    return go == true;
  }

  Future<void> _askBattery() async {
    try {
      await ph.Permission.ignoreBatteryOptimizations.request();
    } catch (_) {
      await ph.openAppSettings();
    }
    await _refreshStatus();
  }

  Future<void> _start({bool force = false}) async {
    if (_starting) return;
    final rec = context.read<Recorder>();
    if (!_hasPermission) {
      await _askLocation();
      if (!_hasPermission) return;
    }
    if (!_serviceOn) {
      await Geolocator.openLocationSettings();
      return;
    }
    // Modo prioridade: só começa com tudo pronto para gravar até o fim.
    if (!force && context.read<AppState>().priorityMode) {
      final go = await _priorityCheck();
      if (!go || !mounted) return;
    }
    final acc = _accuracy;
    if (!force && (acc == null || acc > GpsFilter.maxAccuracyM)) {
      if (!mounted) return;
      final go = await confirmDialog(
        context,
        title: acc == null ? 'Ainda procurando o GPS' : 'Sinal de GPS fraco',
        message: 'Para medir com precisão, espere o sinal ficar "Bom" ao ar livre. '
            'Se iniciar agora, os primeiros metros podem não ser registrados.',
        confirm: 'Iniciar mesmo assim',
      );
      if (!go) return;
    }
    if (!mounted) return;
    final app = context.read<AppState>(), at = RunSetupScreen.clock();
    if (!await showStartCountdown(context, sky: skyNow(app, at).sky, spot: _Place.of(app.sport, at).spot)) return;
    if (!mounted) return;
    setState(() => _starting = true);
    try {
      try {
        await ph.Permission.notification.request();
      } catch (_) {}
      _stopPreview();
      final ghost = await _buildGhost();
      if (!mounted) return;
      final cfg = RunConfig(
        ghost: ghost,
        goalType: _goal,
        goalValue: switch (_goal) {
          GoalType.distance => _goalKm * 1000,
          GoalType.time => _goalMin * 60.0,
          GoalType.none => 0.0,
        },
        autoLapM: _autoLap,
        autoPause: _autoPause,
        voice: _voice,
        type: _type,
        sport: _sport,
        coachStyle: context.read<AppState>().coachStyle,
        weather: _coachWeather(context.read<AppState>().weather),
        streakWeeks: _sport == Sport.run ? HomeWidgetData.streakWeeks(context.read<AppState>().activities, DateTime.now()) : 0,
        longestM: context.read<AppState>().listFor(_sport).fold<double>(0, (m, a) => a.distanceM > m ? a.distanceM : m),
        voiceEveryKm: _sport == Sport.bike ? context.read<AppState>().bikeVoiceEveryKm : context.read<AppState>().voiceEveryKm,
      );
      context.read<AppState>().clearPreset();
      _applied = null;
      await rec.start(cfg);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LiveRunScreen()));
    } finally {
      if (mounted) setState(() => _starting = false);
      _syncPreview();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rec = context.watch<Recorder>();
    // Liga/desliga a prévia do GPS quando a aba muda.
    final vis = _isTabVisible && _hasPermission && _serviceOn && !rec.isActive;
    if (vis != _visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncPreview();
      });
    }

    final now = RunSetupScreen.clock();
    final app = context.watch<AppState>();
    final at = skyNow(app, now);
    final sky = at.sky;
    _persist(app);
    // Previsão do tempo (a cada 30 min, só com a tela visível).
    if (widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<AppState>().refreshWeather(at.lat, at.lon);
      });
    }
    // Treino escolhido num plano: preenche tipo e meta uma vez.
    final preset = app.pendingPreset;
    if (preset != null && !identical(preset, _applied)) {
      _applied = preset;
      // Planos de treino são de corrida.
      if (app.sport != Sport.run) {
        WidgetsBinding.instance.addPostFrameCallback((_) => app.setSport(Sport.run));
      }
      _typeBy[Sport.run] = trainingTypes.contains(preset.type) ? preset.type : trainingTypes.first;
      if (preset.byTime) {
        _goal = GoalType.time;
        _goalMin = preset.value.round();
      } else {
        _goal = GoalType.distance;
        _goalKm = preset.value;
      }
    }

    final place = _Place.of(app.sport, now);
    final phrase = sportPhrase(sky.phrase, app.sport);
    final day = _dayLine(Fmt.weekdayDate(now.toUtc()).split(',').first, sky.label, sky.weather);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBars(lightStatus: true, nav: Pal.of(context).card),
      child: Scaffold(
        backgroundColor: sky.look.grass,
        body: LayoutBuilder(builder: (context, c) {
          final horizon = (c.maxHeight * 0.455).clamp(210.0, 460.0);
          // O sol e a lua ficam abaixo da frase, nunca atrás dela.
          final scaler = MediaQuery.textScalerOf(context), wide = c.maxWidth - 40;
          final said = MediaQuery.paddingOf(context).top + 14 + math.max(46, textHeight(day, _dayStyle, wide - 116, scaler)) + textHeight(balanceLines(phrase, _phraseStyle, wide, scaler), _phraseStyle, wide, scaler);
          final body = Offset(c.maxWidth * sky.bodyAt.x, math.max(sky.bodyAt.y * horizon, said + c.maxWidth * 0.07 + 10));
          return Stack(
            children: [
              Positioned.fill(
                child: StillScene(
                  sceneKey: (skyKey(sky), horizon.round(), body.dy.round()),
                  paint: (g, s) {
                    paintSky(g, s, horizon, sky, body: body);
                    paintSerra(g, s, horizon, sky);
                    paintField(g, s, horizon, sky.look);
                  },
                ),
              ),
              Positioned.fill(child: LivingSky(info: sky, horizon: horizon, running: widget.active, part: SkyPart.back)),
              // Rua nos dias úteis, parque no fim de semana, estrada no pedal.
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: motionOn(context) ? 420 : 0),
                  child: StillScene(
                    key: ValueKey(place),
                    sceneKey: (skyKey(sky), place, horizon.round()),
                    paint: (g, s) => switch (place) {
                      _Place.street => paintStreetFront(g, s, horizon, Brush(g, sky.look)),
                      _Place.park => paintParkFront(g, s, horizon, Brush(g, sky.look)),
                      _Place.road => paintRoadFront(g, s, horizon, Brush(g, sky.look)),
                    },
                  ),
                ),
              ),
              Positioned.fill(child: LivingSky(info: sky, horizon: horizon, running: widget.active, part: SkyPart.front)),
              SafeArea(
                bottom: false,
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: IntrinsicHeight(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _header(app, phrase, day, wide),
                              const Spacer(),
                              const SizedBox(height: 24),
                              if (rec.isActive) _active(rec) else ..._ready(app, now),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  static const _dayStyle = TextStyle(fontFamily: kTextFont, fontSize: 15, height: 1.3, fontWeight: FontWeight.w500, color: Colors.white);
  static final _phraseStyle = wideStyle(27, color: Colors.white);

  /// "Sábado, 24°, ensolarado" ou, sem previsão, "Sábado, manhã".
  static String _dayLine(String day, String moment, WeatherNow? w) {
    final wind = w != null && w.windy && !w.wet ? ', vento forte' : '';
    return w == null ? '$day, $moment' : '$day, ${w.tempC.round()}°, ${w.label.toLowerCase()}$wind';
  }

  Widget _header(AppState app, String phrase, String day, double width) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(day, style: _dayStyle),
            ),
            const SizedBox(width: 12),
            Opacity(
              opacity: _applied != null && app.sport == Sport.run ? 0.5 : 1,
              child: SizedBox(
                width: 104,
                child: LaneSwitch<Sport>(
                  onScene: true,
                  iconsOnly: true,
                  height: 46,
                  options: const [
                    (value: Sport.run, label: 'Corrida', icon: Icons.directions_run_rounded),
                    (value: Sport.bike, label: 'Pedal', icon: Icons.directions_bike_rounded),
                  ],
                  value: app.sport,
                  onChanged: (s) {
                    // Com um treino do plano carregado, a modalidade é corrida.
                    if (_applied != null && app.sport == Sport.run) return;
                    app.setSport(s);
                  },
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        // Largura toda para a frase: nenhuma palavra quebra no meio nem fica sozinha.
        Text(balanceLines(phrase, _phraseStyle, width, MediaQuery.textScalerOf(context)), style: _phraseStyle),
      ],
    );
  }

  /// Já existe um treino gravando: o botão volta para ele.
  Widget _active(Recorder rec) => Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Slab(
          color: const Color(0xE607140F),
          radius: Radii.sheet,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Guara(pose: GuaraPose.run, size: 84, shadow: false),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${rec.isBike ? 'Pedal' : 'Corrida'} em andamento', style: wideStyle(18, color: Colors.white)),
                        Text('${Fmt.km(rec.distance)} km', style: numStyle(40, color: Colors.white, height: 1.1)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: goStyle,
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LiveRunScreen())),
                child: Text(rec.isBike ? 'Abrir pedal' : 'Abrir corrida'),
              ),
            ],
          ),
        ),
      );

  List<Widget> _ready(AppState app, DateTime now) {
    final bike = app.sport == Sport.bike;
    final double prog;
    final String caption, say;
    if (bike) {
      final wk = PeriodStats.of(Periods.between(app.rides, Periods.weekStart(now), now.add(const Duration(days: 1)))).distanceM;
      prog = 0;
      caption = wk <= 0 ? '' : '${Fmt.kmShort(wk)} km na semana';
      say = 'Iniciar pedal. $caption';
    } else {
      final goal = app.profile.weeklyGoalKm;
      final km = app.weekStats(now).distanceM / 1000;
      prog = goal > 0 ? km / goal : 0;
      caption = goal <= 0 ? '' : (prog >= 1 ? 'Meta batida' : '${Fmt.kmShort(km * 1000)} de ${Fmt.kmShort(goal * 1000)} km');
      say = 'Iniciar corrida. Na semana: $caption';
    }
    return [
      if (!_hasPermission)
        _Notice(text: 'Permita a localização para gravar seus treinos com GPS.', action: 'Permitir', onTap: _askLocation)
      else if (!_serviceOn)
        _Notice(
          text: 'A localização do celular está desligada.',
          action: 'Ligar',
          onTap: () async {
            await Geolocator.openLocationSettings();
          },
        ),
      if (_batteryOk == false)
        _Notice(
          text: 'A economia de bateria pode parar a gravação com a tela bloqueada.',
          action: 'Ajustar',
          onTap: _askBattery,
        ),
      if (_applied != null) _planCard(app),
      Center(child: _SummaryPill(text: _summary(app), onTap: _openSettings)),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(
            child: Align(
              alignment: const Alignment(-0.35, 0),
              child: _GpsMeter(accuracy: _hasPermission && _serviceOn ? _accuracy : null, off: !_hasPermission || !_serviceOn),
            ),
          ),
          StartButton(onTap: _starting ? null : () => _start(), progress: prog, caption: caption, semantics: say),
          Expanded(
            child: Align(
              alignment: const Alignment(0.35, 0),
              child: _SideAction(
                key: const ValueKey('run-settings'),
                icon: Icons.settings_rounded,
                label: 'Ajustes',
                tooltip: 'Treino e ajustes',
                onTap: _openSettings,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  Widget _planCard(AppState app) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Panel(
          padding: const EdgeInsets.fromLTRB(18, 12, 6, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_applied!.label, style: const TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w700, color: PaceColors.mintDark)),
                    const SizedBox(height: 2),
                    Text(
                      app.plan?.plan?.sessions[_applied!.sessionIndex].detail ?? '',
                      style: const TextStyle(fontSize: 15, height: 1.35, color: PaceColors.ink),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Correr sem o plano',
                onPressed: () {
                  app.clearPreset();
                  setState(() {
                    _applied = null;
                    _goal = GoalType.none;
                    _typeBy[Sport.run] = trainingTypes.first;
                  });
                },
                icon: const Icon(Icons.close_rounded, color: PaceColors.muted),
              ),
            ],
          ),
        ),
      );
}

/// Aviso que pede uma providência antes da largada.
class _Notice extends StatelessWidget {
  final String text;
  final String action;
  final VoidCallback onTap;
  const _Notice({required this.text, required this.action, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Panel(
          padding: const EdgeInsets.fromLTRB(18, 10, 8, 10),
          child: Row(
            children: [
              const Icon(Icons.error_rounded, color: PaceColors.you, size: 26),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: const TextStyle(color: PaceColors.ink, fontSize: 15, height: 1.35))),
              TextButton(onPressed: onTap, child: Text(action)),
            ],
          ),
        ),
      );
}

/// Ação ao lado do botão de largada: ícone solto, com o nome embaixo.
class _SideAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  const _SideAction({super.key, required this.icon, required this.label, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkResponse(
          onTap: onTap,
          radius: 44,
          child: SizedBox(
            width: 68,
            height: 68,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 32, color: Colors.white),
                const SizedBox(height: 3),
                FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 13.5, height: 1.1, fontWeight: FontWeight.w600, color: Colors.white))),
              ],
            ),
          ),
        ),
      );
}

/// Sinal do GPS; toque para ver a precisão em metros. Pulsa enquanto procura.
class _GpsMeter extends StatefulWidget {
  final double? accuracy;
  final bool off;
  const _GpsMeter({required this.accuracy, required this.off});

  @override
  State<_GpsMeter> createState() => _GpsMeterState();
}

class _GpsMeterState extends State<_GpsMeter> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), lowerBound: 0.35, value: 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_GpsMeter old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final seek = widget.accuracy == null && !widget.off && motionOn(context);
    if (seek && !_c.isAnimating) _c.repeat(reverse: true);
    if (!seek && (_c.isAnimating || _c.value < 1)) _c.value = 1;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.accuracy;
    final good = a != null && a <= GpsFilter.maxAccuracyM;
    final label = widget.off ? 'Sem GPS' : (a == null ? 'Buscando' : 'GPS ${GpsFilter.quality(a).toLowerCase()}');
    return Tooltip(
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 3),
      message: widget.off ? 'Localização desligada ou sem permissão' : (a == null ? 'Procurando os satélites' : 'Precisão de ${a.round()} m'),
      child: SizedBox(
        width: 68,
        height: 68,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FadeTransition(
              opacity: _c,
              child: Icon(widget.off ? Icons.gps_off_rounded : (good ? Icons.gps_fixed_rounded : Icons.gps_not_fixed_rounded), size: 32, color: Colors.white),
            ),
            const SizedBox(height: 3),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 13.5, height: 1.1, fontWeight: FontWeight.w600, color: Colors.white))),
          ],
        ),
      ),
    );
  }
}

/// Adapta a frase do céu para o pedal ("correr" vira "pedalar").
String sportPhrase(String s, Sport sport) {
  if (sport == Sport.run) return s;
  const map = {
    'Corrida noturna pede roupa refletiva': 'Pedal noturno pede luz e refletivo',
    'Corra com': 'Pedale com',
    'correndo': 'pedalando',
    'correr': 'pedalar',
  };
  var out = s;
  map.forEach((k, v) => out = out.replaceAll(k, v));
  return out;
}

/// Resumo do treino escolhido (toque abre os ajustes).
class _SummaryPill extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  const _SummaryPill({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Treino: $text. Toque para ajustar.',
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: const Color(0xB307211A),
          borderRadius: BorderRadius.circular(23),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14.5, height: 1.25, fontWeight: FontWeight.w600, color: Colors.white),
              ),
            ),
          ),
        ),
      );
}

/// Passo do ritmo-alvo.
class _PaceStep extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _PaceStep({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return IconButton(
      tooltip: label,
      onPressed: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap!();
            },
      style: IconButton.styleFrom(backgroundColor: p.mintSoft, foregroundColor: p.mintText, fixedSize: const Size(58, 58)),
      icon: Icon(icon, size: 28),
    );
  }
}

/// Um item da conferência do modo prioridade.
class _Check {
  final String title;
  final String detail;
  final bool ok;
  final bool critical;
  final Future<void> Function() fix;
  final String fixLabel;
  const _Check(this.title, this.detail, this.ok, {required this.critical, required this.fix, required this.fixLabel});
}

/// Treino na lista de escolha do fantasma.
class _GhostRunTile extends StatelessWidget {
  final Activity a;
  final bool selected;
  final VoidCallback onTap;
  const _GhostRunTile({required this.a, required this.onTap, this.selected = false});

  @override
  Widget build(BuildContext context) => SettingRow(
        onTap: onTap,
        leading: RouteThumbnail(points: a.previewPoints, size: 46, strokeWidth: 2.4),
        title: '${Fmt.km(a.distanceM)} km em ${Fmt.duration(a.movingSec)}',
        subtitle: '${Fmt.day(a.start, DateTime.now())}, ${Fmt.effort(a.paceSecPerKm, bike: a.isBike)}',
        trailing: selected ? Icon(Icons.check_circle_rounded, color: Pal.of(context).mintBar) : null,
      );
}
