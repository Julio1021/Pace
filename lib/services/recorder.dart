import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../core/format.dart';
import '../data/database.dart';
import '../domain/black_box.dart';
import '../domain/calc.dart';
import '../domain/coach.dart';
import '../domain/fix_gate.dart';
import '../domain/ghost.dart';
import '../domain/home_widget_data.dart';
import '../domain/models.dart';
import 'home_widget.dart';
import 'native_track.dart';
import 'phone.dart';
import 'rec_diag.dart';
import 'run_notification.dart';
import 'speech.dart';
import 'voice.dart';

part 'recorder_live.dart';

enum GoalType { none, distance, time }

/// Opções escolhidas antes de iniciar a corrida.
class RunConfig {
  final GoalType goalType;
  final double goalValue; // metros (distância) ou segundos (tempo)
  final double autoLapM; // 0 = desligada
  final bool autoPause;
  final bool voice;
  final String type;
  final CoachStyle coachStyle;

  /// Avisos de voz a cada N km.
  final int voiceEveryKm;

  /// Corrida ou pedal.
  final Sport sport;

  /// Adversário: treino anterior ou ritmo-alvo (nulo = sem fantasma).
  final Ghost? ghost;

  /// Contexto para as frases do Guará: clima, semanas seguidas e maior distância já feita.
  final CoachWeather weather;
  final int streakWeeks;
  final double longestM;

  const RunConfig({
    this.goalType = GoalType.none,
    this.goalValue = 0,
    this.autoLapM = 0,
    this.autoPause = true,
    this.voice = true,
    this.type = 'Corrida livre',
    this.coachStyle = CoachStyle.energetic,
    this.voiceEveryKm = 1,
    this.sport = Sport.run,
    this.ghost,
    this.weather = CoachWeather.none,
    this.streakWeeks = 0,
    this.longestM = 0,
  });

  /// Para continuar o treino depois de o app ser reaberto. Do fantasma vai só a
  /// referência; o trajeto é lido de novo do banco.
  Map<String, Object?> toJson() => {
        'goal': goalType.name,
        'value': goalValue,
        'lap': autoLapM,
        'pause': autoPause,
        'voice': voice,
        'type': type,
        'coach': coachStyle.key,
        'every': voiceEveryKm,
        'sport': sport.key,
        'ghost': switch (ghost) {
          null => null,
          final g when g.isPace => {'pace': g.paceSecPerKm},
          final g => {'id': g.activityId, 'label': g.label},
        },
        'weather': weather.name,
        'streak': streakWeeks,
        'longest': longestM,
      };

  static RunConfig fromJson(Map<String, Object?> j, {Ghost? ghost}) => RunConfig(
        goalType: GoalType.values.asNameMap()[j['goal']] ?? GoalType.none,
        goalValue: (j['value'] as num?)?.toDouble() ?? 0,
        autoLapM: (j['lap'] as num?)?.toDouble() ?? 0,
        autoPause: j['pause'] != false,
        voice: j['voice'] != false,
        type: '${j['type'] ?? 'Corrida livre'}',
        coachStyle: CoachStyleX.parse(j['coach'] as String?),
        voiceEveryKm: (j['every'] as num?)?.toInt() ?? 1,
        sport: SportX.parse(j['sport'] as String?),
        ghost: ghost,
        weather: CoachWeather.values.asNameMap()[j['weather']] ?? CoachWeather.none,
        streakWeeks: (j['streak'] as num?)?.toInt() ?? 0,
        longestM: (j['longest'] as num?)?.toDouble() ?? 0,
      );
}

enum RecState { idle, running, paused, finished }

/// O treino em andamento: filtro de pontos, pausa automática, parciais, voltas e
/// avisos por voz.
///
/// Quem grava o GPS é outro processo ([NativeTrack]), que escreve cada posição na
/// caixa-preta. Aqui ela é lida a cada segundo, e a situação completa do treino é
/// guardada no banco junto com os pontos. Se o app fechar, travar ou o celular
/// reiniciar, [wake] continua exatamente de onde parou, relendo o que foi gravado
/// nesse meio-tempo.
class Recorder extends ChangeNotifier {
  final PaceDatabase Function() _db;
  final double Function() _weightKg;
  final CoachStyle Function() _defaultStyle;
  final TrackSource track;
  final DateTime Function() _now;

  /// Falso nos testes, que chamam [tick] à mão.
  final bool autoTick;

  Recorder({
    required PaceDatabase Function() db,
    required double Function() weightKg,
    CoachStyle Function()? coachStyle,
    this.track = const NativeTrack(),
    DateTime Function()? clock,
    this.autoTick = true,
    Speaker? speaker,
  })  : _db = db,
        _weightKg = weightKg,
        _defaultStyle = coachStyle ?? (() => CoachStyle.energetic),
        _speaker = speaker ?? Speaker(),
        _now = clock ?? DateTime.now {
    RunNotification.onAction = (a) {
      if (a != 'toggle') return;
      if (state == RecState.running) {
        pause();
      } else if (state == RecState.paused) {
        resume();
      }
    };
  }

  RecState state = RecState.idle;
  RunConfig config = const RunConfig();
  int? activityId;
  DateTime? startTime;

  final points = <TrackPoint>[];
  final splits = <Split>[];
  final laps = <Lap>[];

  double distance = 0;
  double moving = 0; // segundos em movimento
  double? accuracy;
  double? speed;
  bool autoPaused = false;
  String? gpsWarning;

  /// Última frase de incentivo (mostrada também na tela, por alguns segundos).
  String? coachMessage;
  DateTime? coachMessageAt;
  Coach _coach = Coach(style: CoachStyle.off);

  StreamSubscription<Position>? _sub;
  Timer? _ticker;

  /// Diagnóstico da gravação atual (posições recebidas, aproveitadas e por quê).
  final diag = RecDiag();

  // ---------------- Fantasma ----------------

  /// Diferença para o fantasma na mesma distância (s): negativo = à frente.
  double? ghostDelta;

  /// Terminou a distância do treino anterior (resultado final em [ghostDelta]).
  bool ghostDone = false;
  int _ghostSign = 0;
  DateTime? _ghostVoiceAt;
  int _offPaceDir = 0;
  DateTime? _offPaceSince;
  DateTime? _paceAlertAt;

  Ghost? get ghost => config.ghost;

  /// Onde o fantasma está agora (para o mapa).
  (double, double)? get ghostPosition => ghost?.positionAt(moving);

  /// Distância do fantasma no mesmo tempo em movimento.
  double? get ghostDistance => ghost?.distAt(moving);

