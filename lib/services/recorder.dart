import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import 'rec_diag.dart';
import 'home_widget.dart';
import 'native_track.dart';
import 'run_notification.dart';
import 'speech.dart';
import 'voice.dart';
import 'package:geolocator/geolocator.dart';

import '../data/database.dart';
import '../domain/calc.dart';
import '../domain/coach.dart';
import '../domain/ghost.dart';
import '../domain/home_widget_data.dart';
import '../domain/models.dart';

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
}

enum RecState { idle, running, paused, finished }

/// Grava a corrida: GPS contínuo num serviço em primeiro plano (continua com a tela
/// bloqueada), filtro de pontos, pausa automática, parciais, voltas e avisos por voz.
/// Cada ponto é salvo no banco em lotes de até 5 s; se o app fechar, a corrida pode ser retomada.
class Recorder extends ChangeNotifier {
  final PaceDatabase Function() _db;
  final double Function() _weightKg;
  final CoachStyle Function() _defaultStyle;

  Recorder({
    required PaceDatabase Function() db,
    required double Function() weightKg,
    CoachStyle Function()? coachStyle,
  })  : _db = db,
        _weightKg = weightKg,
        _defaultStyle = coachStyle ?? (() => CoachStyle.energetic) {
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
      diag.log('Fantasma: distância completa (${ghostDelta!.round()} s)');
      HapticFeedback.heavyImpact();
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
        HapticFeedback.mediumImpact();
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
  int? get gpsSilentSec {
    if (state != RecState.running) return null;
    final ref = diag.lastRaw ?? _listenAt;
    return DateTime.now().difference(ref).inSeconds;
  }

  /// Segundos sem um ponto aproveitado (sinal fraco).
  int? get gpsNoFixSec {
    if (state != RecState.running || autoPaused) return null;
    final ref = _lastAcceptedAt ?? _listenAt;
    return DateTime.now().difference(ref).inSeconds;
  }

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
  DateTime? _lastRawTime;
  final _speaker = Speaker();
  bool _busy = false;

  bool get isActive => state == RecState.running || state == RecState.paused;
  bool get manuallyPaused => state == RecState.paused;

  double get elapsed => startTime == null ? 0 : DateTime.now().toUtc().difference(startTime!).inMilliseconds / 1000;
  double? get currentPace => (manuallyPaused || autoPaused) ? null : _paceWindow.current;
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

  Future<void> start(RunConfig cfg) async {
    if (isActive) return;
    _reset();
    config = cfg;
    _applySport();
    final now = DateTime.now().toUtc();
    startTime = now;
    await _beginDiag('Início (${cfg.sport.label})${cfg.ghost == null ? '' : ' · fantasma: ${cfg.ghost!.label}'}');
    activityId = await _db().insertActivity(Activity(
      start: now,
      type: cfg.type,
      sport: cfg.sport,
      source: ActivitySource.recorded,
      status: ActivityStatus.inProgress,
    ));
    state = RecState.running;
    _clock = DateTime.now();
    _nextLap = cfg.autoLapM;
    _coach = Coach(
      style: cfg.coachStyle,
      hasGoal: cfg.goalType != GoalType.none,
      isRace: cfg.type == 'Prova',
      startedAt: DateTime.now(),
      weather: cfg.weather,
      streakWeeks: cfg.streakWeeks,
      longestM: cfg.longestM,
      recent: await _loadRecentPhrases(),
    );
    await _initTts();
    _notify(force: true);
    await _listen();
    final hi = _coach.onStart();
    _say([isBike ? 'Pedal iniciado.' : 'Corrida iniciada.', hi]);
    _showCoach(hi);
    notifyListeners();
  }

  /// Retoma uma corrida interrompida (app fechado ou celular reiniciado).
  Future<void> resumeInterrupted(Activity a) async {
    if (isActive) return;
    _reset();
    final db = _db();
    final pts = await db.getPoints(a.id!);
    activityId = a.id;
    startTime = a.start;
    config = RunConfig(
      type: a.type,
      sport: a.sport,
      coachStyle: _defaultStyle(),
      voiceEveryKm: a.isBike ? 5 : 1,
    );
    _applySport();
    await _beginDiag('Retomada após o app ser fechado (${pts.length} pontos já salvos)');
    _coach = Coach(style: config.coachStyle);
    points.addAll(pts);
    _savedCount = pts.length;
    laps.addAll(await db.getLaps(a.id!));
    if (pts.isNotEmpty) {
      final last = pts.last;
      distance = last.dist;
      moving = last.mov;
      _lastAccepted = last;
      _prevDist = distance;
      _prevMov = moving;
    }
    splits.addAll(Calc.splits(pts).where((s) => s.distM >= 999.9));
    _nextKm = (splits.length + 1) * 1000.0;
    _lastSplitMov = splits.fold(0.0, (t, s) => t + s.sec);
    if (laps.isNotEmpty) {
      _lapStartDist = laps.fold(0.0, (t, l) => t + l.distM);
      _lapStartMov = laps.fold(0.0, (t, l) => t + l.sec);
    }
    _segmentBreak = true; // não soma a distância do intervalo em que o app esteve fechado
    state = RecState.running;
    _clock = DateTime.now();
    await _initTts();
    _notify(force: true);
    await _listen();
    _say([isBike ? 'Pedal retomado.' : 'Corrida retomada.']);
    notifyListeners();
  }

  void pause() {
    if (state != RecState.running) return;
    _advanceClock(DateTime.now());
    state = RecState.paused;
    _paceWindow.clear();
    HapticFeedback.mediumImpact();
    _say([isBike ? 'Pedal pausado.' : 'Corrida pausada.']);
    _notify(force: true);
    notifyListeners();
  }

  void resume() {
    if (state != RecState.paused) return;
    _clock = DateTime.now();
    state = RecState.running;
    _segmentBreak = true;
    _autoPause.reset();
    autoPaused = false;
    HapticFeedback.mediumImpact();
    final msg = _coach.onResume(moving);
    _say(['Retomando.', msg]);
    _showCoach(msg);
    _notify(force: true);
    notifyListeners();
  }

  void markLap() {
    if (!isActive) return;
    _closeLap(manual: true);
    HapticFeedback.heavyImpact();
    final l = laps.last;
    _say(['Volta ${l.index}.', ...Speech.duration(l.sec)]);
    notifyListeners();
  }

  /// Encerra e salva. Devolve o id da atividade.
  Future<int?> finish() async {
    if (!isActive || _busy) return activityId;
    _busy = true;
    try {
      if (state == RecState.running) _advanceClock(DateTime.now());
      await _stopStream();
      await _flush();
      diag.log('Fim: ${(distance / 1000).toStringAsFixed(2)} km, ${points.length} pontos');
      await _saveDiag();
      final id = activityId!;
      await finalizeActivity(_db(), id, weightKg: _weightKg(), extraLaps: laps, endTime: DateTime.now().toUtc());
      state = RecState.finished;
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
    await _stopStream();
    if (id != null) await _db().deleteActivity(id);
    _reset();
    state = RecState.idle;
    notifyListeners();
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
  }) async {
    final a = await db.getActivity(id);
    if (a == null) return;
    final pts = await db.getPoints(id);
    final last = pts.isEmpty ? null : pts.last;
    final dist = last?.dist ?? 0;
    final mov = last?.mov ?? 0;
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

  /// true quando o GPS está no serviço nativo do Android (o normal no celular).
  bool _native = false;
  bool _draining = false;
  bool _inBackground = false;

  Future<void> _listen() async {
    _listenAt = DateTime.now();
    _native = await NativeTrack.start();
    if (_native) {
      diag.log('GPS no serviço do Android (continua com a tela apagada)');
    } else {
      _subscribe();
    }
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (_native) await _drainNative();
      if (!isActive) return;
      final now = DateTime.now();
      if (state == RecState.running) _advanceClock(now);
      // Grava no banco a cada 2 s: se o celular fechar o app, quase nada se perde.
      if (_pending.isNotEmpty && now.difference(_lastFlush).inSeconds >= 2) _flush();
      _watchdog(now);
      if (now.difference(_lastDiagSave).inSeconds >= 15) _saveDiag();
      _notify();
      notifyListeners();
    });
  }

