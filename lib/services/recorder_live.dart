part of 'recorder.dart';

/// O treino que sobrevive ao app.
///
/// A cada gravação, a situação completa vai para o banco junto com os pontos,
/// inclusive até onde a caixa-preta já foi lida. Se o app cair, ao voltar ele
/// parte dessa situação e relê o que o gravador escreveu desde então: o resultado
/// é o mesmo de quem nunca caiu.
extension RecorderLive on Recorder {
  /// Depois disto o treino não continua sozinho: o app pergunta o que fazer
  /// (o mesmo prazo do gravador, em TrackService.kt).
  static const maxAway = Duration(minutes: 10);

  Map<String, Object?> _snapshot() => {
        'v': 1,
        'id': activityId,
        'session': _session,
        'offset': _offset,
        'clock': _clock?.millisecondsSinceEpoch,
        'paused': state == RecState.paused,
        'config': config.toJson(),
        'distance': distance,
        'moving': moving,
        'maxKmh': maxKmh,
        'auto': autoPaused,
        'slow': _autoPause.slowSince?.millisecondsSinceEpoch,
        'raw': _lastRawTime?.millisecondsSinceEpoch,
        'break': _segmentBreak,
        'smooth': _smoother.state,
        'gate': _gate.toJson(),
        'prevMov': _prevMov,
        'prevDist': _prevDist,
        'splits': [for (final x in splits) x.sec],
        'splitMov': _lastSplitMov,
        'laps': [for (final l in laps) [l.distM, l.sec, l.manual]],
        'nextLap': _nextLap,
        'lapMov': _lapStartMov,
        'lapDist': _lapStartDist,
        'goalDone': _goalAnnounced,
        'ghostSign': _ghostSign,
        'ghostDone': ghostDone,
        'ghostDelta': ghostDelta,
        'coach': _coach.toJson(),
        'diag': diag.counters,
      };

  Future<Map<String, Object?>?> _readLive() async {
    try {
      final raw = await _db().getKv(Recorder.liveKey);
      if (raw == null || raw.isEmpty) return null;
      final j = Map<String, Object?>.from(jsonDecode(raw) as Map);
      return j['v'] == 1 && j['id'] is int && j['session'] is String ? j : null;
    } catch (_) {
      return null;
    }
  }

  /// O treino acabou: não há mais o que continuar.
  Future<void> _forgetLive() async {
    while (_flushing != null) {
      await _flushing;
    }
    try {
      await _db().deleteKv(Recorder.liveKey);
    } catch (_) {}
  }

  Future<Ghost?> _ghostFrom(Object? j) async {
    if (j is! Map) return null;
    final pace = (j['pace'] as num?)?.toDouble();
    if (pace != null) return Ghost.pace(pace);
    final id = (j['id'] as num?)?.toInt();
    if (id == null) return null;
    final a = await _db().getActivity(id);
    return a == null ? null : Ghost.fromRun(a, await _db().getPoints(id), label: j['label'] as String?);
  }

  /// Volta tudo ao último instante guardado.
  Future<void> _restore(Map<String, Object?> j, Activity a) async {
    _reset();
    final db = _db();
    double d(String k) => (j[k] as num?)?.toDouble() ?? 0;
    DateTime? t(String k, {bool utc = false}) {
      final v = (j[k] as num?)?.toInt();
      return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v, isUtc: utc);
    }