  void _updateGhost(DateTime now) {
    final g = config.ghost;
    if (g == null) return;
    if (!g.isPace && !ghostDone && distance >= g.totalDist) {
      ghostDone = true;
      final cross = _interpMov(g.totalDist);
      ghostDelta = cross - g.totalSec;
      diag.log('Fantasma: distância completa (${ghostDelta!.round()} s)', at: now);
      _tap();
      _say([ghostDelta! <= 0 ? 'Você venceu o fantasma!' : 'O fantasma chegou primeiro.', ...Speech.duration(ghostDelta!.abs())],
          force: true);
      _showCoach(ghostDelta! <= 0
          ? 'Você venceu o fantasma por ${Fmt.duration(ghostDelta!.abs())}!'
          : 'O fantasma chegou ${Fmt.duration(ghostDelta!.abs())} antes. Na próxima!');
      return;
    }
    if (ghostDone) return;
    final d = g.delta(distance, moving);
    ghostDelta = d;
    if (d == null || distance < 200) return;
    // Ultrapassagens (com margem de 3 s para não ficar falando à toa).
    final sign = d <= -3 ? -1 : (d >= 3 ? 1 : 0);
    if (sign != 0 && sign != _ghostSign) {
      final last = _ghostVoiceAt;
      if (_ghostSign != 0 && (last == null || now.difference(last).inSeconds >= 45)) {
        _ghostVoiceAt = now;
        _tap();
        final msg = sign < 0 ? 'Você passou o fantasma!' : 'O fantasma passou você.';
        _say([msg]);
        _showCoach(msg);
      }
      _ghostSign = sign;
    }
    // Ritmo-alvo: avisa se ficar 30 s fora da faixa (±15 s/km).
    final target = g.paceSecPerKm;
    final cur = currentPace;
    if (target != null && cur != null) {
      final diff = cur - target;
      final dir = diff > 15 ? 1 : (diff < -15 ? -1 : 0);
      if (dir != _offPaceDir) {
        _offPaceDir = dir;
        _offPaceSince = now;
      }
      final since = _offPaceSince;
      final lastAlert = _paceAlertAt;
      if (dir != 0 &&
          since != null &&
          now.difference(since).inSeconds >= 30 &&
          (lastAlert == null || now.difference(lastAlert).inSeconds >= 90)) {
        _paceAlertAt = now;
        _say([dir > 0 ? 'Acelere um pouco.' : 'Pode segurar um pouco o ritmo.']);
        _showCoach(dir > 0 ? 'Acelere um pouco: alvo ${Fmt.pace(target)} /km' : 'Segura um pouco: alvo ${Fmt.pace(target)} /km');
      }
    }
  }

  /// Frase do fantasma para o aviso de km.
  List<String> _ghostSpeech() {
    final d = ghostDelta;
    if (config.ghost == null || ghostDone || d == null || d.abs() < 1) return const [];
    return [d < 0 ? 'À frente do fantasma por' : 'Atrás do fantasma por', ...Speech.duration(d.abs())];
  }

  /// Vigia do GPS: se o celular parar de mandar posições, a escuta é refeita
  /// (alternando entre o provedor do Google e o GPS puro do aparelho).
  DateTime _listenAt = DateTime.now();
  DateTime? _lastRestart;
  bool _forceLocationManager = false;

  /// Modo resgate: sem ponto bom há um tempo, aceita sinal menos preciso
  /// para não perder o treino inteiro (volta ao normal quando o sinal melhora).
  bool _rescue = false;
  DateTime? _lastAcceptedAt;
  DateTime? _lastBadAt;
  DateTime _lastDiagSave = DateTime.now();

  /// Segundos sem receber posição do GPS (nulo se não está gravando).
  int? get gpsSilentSec => state == RecState.running ? _since(_heardAt).inSeconds : null;

  /// Segundos sem um ponto aproveitado (sinal fraco).
  int? get gpsNoFixSec => state == RecState.running && !autoPaused ? _since(_lastAcceptedAt).inSeconds : null;

  /// Tempo desde [t], ou desde que o GPS foi ligado, o que for mais recente.
  Duration _since(DateTime? t) => _now().difference(t != null && t.isAfter(_listenAt) ? t : _listenAt);

  /// Última posição que serve para o treino: do satélite, ou da reserva com precisão
  /// de GPS. Uma torre de celular a 800 m não é sinal.
  DateTime? _heardAt;

  /// O que está atrapalhando o GPS, segundo o gravador.
  bool _located = true;
  bool _saverCuts = false;

  /// Este celular desliga o GPS com a tela apagada, e o gravador a deixou acesa, bem
  /// fraca (ver "Modo bolso" em TrackService.kt).
  bool litForGps = false;

  /// A localização do celular está desligada.
  bool get locationOff => !_located;

  /// A economia de bateria está num modo que cala o GPS com a tela apagada.
  bool get saverCuts => _saverCuts;

  /// Já avisou por voz que o GPS sumiu (até ele voltar).
  bool _gpsLost = false;

  bool get rescueMode => _rescue;
  DateTime? _clock;
  TrackPoint? _lastAccepted;
  bool _segmentBreak = false;
  double _prevMov = 0;
  double _prevDist = 0;
  double _nextKm = 1000;
  double _lastSplitMov = 0;
  double _nextLap = 0;
  double _lapStartMov = 0;
  double _lapStartDist = 0;
  bool _goalAnnounced = false;
  final _pending = <TrackPoint>[];
  int _savedCount = 0;
  DateTime _lastFlush = DateTime.now();
  final _autoPause = AutoPause();
  final _paceWindow = PaceWindow();
  GpsSmoother _smoother = GpsSmoother();

  /// Posições à espera de confirmação, no começo de um trecho e nos saltos do GPS.
  final _gate = FixGate();
  DateTime? _lastRawTime;
  final Speaker _speaker;
  bool _busy = false;

  bool get isActive => state == RecState.running || state == RecState.paused;
  bool get manuallyPaused => state == RecState.paused;

  double get elapsed => startTime == null ? 0 : _now().toUtc().difference(startTime!).inMilliseconds / 1000;

  /// Ritmo de agora: some quando o GPS está mudo, em vez de mostrar o último.
  double? get currentPace =>
      (manuallyPaused || autoPaused || _since(_heardAt).inSeconds >= 10) ? null : _paceWindow.current;
  double? get avgPace => Calc.pace(moving, distance);

  bool get isBike => config.sport == Sport.bike;


  /// Velocidade atual em km/h (janela de 30 s), nula parado.
  double? get currentKmh {
    final p = currentPace;
    return p == null || p <= 0 ? null : 3600 / p;
  }

  double? get avgKmh => moving > 0 && distance >= 10 ? distance / moving * 3.6 : null;
  double? get avgSpeed => moving > 0 ? distance / moving : null;
  double get calories => Calc.caloriesFor(config.sport, _weightKg(), distance, moving);
  /// Maior velocidade (média móvel de 30 s) em km/h.
  double maxKmh = 0;