  /// Busca as posições guardadas pelo serviço nativo e processa na ordem,
  /// usando o horário de cada uma (para contar certo o tempo e a pausa automática).
  Future<void> _drainNative() async {
    if (_draining) return;
    _draining = true;
    try {
      final list = await NativeTrack.drain();
      if (list.length > 30) diag.log('Recebidas ${list.length} posições guardadas pelo Android');
      for (final p in list) {
        if (!isActive) break;
        final wall = DateTime.now();
        var at = p.timestamp.toLocal();
        final c = _clock;
        if (c != null && at.isBefore(c)) at = c;
        if (at.isAfter(wall)) at = wall;
        _onPosition(p, at: at);
      }
    } finally {
      _draining = false;
    }
  }

  void _subscribe() {
    _sub?.cancel();
    _listenAt = DateTime.now();
    _sub = Geolocator.getPositionStream(locationSettings: locationSettings(forceLocationManager: _forceLocationManager)).listen(
      _onPosition,
      onError: (Object e) {
        diag.errors++;
        diag.log('Erro do GPS: $e');
        gpsWarning = 'Sinal de GPS indisponível. Verifique se a localização está ligada.';
        notifyListeners();
      },
      onDone: () {
        diag.log('O GPS encerrou a escuta');
        if (isActive) _restartStream('escuta encerrada');
      },
    );
  }