    final cfg = Map<String, Object?>.from(j['config'] as Map);
    config = RunConfig.fromJson(cfg, ghost: await _ghostFrom(cfg['ghost']));
    _applySport();
    activityId = a.id;
    startTime = a.start;
    _session = j['session'] as String;
    _offset = (j['offset'] as num?)?.toInt() ?? 0;
    points.addAll(await db.getPoints(a.id!));
    _savedCount = points.length;
    _lastAccepted = points.lastOrNull;
    distance = d('distance');
    moving = d('moving');
    maxKmh = d('maxKmh');
    autoPaused = j['auto'] == true;
    _autoPause.restore(paused: autoPaused, slowSince: t('slow', utc: true));
    _lastRawTime = t('raw', utc: true);
    _segmentBreak = j['break'] == true;
    _smoother.state = (j['smooth'] as List?)?.cast<num>();
    _gate.restore(j['gate']);
    _prevMov = d('prevMov');
    _prevDist = d('prevDist');
    for (final (i, sec) in ((j['splits'] as List?) ?? const []).cast<num>().indexed) {
      splits.add(Split(km: i + 1, distM: 1000, sec: sec.toDouble()));
    }
    _nextKm = (splits.length + 1) * 1000.0;
    _lastSplitMov = d('splitMov');
    for (final (i, l) in ((j['laps'] as List?) ?? const []).cast<List<Object?>>().indexed) {
      laps.add(Lap(index: i + 1, distM: (l[0] as num).toDouble(), sec: (l[1] as num).toDouble(), manual: l[2] == true));
    }
    _nextLap = d('nextLap');
    _lapStartMov = d('lapMov');
    _lapStartDist = d('lapDist');
    _goalAnnounced = j['goalDone'] == true;
    _ghostSign = (j['ghostSign'] as num?)?.toInt() ?? 0;
    ghostDone = j['ghostDone'] == true;
    ghostDelta = (j['ghostDelta'] as num?)?.toDouble();
    _clock = t('clock');
    _listenAt = _clock ?? _now();
    _coach = await _newCoach(config, startedAt: a.start.toLocal())
      ..restore(j['coach']);
    diag.copyFrom(RecDiag.fromJsonString(await db.getKv('rec_diag')));
    if (j['diag'] case final Map<String, Object?> c) diag.counters = c.cast<String, num>();
    state = j['paused'] == true ? RecState.paused : RecState.running;
  }

  /// Chamado quando o app nasce. Se havia um treino valendo, continua sozinho de
  /// onde estava, relendo o que foi gravado enquanto o app esteve fora. Se ele
  /// ficou parado tempo demais, só salva o que o gravador guardou e deixa a
  /// decisão para a pessoa (ver HomeShell).
  Future<void> wake() async {
    if (isActive) return;
    final info = await track.info();
    final live = await _readLive();
    final a = live == null ? null : await _db().getActivity(live['id'] as int);
    if (live == null || a == null || a.status != ActivityStatus.inProgress) {
      await _forgetLive();
      // GPS ligado para um treino que já não existe.
      if (info != null && info.on && info.session.startsWith('treino-')) await track.stop();
      return;
    }
    final mine = info != null && info.session == live['session'];
    final seen = info?.lastSeen;
    final alive = mine && info.on && seen != null && _now().difference(seen) < maxAway;
    await _restore(live, a);
    final file = mine ? info.path : null;
    final before = points.length;
    if (file != null) {
      _box = BoxReader(file, offset: _offset);
      unawaited(_initTts());
      await _drain();
    }
    diag.recoveries++;
    diag.log('App reaberto: ${points.length - before} pontos recuperados do arquivo');
    if (!alive) {
      _closeGate();
      await _flush(force: true);
      await _saveDiag();
      _reset();
      state = RecState.idle;
      if (mine && info.on) await track.stop();
      return;
    }
    woke = true;
    _notify(force: true);
    final hole = _hole;
    await _listen(path: file);
    await _flush(force: true);
    if (state == RecState.running && hole >= const Duration(seconds: 20)) {
      _say([isBike ? 'Pedal retomado.' : 'Corrida retomada.']);
    }
    _changed();
  }

  /// Retoma um treino que ficou parado tempo demais para continuar sozinho.
  Future<void> resumeInterrupted(Activity a) async {
    if (isActive) return;
    final live = await _readLive();
    if (live != null && live['id'] == a.id) {
      await _restore(live, a);
    } else {
      await _restoreFromPoints(a);
    }
    _closeGate();
    _segmentBreak = true; // o caminho feito com a gravação parada não entra
    _clock = _now();
    state = RecState.running;
    diag.log('Retomada (${points.length} pontos já salvos)');
    _notify(force: true);
    await _listen();
    unawaited(_initTts());
    await _flush(force: true);
    _say([isBike ? 'Pedal retomado.' : 'Corrida retomada.']);
    _changed();
  }

  /// Sem a situação guardada (treino de uma versão antiga do app): refaz pelos pontos.
  Future<void> _restoreFromPoints(Activity a) async {
    _reset();
    final db = _db();
    final pts = await db.getPoints(a.id!);
    activityId = a.id;
    startTime = a.start;
    _session = 'treino-${a.id}-${_now().millisecondsSinceEpoch}';
    config = RunConfig(type: a.type, sport: a.sport, coachStyle: _defaultStyle(), voiceEveryKm: a.isBike ? 5 : 1);
    _applySport();
    await _beginDiag('Retomada de uma versão anterior');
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
  }

  /// Salva como está um treino interrompido e garante o GPS desligado.
  Future<void> saveInterrupted(Activity a) async {
    final live = await _readLive();
    List<Lap>? laps;
    if (live != null && live['id'] == a.id) {
      laps = [
        for (final (i, l) in ((live['laps'] as List?) ?? const []).cast<List<Object?>>().indexed)
          Lap(index: i + 1, distM: (l[0] as num).toDouble(), sec: (l[1] as num).toDouble(), manual: l[2] == true),
      ];
    }
    await track.stop();
    await Recorder.finalizeActivity(_db(), a.id!, weightKg: _weightKg(), extraLaps: laps);
    await _forgetLive();
  }

  /// Descarta um treino interrompido e garante o GPS desligado.
  Future<void> discardInterrupted(Activity a) async {
    await track.stop();
    await _forgetLive();
    await _db().deleteActivity(a.id!);
  }
}