  double get lapDistance => distance - _lapStartDist;
  double get lapTime => moving - _lapStartMov;

  // ---------------- Ciclo de vida ----------------

  /// Onde fica a situação do treino em andamento (ver [RecorderLive]).
  static const liveKey = 'rec_live';

  /// O app voltou no meio de um treino e continuou sozinho.
  bool woke = false;

  void _changed() => notifyListeners();

  static AndroidSettings locationSettings({bool forceLocationManager = false}) => AndroidSettings(
        accuracy: LocationAccuracy.best,
        forceLocationManager: forceLocationManager,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'PACE — treino em andamento',
          notificationText: 'Gravando seu percurso. Toque para voltar ao app.',
          notificationChannelName: 'Treino em andamento',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );

  /// [freeGps] solta quem estiver usando o GPS direto no app; só é chamado se o
  /// gravador do Android não ligar e for preciso ouvir o GPS por aqui.
  Future<void> start(RunConfig cfg, {Future<void> Function()? freeGps}) async {
    if (isActive) return;
    _reset();
    config = cfg;
    _applySport();
    final now = _now();
    startTime = now.toUtc();
    await _beginDiag('Início (${cfg.sport.label})${cfg.ghost == null ? '' : ' · fantasma: ${cfg.ghost!.label}'}');
    activityId = await _db().insertActivity(Activity(
      start: startTime!,
      type: cfg.type,
      sport: cfg.sport,
      source: ActivitySource.recorded,
      status: ActivityStatus.inProgress,
    ));
    _session = 'treino-$activityId-${now.millisecondsSinceEpoch}';
    state = RecState.running;
    _clock = now;
    _nextLap = cfg.autoLapM;
    _coach = await _newCoach(cfg, startedAt: now);
    _notify(force: true);
    // O GPS primeiro; a voz se prepara enquanto isso e fala assim que puder.
    await _listen(freeGps: freeGps);
    unawaited(_initTts());
    unawaited(PhoneStatus.read().then((p) => diag.phone = p.summary));
    await _flush(force: true);
    final hi = _coach.onStart();
    _say([isBike ? 'Pedal iniciado.' : 'Corrida iniciada.', hi]);
    _showCoach(hi);
    notifyListeners();
  }

  Future<Coach> _newCoach(RunConfig cfg, {DateTime? startedAt}) async => Coach(
        style: cfg.coachStyle,
        hasGoal: cfg.goalType != GoalType.none,
        isRace: cfg.type == 'Prova',
        startedAt: startedAt,
        weather: cfg.weather,
        streakWeeks: cfg.streakWeeks,
        longestM: cfg.longestM,
        recent: await _loadRecentPhrases(),
      );

  void pause() {
    if (state != RecState.running) return;
    _advanceClock(_now());
    _closeGate();
    state = RecState.paused;
    _paceWindow.clear();
    HapticFeedback.mediumImpact();
    _say([isBike ? 'Pedal pausado.' : 'Corrida pausada.']);
    _notify(force: true);
    unawaited(_flush(force: true));
    notifyListeners();
  }

  void resume() {
    if (state != RecState.paused) return;
    _clock = _now();
    _listenAt = _now();
    state = RecState.running;
    _segmentBreak = true;
    _autoPause.reset();
    autoPaused = false;
    HapticFeedback.mediumImpact();
    final msg = _coach.onResume(moving);
    _say(['Retomando.', msg]);
    _showCoach(msg);
    _notify(force: true);
    unawaited(_flush(force: true));
    notifyListeners();
  }

  void markLap() {
    if (!isActive) return;
    _closeLap(manual: true);
    HapticFeedback.heavyImpact();
    final l = laps.last;
    _say(['Volta ${l.index}.', ...Speech.duration(l.sec)]);
    unawaited(_flush(force: true));
    notifyListeners();
  }

  /// Encerra e salva. Devolve o id da atividade.
  Future<int?> finish() async {
    if (!isActive || _busy) return activityId;
    _busy = true;
    try {
      final end = _now();
      // Terminou sem GPS (túnel, garagem): vale o tempo que estava na tela.
      final blind = state == RecState.running && !autoPaused && _since(_heardAt).inSeconds >= 20;
      await _stopStream();
      if (state == RecState.running && end.isAfter(_clock ?? end)) _advanceClock(end);
      _closeGate();
      await _flush(force: true);
      diag.log('Fim: ${(distance / 1000).toStringAsFixed(2)} km, ${points.length} pontos');
      await _saveDiag();
      final id = activityId!;
      await finalizeActivity(
        _db(),
        id,
        weightKg: _weightKg(),
        extraLaps: laps,
        endTime: end.toUtc(),
        movingSec: blind ? moving : null,
      );
      state = RecState.finished;
      await _forgetLive();
      final bye = _coach.onFinish(moving);
      await _saveRecentPhrases();
      _say([isBike ? 'Pedal encerrado.' : 'Corrida encerrada.', ...Speech.distance(distance), bye]);
      notifyListeners();
      return id;
    } finally {
      _busy = false;
    }
  }

  Future<void> discard() async {
    final id = activityId;
    if (_busy) return;
    _busy = true;
    try {
      await _stopStream();
      await _forgetLive();
      if (id != null) await _db().deleteActivity(id);
      _reset();
      state = RecState.idle;
      notifyListeners();
    } finally {
      _busy = false;
    }
  }

  /// Volta ao estado inicial depois de ver o resultado.
  void clear() {
    if (isActive) return;
    _reset();
    state = RecState.idle;
    notifyListeners();
  }

  // ---------------- Finalização (também usada para "salvar como está") ----------------

  static Future<void> finalizeActivity(
    PaceDatabase db,
    int id, {
    required double weightKg,
    List<Lap>? extraLaps,
    DateTime? endTime,
    double? movingSec,
  }) async {
    final a = await db.getActivity(id);
    if (a == null) return;
    final pts = await db.getPoints(id);
    final last = pts.isEmpty ? null : pts.last;
    final dist = last?.dist ?? 0;
    final mov = movingSec ?? last?.mov ?? 0;
    final splits = Calc.splits(pts);
    final elev = Calc.elevation(pts.where((p) => !p.paused).map((p) => p.alt).toList());
    final hr = Calc.heartRate(pts);
    final end = endTime ?? last?.time ?? a.start;
    final laps = extraLaps ?? await db.getLaps(id);
    await db.updateActivity(a.copyWith(
      end: end,
      movingSec: mov.round(),
      elapsedSec: end.difference(a.start).inSeconds,
      distanceM: dist,
      calories: Calc.caloriesFor(a.sport, weightKg, dist, mov),
      elevGain: elev.gain,
      elevLoss: elev.loss,
      avgHr: hr.avg,
      maxHr: hr.max,
      avgCad: Calc.avgCadence(pts),
      bestKmSec: Calc.bestKm(splits),
      lapCount: laps.length,
      preview: Calc.preview(pts),
      status: ActivityStatus.done,
    ));
    await db.replaceSplitsAndLaps(id, splits, laps);
  }