  /// Refaz a escuta do GPS, alternando o provedor.
  void _restartStream(String why) {
    final now = DateTime.now();
    final last = _lastRestart;
    if (last != null && now.difference(last).inSeconds < 10) return;
    _lastRestart = now;
    diag.restarts++;
    if (_native) {
      // O serviço continua ligado; só refaz o pedido de posições (pode em 2º plano).
      if (diag.restarts <= 5 || diag.restarts % 10 == 0) diag.log('Pedindo o GPS de novo ($why)');
      NativeTrack.kick();
      return;
    }
    // Sem o serviço nativo, refazer a escuta em 2º plano derruba o GPS de vez
    // (o Android não deixa religar a localização fora do app): espera voltar.
    if (_inBackground) return;
    _forceLocationManager = !_forceLocationManager;
    diag.log('Reconectando o GPS ($why) · ${_forceLocationManager ? 'GPS do aparelho' : 'provedor do Google'}');
    _subscribe();
  }

  void _watchdog(DateTime now) {
    if (state != RecState.running) return;
    final silent = now.difference(diag.lastRaw ?? _listenAt).inSeconds;
    if (silent >= 12) {
      gpsWarning = 'Sem sinal do GPS há $silent s · reconectando…';
      _restartStream('$silent s sem posição');
    }
    // Sem ponto bom há 25 s, mas o GPS está mandando posições: entra no modo resgate.
    final noFix = now.difference(_lastAcceptedAt ?? _listenAt).inSeconds;
    final badRecently = _lastBadAt != null && now.difference(_lastBadAt!).inSeconds < 5;
    if (!_rescue && !autoPaused && noFix >= 25 && silent < 5 && badRecently) {
      _rescue = true;
      diag.rescue = true;
      diag.log('Modo resgate: aceitando sinal menos preciso (melhor ${diag.bestAccuracy?.round() ?? '?'} m)');
    }
  }