  // ---------------- GPS ----------------

  /// Gravação atual: o gravador continua no mesmo arquivo enquanto ela valer.
  String? _session;

  /// A caixa-preta sendo lida (nulo = sem gravador; o GPS vem direto para o app).
  BoxReader? _box;

  /// Até onde o arquivo já foi contado neste treino.
  int _offset = 0;

  /// Última linha do gravador (posição, batida ou aviso): prova de que ele está vivo.
  DateTime? _lineAt;

  /// Processando linhas antigas, de quando o app esteve fora: sem voz nem vibração.
  bool _replay = false;
  bool _inBackground = false;
  bool _ticking = false;
  Future<void>? _draining;

  /// Maior buraco encontrado ao reler (nem o app nem o gravador estavam no ar).
  Duration _hole = Duration.zero;

  /// Acima disto o buraco fica fora do treino: nem tempo, nem distância em linha reta.
  static const maxHole = Duration(minutes: 3);

  /// Linha mais velha que isto não é mais "agora".
  static const _stale = Duration(seconds: 20);

  /// Km e meta completados enquanto o app esteve fora, para avisar uma vez só.
  double? _missedKmSec;
  bool _missedGoal = false;

  /// Liga o gravador, ou volta a ouvir o que já está ligado. [path]: o arquivo a
  /// seguir se o Android não deixar ligá-lo agora (o alarme de segurança religa).
  Future<void> _listen({String? path, Future<void> Function()? freeGps}) async {
    _listenAt = _now();
    final file = await track.start(_session!, title: _title) ?? path;
    if (file != null) {
      _box = BoxReader(file, offset: _offset);
      diag.log('Gravador ligado, num processo separado do app');
    } else {
      diag.log('Sem o gravador do Android: GPS direto no app');
      await freeGps?.call();
      _subscribe();
    }
    _ticker?.cancel();
    if (autoTick) _ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  /// Uma volta do relógio: lê o que chegou, conta o tempo e guarda.
  @visibleForTesting
  Future<void> tick() async {
    if (_ticking) return; // a leitura anterior ainda não terminou
    _ticking = true;
    try {
      await _drain();
      if (!isActive || _busy) return;
      final now = _now();
      if (state == RecState.running) _advanceClock(now);
      _watchdog(now);
      // Grava a cada 2 s com pontos novos: se o celular fechar o app, quase nada
      // precisa ser relido.
      final since = now.difference(_lastFlush).inSeconds;
      if ((_pending.isNotEmpty && since >= 2) || since >= 15) await _flush(force: true);
      if (now.difference(_lastDiagSave).inSeconds >= 15) await _saveDiag();
      _notify();
      notifyListeners();
    } finally {
      _ticking = false;
    }
  }

  /// Lê a caixa-preta até o fim. Uma leitura por vez.
  Future<void> _drain() => _draining ??= _drainAll().whenComplete(() => _draining = null);

  Future<void> _drainAll() async {
    final box = _box;
    if (box == null) return;
    var old = 0;
    while (isActive) {
      final lines = await box.read();
      if (lines.isEmpty) break;
      final now = _now();
      for (final (:line, :end) in lines) {
        if (!isActive) return;
        if (line != null) {
          _replay = now.difference(line.at) > _stale;
          if (_replay) old++;
          _feed(line);
          _replay = false;
        }
        _offset = end;
      }
      if (_pending.length >= 200) await _flush();
    }
    if (old > 0) diag.log('Relidas $old linhas gravadas enquanto o app estava fora');
    _announceMissed();
  }

  /// Uma linha do gravador, na ordem e com o horário em que aconteceu.
  void _feed(BoxLine line) {
    _lineAt = line.at;
    final c = _clock;
    final at = c != null && line.at.isBefore(c) ? c : line.at;
    if (c != null && state == RecState.running) {
      final hole = at.difference(c);
      if (hole > _hole) _hole = hole;
      if (hole > maxHole) {
        diag.log('${hole.inMinutes} min sem gravação: o trecho não entra na conta', at: at);
        _closeGate();
        _segmentBreak = true;
        _clock = at;
      }
    }
    switch (line) {
      case BoxFix():
        _onFix(line, at);
      case BoxBeat():
        if (state == RecState.running) _advanceClock(at);
        _located = line.located;
        _saverCuts = line.saver >= 10 && saverCutsGps(line.saver - 10);
        if (state == RecState.running) diag.onBeat(line);
      case BoxEvent():
        _onEvent(line, at);
    }
  }

  void _onEvent(BoxEvent e, DateTime at) {
    // Tela apagada e acesa enchem o registro sem explicar nada.
    if (e.code != 'tela') diag.log(e.text, at: at);
    switch (e.code) {
      case 'religado':
        diag.revived++;
        _listenAt = at;
      case 'corta':
        litForGps = true;
        _say(['O celular desligou o GPS com a tela apagada. Deixei a tela acesa, bem fraca.']);
      case 'localizacao':
        final on = !e.text.contains('desligada');
        if (!on && _located && state == RecState.running) {
          _buzz();
          _say(['A localização do celular foi desligada. Ligue de novo para continuar gravando.']);
        }
        _located = on;
    }
  }

  /// GPS direto no app, quando não há o gravador do Android.
  void _subscribe() {
    _sub?.cancel();
    _listenAt = _now();
    _sub = Geolocator.getPositionStream(locationSettings: locationSettings(forceLocationManager: _forceLocationManager)).listen(
      (p) {
        final at = _now();
        _onFix(
          BoxFix(
            at,
            time: p.timestamp.toUtc(),
            lat: p.latitude,
            lon: p.longitude,
            accuracy: p.accuracy,
            alt: p.altitude == 0 ? null : p.altitude,
            altAccuracy: p.altitudeAccuracy,
            speed: p.speed,
            mocked: p.isMocked,
          ),
          at,
        );
        if (_pending.length >= 3) unawaited(_flush());
        notifyListeners();
      },
      onError: (Object e) {
        diag.errors++;
        diag.log('Erro do GPS: $e');
        gpsWarning = 'Sinal de GPS indisponível. Verifique se a localização está ligada.';
        notifyListeners();
      },
      onDone: () {
        diag.log('O GPS encerrou a escuta');
        if (isActive) _reconnect('escuta encerrada');
      },
    );
  }

  /// Pede o GPS de novo, no máximo a cada 10 s.
  void _reconnect(String why) {
    final now = _now();
    final last = _lastRestart;
    if (last != null && now.difference(last).inSeconds < 10) return;
    _lastRestart = now;
    diag.restarts++;
    if (_box != null) {
      if (diag.restarts <= 5 || diag.restarts % 10 == 0) diag.log('Chamando o gravador ($why)');
      unawaited(track.kick());
      return;
    }
    // Sem o gravador, refazer a escuta em 2º plano derruba o GPS de vez
    // (o Android não deixa religar a localização fora do app): espera voltar.
    if (_inBackground) return;
    _forceLocationManager = !_forceLocationManager;
    diag.log('Reconectando o GPS ($why) · ${_forceLocationManager ? 'GPS do aparelho' : 'provedor do Google'}');
    _subscribe();
  }

  void _watchdog(DateTime now) {
    if (_box != null) {
      // O gravador insiste no GPS sozinho; aqui só interessa se ele mesmo caiu
      // (as batidas vêm a cada 10 s).
      final deaf = _since(_lineAt).inSeconds;
      if (deaf >= 15) _reconnect('sem notícia há $deaf s');
    }
    if (state != RecState.running) return;
    final silent = _since(_heardAt).inSeconds;
    if (silent >= 12) {
      gpsWarning = !_located
          ? 'A localização do celular está desligada'
          : _saverCuts
              ? 'A economia de bateria está desligando o GPS'
              : 'Sem sinal do GPS há $silent s, procurando…';
      if (_box == null) _reconnect('$silent s sem posição');
    }
    // Avisa por voz uma vez por sumiço. Com causa conhecida, não espera tanto.
    if (!_gpsLost && silent >= (_saverCuts ? 20 : 45)) {
      _gpsLost = true;
      _buzz();
      if (_saverCuts) {
        _say(['A economia de bateria está desligando o GPS.']);
      } else if (_located) {
        _say(['Sem sinal do GPS. O tempo continua contando.']);
      }
    }
    // Sem ponto bom há 25 s, mas o GPS está mandando posições: entra no modo resgate.
    final noFix = _since(_lastAcceptedAt).inSeconds;
    final badRecently = _lastBadAt != null && now.difference(_lastBadAt!).inSeconds < 5;
    if (!_rescue && !autoPaused && noFix >= 25 && _since(diag.lastRaw).inSeconds < 5 && badRecently) {
      _rescue = true;
      diag.rescue = true;
      diag.log('Modo resgate: aceitando sinal menos preciso (melhor ${diag.bestAccuracy?.round() ?? '?'} m)');
    }
  }

  /// Limites de precisão (mais folgados no modo resgate). A fonte reserva usa também
  /// Wi-Fi e torres: fora do resgate só vale quando é tão boa quanto o GPS.
  double _maxInputAcc(BoxFix p) => _rescue ? 65 : (p.backup ? GpsFilter.maxAccuracyM : GpsFilter.maxInputAccuracyM);
  double get _maxAcc => _rescue ? 50 : GpsFilter.maxAccuracyM;

  Future<void> _beginDiag(String first) async {
    diag.reset();
    diag.sport = config.sport.label;
    _rescue = false;
    _lastAcceptedAt = null;
    _lastBadAt = null;
    _forceLocationManager = false;
    _lastRestart = null;
    try {
      final acc = await Geolocator.getLocationAccuracy();
      diag.precise = acc == LocationAccuracyStatus.reduced ? 'aproximada' : 'precisa';
    } catch (_) {}
    diag.log(first);
  }

  Future<void> _saveDiag() async {
    _lastDiagSave = _now();
    diag.distanceM = distance;
    diag.movingSec = moving;
    try {
      await _db().setKv('rec_diag', jsonEncode(diag.toJson()));
    } catch (_) {}
  }

  /// O app foi para o segundo plano (tela bloqueada ou outro app).
  void onBackground() {
    _inBackground = true;
    if (!isActive) return;
    diag.backgrounds++;
    diag.log('App em segundo plano (${points.length} pontos)');
    unawaited(_flush(force: true));
    _saveDiag();
  }

  /// A tela do app apareceu.
  void onForeground() {
    _inBackground = false;
    if (!isActive) return;
    diag.log('App de volta (${points.length} pontos, ${diag.raw} posições recebidas)');
    // Religado sem a permissão "o tempo todo", o gravador só recebe o GPS de volta
    // se for chamado com o app na frente.
    if (_box != null && _since(_heardAt).inSeconds >= 5) unawaited(track.start(_session!, title: _title));
    unawaited(tick());
  }

  /// Título da notificação enquanto o gravador estiver sozinho.
  String get _title => isBike ? 'Gravando seu pedal' : 'Gravando sua corrida';

  Future<void> _stopStream() async {
    _ticker?.cancel();
    _ticker = null;
    if (_box != null) {
      // Espera a leitura em curso e pega o que chegou enquanto isso.
      await _drain();
      await _drain();
      _box = null;
      await track.stop();
    }
    RunNotification.cancel();
    await _sub?.cancel();
    _sub = null;
  }

  void _advanceClock(DateTime now) {
    final c = _clock;
    _clock = now;
    if (c == null || state != RecState.running) return;
    final dt = now.difference(c).inMilliseconds / 1000.0;
    if (dt <= 0 || dt >= 3600) return;
    diag.runSec += dt;
    if (!autoPaused) moving += dt;
  }

  /// Uma posição do GPS, recebida às [now].
  void _onFix(BoxFix p, DateTime now) {
    if (state != RecState.running) {
      accuracy = p.accuracy;
      return;
    }
    final t = p.time;
    accuracy = p.accuracy;
    diag.onRaw(p, now);
    if (!p.backup || p.accuracy <= GpsFilter.maxAccuracyM) {
      _heardAt = now;
      gpsWarning = p.accuracy > _maxAcc ? 'Sinal de GPS fraco (${p.accuracy.round()} m)' : null;
      if (_gpsLost) {
        _gpsLost = false;
        _say(['GPS de volta.']);
      }
    }
    // Descarta localização simulada, pontos antigos do cache (de antes do início)
    // e repetidos/fora de ordem.
    if (p.mocked) {
      diag.mocked++;
      return;
    }
    // Da reserva, imprecisa não serve para nada: nem velocidade, nem pausa automática.
    if (p.backup && p.accuracy > _maxInputAcc(p)) {
      diag.badAccuracy++;
      _lastBadAt = now;
      return;
    }
    final st = startTime;
    if (st != null && t.isBefore(st.subtract(const Duration(seconds: 2)))) {
      diag.old++;
      return;
    }
    final prevRaw = _lastRawTime;
    if (prevRaw != null && !t.isAfter(prevRaw)) {
      diag.old++;
      return;
    }
    _lastRawTime = t;

    // Velocidade: a do GPS quando disponível; senão, calculada em relação ao último ponto.
    var v = p.speed ?? 0;
    final last = _lastAccepted;
    if ((v <= 0 || !v.isFinite) && last != null) {
      final h = _gate.held.lastOrNull;
      final (la, lo, at) = h == null ? (last.lat, last.lon, last.time) : (h.lat, h.lon, h.time);
      final dt = t.difference(at).inMilliseconds / 1000.0;
      if (dt > 0) v = Calc.haversine(la, lo, p.lat, p.lon) / dt;
    }
    speed = v;

    // Pausa automática decide se este intervalo conta como tempo em movimento.
    if (config.autoPause) {
      final was = autoPaused;
      final nowPaused = _autoPause.update(t, v);
      if (nowPaused != was) {
        _advanceClock(now); // o intervalo que termina aqui conta como estava
        autoPaused = nowPaused;
        if (nowPaused) _paceWindow.clear();
        _say([nowPaused ? 'Pausa automática.' : 'Retomando.']);
        _notify(force: true);
      }
    }
    _advanceClock(now);

    // Ponto impreciso com a pessoa parada só atrapalha.
    if (p.accuracy > _maxAcc && v < _autoPause.below) {
      diag.badAccuracy++;
      _lastBadAt = now;
      return;
    }
    if (p.accuracy > _maxInputAcc(p)) {
      diag.badAccuracy++;
      _lastBadAt = now;
      return;
    }
    final doppler = p.speed;
    final f = HeldFix(
      time: t,
      at: now,
      lat: p.lat,
      lon: p.lon,
      accuracy: p.accuracy,
      alt: (p.altAccuracy ?? 0) > 20 ? null : p.alt,
      doppler: doppler != null && doppler.isFinite && doppler > 0 ? doppler : null,
      speed: v,
      mov: moving,
      paused: autoPaused,
    );
    if (last == null || _segmentBreak) {
      // Começo de trecho: a posição espera as seguintes confirmarem.
      if (p.accuracy > _maxAcc) {
        diag.badAccuracy++;
        _lastBadAt = now;
        return;
      }
      _hold(f);
      return;
    }
    if (_gate.waiting) {
      if (_gate.stays(f, last: last, maxSpeed: config.sport.maxSpeedMps, pace: _recentMps)) {
        _hold(f);
        return;
      }
      diag.jumps += _gate.drop(); // voltou para o caminho: era só um erro do GPS
    }
    _place(f);
  }

  /// Velocidade média dos últimos 30 s (m/s), se já dá para saber.
  double? get _recentMps {
    final p = _paceWindow.current;
    return p == null || p <= 0 ? null : 1000 / p;
  }

  /// Deixa a posição à espera das próximas (ver [FixGate]).
  void _hold(HeldFix f) {
    final start = _lastAccepted == null || _segmentBreak;
    final out = _gate.add(f, maxSpeed: config.sport.maxSpeedMps);
    diag.jumps += out;
    if (start && out > 0) {
      diag.log(out == 1 ? 'Uma posição de outro lugar no começo: descartada' : '$out posições de outro lugar no começo: descartadas', at: f.at);
    }
    if (_gate.ready(from: start ? null : _lastAccepted!.accuracy ?? 5.0)) _settle();
  }

  /// O que esperava vale: o trecho começa, ou recomeça, na primeira dessas posições.
  void _settle() {
    final last = _lastAccepted, first = _gate.held.first;
    var gap = 0.0;
    if (last != null && !_segmentBreak) {
      final jump = Calc.haversine(last.lat, last.lon, first.lat, first.lon);
      gap = math.min(jump, _gate.bridge(pace: _recentMps));
      diag.moved++;
      diag.bridged += gap;
      if (points.isNotEmpty && first.time.difference(points.first.time) <= FixGate.falseStart) {
        // Logo na largada, quem estava errado era o começo: ele sai do mapa.
        diag.log('Largada corrigida: o GPS tinha começado a ${jump.round()} m dali', at: first.at);
        points.clear();
        _pending.clear();
        _savedCount = 0;
      } else if (jump >= 25) {
        diag.log('O GPS mudou ${jump.round()} m de lugar: trecho recomeçado dali', at: first.at);
      }
    }
    _segmentBreak = true;
    // Cada uma entra com o relógio de quando chegou.
    final mov = moving, auto = autoPaused;
    for (final (i, f) in _gate.take().indexed) {
      moving = f.mov;
      autoPaused = f.paused;
      _place(f, gap: i == 0 ? gap : 0, waited: true);
    }
    moving = mov;
    autoPaused = auto;
  }

  /// O trecho vai parar aqui: o que esperava entra, se ainda não havia outro
  /// caminho, ou sai.
  void _closeGate() {
    if (!_gate.waiting) return;
    if (_lastAccepted == null || _segmentBreak) {
      _settle();
    } else {
      diag.jumps += _gate.drop();
    }
  }

  /// Uma posição do caminho: suaviza, confere e soma. [gap]: metros que entram com
  /// o primeiro ponto de um trecho recomeçado.
  void _place(HeldFix f, {double gap = 0, bool waited = false}) {
    final now = f.at, last = _lastAccepted;
    final fresh = last == null || _segmentBreak;
    if (fresh) _smoother.reset();
    final kept = _smoother.state;
    final far = !fresh && !waited && FixGate.tooFar(f, last, config.sport.maxSpeedMps);
    final sm = far ? (lat: f.lat, lon: f.lon) : _smoother.update(f.lat, f.lon, f.accuracy, f.time);
    final verdict = fresh
        ? GpsVerdict.accept
        : far
            ? GpsVerdict.impossibleJump
            : GpsFilter.check(
                accuracy: f.accuracy,
                lat: sm.lat,
                lon: sm.lon,
                time: f.time,
                lastAccepted: last,
                maxSpeed: config.sport.maxSpeedMps,
                maxAccuracy: double.infinity, // a precisão já foi conferida
                maxInputAccuracy: double.infinity,
              );
    if (verdict == GpsVerdict.impossibleJump) {
      // Não mexe na suavização: se for só um erro, o caminho segue como estava.
      _smoother.state = kept;
      if (waited) {
        diag.jumps++;
      } else {
        _hold(f);
      }
      return;
    }
    _gate.good(f, pace: _recentMps);
    _lastAcceptedAt = now;
    if (verdict != GpsVerdict.accept) {
      diag.tooClose++; // sinal bom, só andou pouco: conta com a próxima
      return;
    }
    diag.onAccepted(now);
    if (_rescue && f.accuracy <= 15) {
      _rescue = false;
      diag.log('Sinal bom de novo: saindo do modo resgate', at: now);
    }

    final d = autoPaused ? 0.0 : (fresh ? gap : Calc.haversine(last.lat, last.lon, sm.lat, sm.lon));
    _gate.counted(d, fresh: fresh);
    _segmentBreak = false;
    distance += d;
    final point = TrackPoint(
      time: f.time,
      lat: sm.lat,
      lon: sm.lon,
      alt: f.alt,
      accuracy: f.accuracy,
      // Sem a velocidade do satélite, a da posição que esperou seria a do salto.
      speed: waited && f.doppler == null ? _recentMps : f.speed,
      dist: distance,
      mov: moving,
      paused: autoPaused,
    );
    points.add(point);
    _pending.add(point);
    _lastAccepted = point;

    if (!autoPaused) {
      _paceWindow.add(moving, distance);
      final k = currentKmh;
      if (k != null && k < config.sport.maxSpeedMps * 3.6 && moving > 30) maxKmh = k > maxKmh ? k : maxKmh;
      _updateGhost(now);
      _checkSplits();
      _checkAutoLap();
      _checkGoal();
      final rec = _coach.onDistance(distance, moving);
      if (rec != null) {
        _say([rec]);
        _showCoach(rec);
      }
      final gp = goalProgress;
      if (gp != null && gp < 1) {
        final msg = _coach.onProgress(gp, moving);
        if (msg != null) {
          _say([msg]);
          _showCoach(msg);
        }
      }
    }
    _prevMov = moving;
    _prevDist = distance;
  }

  double _interpMov(double target) {
    final dd = distance - _prevDist;
    if (dd <= 0) return moving;
    final f = ((target - _prevDist) / dd).clamp(0.0, 1.0);
    return _prevMov + (moving - _prevMov) * f;
  }

  void _checkSplits() {
    while (distance >= _nextKm) {
      final cross = _interpMov(_nextKm);
      final sec = cross - _lastSplitMov;
      splits.add(Split(km: splits.length + 1, distM: 1000, sec: sec));
      _lastSplitMov = cross;
      _nextKm += 1000;
      if (_replay) {
        _missedKmSec = sec;
      } else {
        _announceKm(sec);
      }
    }
  }

  /// Aviso do último km completado, feito em [sec] segundos.
  void _announceKm(double sec) {
    _tap();
    final km = splits.length;
    final prev = splits.length > 1 ? splits.sublist(0, splits.length - 1) : const <Split>[];
    final avgPrev = prev.isEmpty ? null : prev.fold<double>(0, (t, x) => t + x.sec) / prev.length;
    final every = config.voiceEveryKm < 1 ? 1 : config.voiceEveryKm;
    final announce = km % every == 0;
    final msg = announce
        ? _coach.onKm(km, moving, splitSec: sec, avgPrevSec: avgPrev, every: every, splits: [for (final x in splits) x.sec])
        : null;
    if (config.voice && announce && isBike) {
      _say([
        Speech.kmCount(km),
        'Tempo',
        ...Speech.duration(moving),
        'Velocidade média',
        Speech.kmh(avgKmh ?? 0),
        ..._ghostSpeech(),
        msg,
      ]);
    } else if (config.voice && announce) {
      _say([
        Speech.kmCount(km),
        'Tempo',
        ...Speech.duration(moving),
        'Último quilômetro em',
        ...Speech.duration(sec),
        'Pace médio',
        ...Speech.duration(avgPace ?? 0),
        ..._ghostSpeech(),
        msg,
      ]);
    }
    _showCoach(msg);
    _notify(force: true);
  }

  /// Depois de reler o que ficou para trás: dos kms completados com o app fora,
  /// fala só o último; e a meta, se foi batida nesse meio-tempo.
  void _announceMissed() {
    final sec = _missedKmSec;
    _missedKmSec = null;
    if (sec != null && state == RecState.running) _announceKm(sec);
    if (_missedGoal) {
      _missedGoal = false;
      _announceGoal();
    }
  }

  void _checkAutoLap() {
    if (config.autoLapM <= 0) return;
    while (distance >= _nextLap) {
      final cross = _interpMov(_nextLap);
      laps.add(Lap(index: laps.length + 1, distM: _nextLap - _lapStartDist, sec: cross - _lapStartMov, manual: false));
      _lapStartDist = _nextLap;
      _lapStartMov = cross;
      _nextLap += config.autoLapM;
    }
  }

  void _closeLap({required bool manual}) {
    laps.add(Lap(index: laps.length + 1, distM: distance - _lapStartDist, sec: moving - _lapStartMov, manual: manual));
    _lapStartDist = distance;
    _lapStartMov = moving;
    if (config.autoLapM > 0) _nextLap = distance + config.autoLapM;
    final id = activityId;
    if (id != null) {
      _db().replaceSplitsAndLaps(id, const [], laps);
    }
  }

  void _checkGoal() {
    if (_goalAnnounced || config.goalType == GoalType.none) return;
    final reached = switch (config.goalType) {
      GoalType.distance => distance >= config.goalValue,
      GoalType.time => moving >= config.goalValue,
      GoalType.none => false,
    };
    if (reached) {
      _goalAnnounced = true;
      if (_replay) {
        _missedGoal = true;
      } else {
        _announceGoal();
      }
    }
  }

  void _announceGoal() {
    _tap();
    final msg = _coach.onGoalReached(moving);
    _say(['Meta atingida!', msg], force: true);
    _showCoach(msg ?? 'Meta atingida!');
  }

  /// Progresso da meta (0 a 1), ou nulo sem meta.
  double? get goalProgress => switch (config.goalType) {
        GoalType.none => null,
        GoalType.distance => config.goalValue > 0 ? (distance / config.goalValue).clamp(0.0, 1.0) : null,
        GoalType.time => config.goalValue > 0 ? (moving / config.goalValue).clamp(0.0, 1.0) : null,
      };

  Future<void>? _flushing;

  /// Guarda no banco os pontos novos e a situação do treino. [force]: mesmo sem pontos.
  Future<void> _flush({bool force = false}) async {
    // Uma gravação por vez, na ordem.
    while (_flushing != null) {
      await _flushing;
    }
    if (activityId == null || (_pending.isEmpty && !force)) return;
    final f = _flushing = _flushNow();
    await f;
  }

  Future<void> _flushNow() async {
    final id = activityId!;
    final batch = List<TrackPoint>.of(_pending);
    _pending.clear();
    _lastFlush = _now();
    final first = _savedCount;
    _savedCount += batch.length;
    try {
      await _db().saveProgress(id, first, batch, liveKey: Recorder.liveKey, live: jsonEncode(_snapshot()));
    } catch (_) {
      // Mantém os pontos para tentar de novo no próximo lote.
      if (activityId == id) {
        _pending.insertAll(0, batch);
        _savedCount = first;
      }
    } finally {
      _flushing = null;
    }
  }

  void _showCoach(String? msg) {
    if (msg == null || _replay) return;
    coachMessage = msg;
    coachMessageAt = _now();
  }

  /// Frase a mostrar agora (some depois de 4 s).
  String? get visibleCoachMessage {
    final at = coachMessageAt;
    if (at == null || _now().difference(at).inSeconds >= 4) return null;
    return coachMessage;
  }

  // ---------------- Voz ----------------

  Future<void> _initTts() => _speaker.init(VoiceService.natural);

  // ---------------- Frases recentes (para variar entre corridas) ----------------

  static const _recentKey = 'coach_recent';
  static const _recentMax = 90;

  Future<Set<String>> _loadRecentPhrases() async {
    try {
      final raw = await _db().getKv(_recentKey);
      if (raw == null) return {};
      return {for (final e in jsonDecode(raw) as List) '$e'};
    } catch (_) {
      return {};
    }
  }

  /// Guarda as frases desta corrida no fim da lista das recentes (as mais antigas saem).
  Future<void> _saveRecentPhrases() async {
    final used = _coach.used;
    if (used.isEmpty) return;
    try {
      final raw = await _db().getKv(_recentKey);
      final list = raw == null ? <String>[] : [for (final e in jsonDecode(raw) as List) '$e'];
      list
        ..removeWhere(used.contains)
        ..addAll(used);
      final keep = list.length > _recentMax ? list.sublist(list.length - _recentMax) : list;
      await _db().setKv(_recentKey, jsonEncode(keep));
    } catch (_) {}
  }

  void _say(List<String?> parts, {bool force = false}) {
    if (_replay || (!config.voice && !force)) return;
    onSay?.call([...parts.nonNulls]);
    _speaker.say(parts);
  }

  /// O que foi falado (testes).
  @visibleForTesting
  void Function(List<String> parts)? onSay;

  /// Toque de vibração dos marcos (km, meta, fantasma).
  void _tap() {
    if (!_replay) HapticFeedback.heavyImpact();
  }

  /// Vibração forte dos avisos: vale também com a tela apagada.
  void _buzz() {
    if (!_replay) unawaited(track.buzz());
  }

  void _applySport() {
    _autoPause.setSport(config.sport);
    _smoother = GpsSmoother(qq: config.sport.smootherQ);
  }

  void _reset() {
    HomeWidget.endLive();
    woke = false;
    _box = null;
    _session = null;
    _offset = 0;
    _lineAt = null;
    _hole = Duration.zero;
    _missedKmSec = null;
    _missedGoal = false;
    _located = true;
    _saverCuts = false;
    _gpsLost = false;
    _heardAt = null;
    litForGps = false;
    _sub?.cancel();
    _sub = null;
    _ticker?.cancel();
    _ticker = null;
    activityId = null;
    startTime = null;
    points.clear();
    splits.clear();
    laps.clear();
    distance = 0;
    moving = 0;
    maxKmh = 0;
    ghostDelta = null;
    ghostDone = false;
    _ghostSign = 0;
    _ghostVoiceAt = null;
    _offPaceDir = 0;
    _offPaceSince = null;
    _paceAlertAt = null;
    accuracy = null;
    speed = null;
    autoPaused = false;
    gpsWarning = null;
    coachMessage = null;
    coachMessageAt = null;
    _clock = null;
    _lastAccepted = null;
    _segmentBreak = false;
    _prevMov = 0;
    _prevDist = 0;
    _nextKm = 1000;
    _lastSplitMov = 0;
    _nextLap = 0;
    _lapStartMov = 0;
    _lapStartDist = 0;
    _goalAnnounced = false;
    _pending.clear();
    _savedCount = 0;
    _autoPause.reset();
    _paceWindow.clear();
    _smoother.reset();
    _gate.reset();
    _lastRawTime = null;
    _lastNotify = null;
    RunNotification.cancel();
  }

  // ---------------- Notificação ao vivo ----------------

  DateTime? _lastNotify;

  void _notify({bool force = false}) {
    if (!isActive || _replay) return;
    final now = _now();
    final last = _lastNotify;
    if (!force && last != null && now.difference(last).inSeconds < 4) return;
    _lastNotify = now;
    final km = Fmt.km(distance);
    final stopped = state == RecState.paused || autoPaused;
    final title = state == RecState.paused
        ? 'Pausada · $km km'
        : autoPaused
            ? 'Pausa automática · $km km'
            : isBike
                ? 'Pedalando · $km km'
                : 'Correndo · $km km';
    final lines = <String>[];
    if (isBike) {
      lines.add(stopped
          ? 'Tempo ${Fmt.duration(moving)} · Média ${Fmt.kmh(avgKmh)} km/h'
          : 'Velocidade ${Fmt.kmh(currentKmh)} km/h · Média ${Fmt.kmh(avgKmh)} km/h');
    } else if (stopped) {
      lines.add('Tempo ${Fmt.duration(moving)} · Pace médio ${Fmt.pace(avgPace)} /km');
    } else {
      lines.add('Pace ${Fmt.pace(currentPace)} /km · Média ${Fmt.pace(avgPace)} /km');
    }
    final gp = goalProgress;
    if (gp != null) {
      lines.add(gp >= 1
          ? 'Meta atingida!'
          : config.goalType == GoalType.distance
              ? 'Meta: $km de ${Fmt.km(config.goalValue)} km'
              : 'Meta: ${Fmt.duration(moving)} de ${Fmt.duration(config.goalValue)}');
    }
    if (gpsWarning != null && !stopped) lines.add(gpsWarning!);
    HomeWidget.live = true;
    final g = ghost;
    final d = ghostDelta;
    HomeWidget.update(HomeWidgetData.live(
      distanceM: distance,
      movingSec: moving,
      paused: stopped,
      bike: isBike,
      goalProgress: gp,
      detail: g != null && d != null && !ghostDone
          ? (d.abs() < 3 ? 'Lado a lado com o fantasma' : d < 0 ? 'À frente do fantasma' : 'Atrás do fantasma')
          : (isBike ? 'Média ${Fmt.kmh(avgKmh)} km/h' : 'Pace médio ${Fmt.pace(avgPace)} /km'),
    ));
    RunNotification.show(
      title: title,
      text: lines.join('\n'),
      chip: '$km km',
      paused: stopped,
      movingSec: moving,
      progress: gp,
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker?.cancel();
    super.dispose();
  }
}