  /// Limites de precisão (mais folgados no modo resgate).
  double get _maxInputAcc => _rescue ? 65 : GpsFilter.maxInputAccuracyM;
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
    _lastDiagSave = DateTime.now();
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
    _flush();
    _saveDiag();
  }

  void onForeground() {
    _inBackground = false;
    if (!isActive) return;
    diag.log('App de volta (${points.length} pontos, ${diag.raw} posições recebidas)');
    _watchdog(DateTime.now());
  }

  Future<void> _stopStream() async {
    _ticker?.cancel();
    _ticker = null;
    if (_native) {
      await _drainNative();
      await NativeTrack.stop();
      _native = false;
    }
    RunNotification.cancel();
    await _sub?.cancel();
    _sub = null;
  }

  void _advanceClock(DateTime now) {
    final c = _clock;
    _clock = now;
    if (c == null || state != RecState.running || autoPaused) return;
    final dt = now.difference(c).inMilliseconds / 1000.0;
    if (dt > 0 && dt < 3600) moving += dt;
  }

  void _onPosition(Position p, {DateTime? at}) {
    if (state != RecState.running) {
      accuracy = p.accuracy;
      return;
    }
    final now = at ?? DateTime.now();
    final t = p.timestamp.toUtc();
    accuracy = p.accuracy;
    diag.onRaw(p.accuracy);
    gpsWarning = p.accuracy > _maxAcc ? 'Sinal de GPS fraco (${p.accuracy.round()} m)' : null;
    // Descarta localização simulada, pontos antigos do cache (de antes do início)
    // e repetidos/fora de ordem.
    if (p.isMocked) {
      diag.mocked++;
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
    var v = p.speed;
    final last = _lastAccepted;
    if ((v <= 0 || !v.isFinite) && last != null) {
      final dt = t.difference(last.time).inMilliseconds / 1000.0;
      if (dt > 0) v = Calc.haversine(last.lat, last.lon, p.latitude, p.longitude) / dt;
    }
    speed = v;

    // Pausa automática decide se este intervalo conta como tempo em movimento.
    if (config.autoPause) {
      final was = autoPaused;
      final nowPaused = _autoPause.update(t, v);
      if (nowPaused != was) {
        if (nowPaused) {
          _advanceClock(now);
          autoPaused = true;
          _paceWindow.clear();
          _say(['Pausa automática.']);
          _notify(force: true);
        } else {
          _clock = now;
          autoPaused = false;
          _say(['Retomando.']);
          _notify(force: true);
        }
      }
    }
    _advanceClock(now);

    // Ponto impreciso com a pessoa parada só atrapalha.
    if (p.accuracy > _maxAcc && v < _autoPause.below) {
      diag.badAccuracy++;
      _lastBadAt = now;
      notifyListeners();
      return;
    }
    if (p.accuracy > _maxInputAcc) {
      diag.badAccuracy++;
      _lastBadAt = now;
      notifyListeners();
      return;
    }
    if (_segmentBreak) _smoother.reset();
    final sm = _smoother.update(p.latitude, p.longitude, p.accuracy, t);

    final verdict = GpsFilter.check(
      accuracy: p.accuracy,
      lat: sm.lat,
      lon: sm.lon,
      time: t,
      lastAccepted: _segmentBreak ? null : last,
      maxSpeed: config.sport.maxSpeedMps,
      maxAccuracy: _maxAcc,
      maxInputAccuracy: _maxInputAcc,
    );
    if (verdict != GpsVerdict.accept) {
      switch (verdict) {
        case GpsVerdict.impossibleJump:
          diag.jumps++;
          _smoother.reset();
          // Muitos saltos seguidos: o último ponto aceito provavelmente estava errado.
          if (diag.jumps % 8 == 0) {
            diag.log('Muitos saltos seguidos: recomeçando o trecho');
            _segmentBreak = true;
          }
        case GpsVerdict.badAccuracy:
          diag.badAccuracy++;
          _lastBadAt = now;
        case GpsVerdict.tooClose:
          diag.tooClose++;
          _lastAcceptedAt = now; // sinal bom, só está parado
        case GpsVerdict.accept:
          break;
      }
      notifyListeners();
      return;
    }
    diag.onAccepted();
    _lastAcceptedAt = now;
    if (_rescue && p.accuracy <= 15) {
      _rescue = false;
      diag.log('Sinal bom de novo: saindo do modo resgate');
    }

    var d = 0.0;
    if (last != null && !_segmentBreak && !autoPaused) {
      d = Calc.haversine(last.lat, last.lon, sm.lat, sm.lon);
    }
    _segmentBreak = false;
    distance += d;
    final point = TrackPoint(
      time: t,
      lat: sm.lat,
      lon: sm.lon,
      alt: p.altitude == 0 || p.altitudeAccuracy > 20 ? null : p.altitude,
      accuracy: p.accuracy,
      speed: v,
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

    if (_pending.length >= 3 || now.difference(_lastFlush).inSeconds >= 2) _flush();
    notifyListeners();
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
      HapticFeedback.heavyImpact();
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
      HapticFeedback.heavyImpact();
      final msg = _coach.onGoalReached(moving);
      _say(['Meta atingida!', msg], force: true);
      _showCoach(msg ?? 'Meta atingida!');
    }
  }

  /// Progresso da meta (0 a 1), ou nulo sem meta.
  double? get goalProgress => switch (config.goalType) {
        GoalType.none => null,
        GoalType.distance => config.goalValue > 0 ? (distance / config.goalValue).clamp(0.0, 1.0) : null,
        GoalType.time => config.goalValue > 0 ? (moving / config.goalValue).clamp(0.0, 1.0) : null,
      };

  Future<void> _flush() async {
    final id = activityId;
    if (id == null || _pending.isEmpty) return;
    final batch = List<TrackPoint>.of(_pending);
    _pending.clear();
    _lastFlush = DateTime.now();
    final first = _savedCount;
    _savedCount += batch.length;
    try {
      await _db().appendPoints(id, first, batch);
    } catch (_) {
      // Mantém os pontos para tentar de novo no próximo lote.
      _pending.insertAll(0, batch);
      _savedCount = first;
    }
  }

  void _showCoach(String? msg) {
    if (msg == null) return;
    coachMessage = msg;
    coachMessageAt = DateTime.now();
  }

  /// Frase a mostrar agora (some depois de 4 s).
  String? get visibleCoachMessage {
    final at = coachMessageAt;
    if (at == null || DateTime.now().difference(at).inSeconds >= 4) return null;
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
    if (!config.voice && !force) return;
    _speaker.say(parts);
  }


  void _applySport() {
    _autoPause.setSport(config.sport);
    _smoother = GpsSmoother(qq: config.sport.smootherQ);
  }

  void _reset() {
    HomeWidget.endLive();
    if (_native) {
      NativeTrack.stop();
      _native = false;
    }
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
    _lastRawTime = null;
    _lastNotify = null;
    RunNotification.cancel();
  }

  // ---------------- Notificação ao vivo ----------------

  DateTime? _lastNotify;

  void _notify({bool force = false}) {
    if (!isActive) return;
    final now = DateTime.now();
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
