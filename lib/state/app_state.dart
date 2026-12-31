import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/accent.dart';
import '../data/database.dart';
import '../domain/achievements.dart';
import '../domain/coach.dart';
import '../domain/goals.dart';
import '../domain/home_widget_data.dart';
import '../domain/intro_messages.dart';
import '../domain/models.dart';
import '../domain/plans.dart';
import '../domain/records.dart';
import '../domain/reminders.dart';
import '../domain/stats.dart';
import '../services/home_widget.dart';
import '../services/run_notification.dart';
import '../services/weather.dart';
import '../services/pcloud.dart';
import '../data/exporters.dart';

/// Treino do plano escolhido para a próxima corrida (preenche a tela Correr).
class RunPreset {
  final int sessionIndex;
  final String type;
  final bool byTime;
  final double value;
  final String label;
  const RunPreset({required this.sessionIndex, required this.type, required this.byTime, required this.value, required this.label});
}

enum IntroMode { always, daily, off }

extension IntroModeX on IntroMode {
  String get key => switch (this) { IntroMode.always => 'sempre', IntroMode.daily => 'dia', IntroMode.off => 'off' };
  String get label => switch (this) {
        IntroMode.always => 'Sempre que abrir',
        IntroMode.daily => 'Uma vez por dia',
        IntroMode.off => 'Desligada',
      };
  static IntroMode parse(String? s, {String? legacyEnabled}) => switch (s) {
        'sempre' => IntroMode.always,
        'dia' => IntroMode.daily,
        'off' => IntroMode.off,
        _ => legacyEnabled == '0' ? IntroMode.off : IntroMode.always,
      };
}

/// De que vidro são as telas: o translúcido, que deixa ver a paisagem, ou o fosco,
/// claro e leitoso.
enum GlassFinish { clear, frosted }

extension GlassFinishX on GlassFinish {
  String get key => switch (this) { GlassFinish.clear => 'translucido', GlassFinish.frosted => 'fosco' };
  String get label => switch (this) { GlassFinish.clear => 'Translúcido', GlassFinish.frosted => 'Fosco' };
  static GlassFinish parse(String? s) => s == 'fosco' ? GlassFinish.frosted : GlassFinish.clear;
}

/// Estado global: perfil e lista de corridas concluídas (mais recentes primeiro).
class AppState extends ChangeNotifier {
  AppState() {
    HomeWidget.onIdle = _scheduleWidget;
  }

  PaceDatabase? _db;

  // ---------------- Widget da tela inicial ----------------

  Timer? _widgetTimer;

  @override
  void notifyListeners() {
    super.notifyListeners();
    _scheduleWidget();
  }

  /// Atualiza o widget (meta da semana) um instante depois da última mudança.
  void _scheduleWidget() {
    if (!autoBackground || HomeWidget.live) return;
    _widgetTimer?.cancel();
    _widgetTimer = Timer(const Duration(milliseconds: 400), () {
      if (HomeWidget.live) return;
      HomeWidget.update(HomeWidgetData.week(runs: activities, goalKm: profile.weeklyGoalKm, now: DateTime.now()));
    });
  }
  UserProfile profile = const UserProfile();
  /// Só as CORRIDAS (recordes, medalhas, metas, planos e lembretes usam esta lista).
  List<Activity> activities = const [];

  /// Corridas e pedais juntos (histórico, início, calendário, backup).
  List<Activity> allActivities = const [];

  /// Só os pedais.
  List<Activity> rides = const [];

  /// Modalidade escolhida na tela de treino.
  Sport sport = Sport.run;

  /// Avisos de voz no pedal a cada N km.
  int bikeVoiceEveryKm = 5;

  void _setAll(List<Activity> all) {
    allActivities = all;
    activities = [for (final a in all) if (!a.isBike) a];
    rides = [for (final a in all) if (a.isBike) a];
  }

  List<Activity> listFor(Sport s) => s == Sport.bike ? rides : activities;

  Future<void> setSport(Sport s) async {
    if (sport == s) return;
    sport = s;
    notifyListeners();
    await db.setKv('sport', s.key);
  }

  /// Modo prioridade: confere GPS preciso, bateria e notificações antes de iniciar.
  bool priorityMode = true;

  Future<void> setPriorityMode(bool v) async {
    priorityMode = v;
    notifyListeners();
    await db.setKv('priority_mode', v ? '1' : '0');
  }

  /// O vidro das telas.
  GlassFinish finish = GlassFinish.clear;

  Future<void> setFinish(GlassFinish v) async {
    if (v == finish) return;
    finish = v;
    notifyListeners();
    await db.setKv('glass_finish', v.key);
  }

  /// O verde dos gráficos, trajetos e botões: a menta de sempre ou o limão.
  Accent accent = Accent.mint;

  Future<void> setAccent(Accent v) async {
    if (v == accent) return;
    accent = v;
    HomeWidget.lime = v == Accent.lime;
    notifyListeners();
    await db.setKv('accent', v.key);
  }

  /// Paisagem escolhida em cada modalidade (o nome da imagem). Sem escolha, uma por dia.
  final _places = <Sport, String?>{};
  String? get place => _places[sport];

  Future<void> setPlace(String? v) async {
    if (v == place) return;
    _places[sport] = v;
    notifyListeners();
    await db.setKv(_placeKey(sport), v ?? '');
  }

  static String _placeKey(Sport s) => 'place_${s.name}';

  /// A luz do vidro acompanha a inclinação do celular.
  bool movingLight = true;

  Future<void> setMovingLight(bool v) async {
    movingLight = v;
    notifyListeners();
    await db.setKv('moving_light', v ? '1' : '0');
  }

  Future<void> setBikeVoiceEveryKm(int v) async {
    bikeVoiceEveryKm = v;
    notifyListeners();
    await db.setKv('bike_voice_every_km', '$v');
  }

  bool ready = false;
  String? error;

  /// Abertura com o Guará: sempre que abrir, uma vez por dia ou desligada.
  IntroMode introMode = IntroMode.always;
  bool get introEnabled => introMode != IntroMode.off;
  List<String> _introRecent = [];

  /// Estilo das mensagens durante a corrida.
  CoachStyle coachStyle = CoachStyle.energetic;

  /// Avisos de voz a cada N km (1, 2, 3 ou 5).
  int voiceEveryKm = 1;
  bool showIntroNow = false;

  /// Melhores esforços por corrida: {id: {metros: segundos}}.
  Map<int, Map<int, int>> efforts = {};
  bool effortsBusy = false;

  /// Plano de treino em andamento.
  ActivePlan? plan;

  /// Treino do plano a carregar na tela Correr.
  RunPreset? pendingPreset;

  /// Lembretes agendados.
  ReminderSettings reminders = const ReminderSettings();

  // ---------- Backup no pCloud ----------

  PCloudService? pcloud;
  String? pcloudEmail;
  DateTime? lastCloudBackup;
  int _lastCloudCount = -1;
  int? lastCloudSize;
  bool cloudAuto = true;
  bool cloudWifiOnly = true;
  /// Há corrida nova esperando Wi-Fi para subir.
  bool cloudWaitingWifi = false;
  bool cloudBusy = false;
  String? cloudError;

  bool get pcloudConnected => pcloud != null;

  Future<void> _loadCloud() async {
    try {
      final raw = await db.getKv('pcloud');
      if (raw == null || raw.isEmpty) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      pcloud = PCloudService('${j['token']}', '${j['host']}');
      pcloudEmail = j['email'] as String?;
      final t = (j['last'] as num?)?.toInt();
      lastCloudBackup = t == null ? null : DateTime.fromMillisecondsSinceEpoch(t);
      _lastCloudCount = (j['count'] as num?)?.toInt() ?? -1;
      lastCloudSize = (j['size'] as num?)?.toInt();
      cloudAuto = j['auto'] as bool? ?? true;
      cloudWifiOnly = j['wifi'] as bool? ?? true;
    } catch (_) {}
  }

  Future<void> _saveCloud() async {
    final c = pcloud;
    await db.setKv(
      'pcloud',
      c == null
          ? ''
          : jsonEncode({
              'token': c.token,
              'host': c.host,
              'email': pcloudEmail,
              'last': lastCloudBackup?.millisecondsSinceEpoch,
              'count': _lastCloudCount,
              'size': lastCloudSize,
              'auto': cloudAuto,
              'wifi': cloudWifiOnly,
            }),
    );
  }

  /// Abre o login no navegador e espera a volta para o app.
  /// [backupNow]: envia um backup logo após conectar (desligado ao restaurar num celular novo).
  Future<void> connectPCloud({bool backupNow = true}) async {
    cloudError = null;
    cloudBusy = true;
    notifyListeners();
    try {
      await PCloudService.startLogin();
      final c = await PCloudService.waitForLogin();
      pcloud = c;
      try {
        pcloudEmail = await c.email();
      } catch (_) {}
      await _saveCloud();
      cloudBusy = false;
      notifyListeners();
      if (backupNow && allActivities.isNotEmpty) await backupToCloud();
    } catch (e) {
      cloudError = '$e';
    } finally {
      cloudBusy = false;
      notifyListeners();
    }
  }

  Future<void> setCloudOptions({bool? auto, bool? wifiOnly}) async {
    if (auto != null) cloudAuto = auto;
    if (wifiOnly != null) cloudWifiOnly = wifiOnly;
    await _saveCloud();
    notifyListeners();
    await _autoCloudBackup();
  }

  /// Chamado quando o app volta ao primeiro plano (tenta o envio pendente).
  Future<void> cloudTick() => _autoCloudBackup();

  Future<void> disconnectPCloud() async {
    pcloud = null;
    pcloudEmail = null;
    lastCloudBackup = null;
    lastCloudSize = null;
    cloudWaitingWifi = false;
    _lastCloudCount = -1;
    await _saveCloud();
    notifyListeners();
  }

  /// Envia um backup agora (e mantém só os 3 mais recentes no pCloud).
  /// Sem os .gpx: a restauração usa só o backup.json, que já tem todos os pontos.
  Future<bool> backupToCloud() async {
    final c = pcloud;
    if (c == null || cloudBusy) return false;
    cloudBusy = true;
    cloudError = null;
    notifyListeners();
    try {
      final bytes = Uint8List.fromList(await BackupCodec.build(db, gpx: false));
      final n = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      await c.upload(
          'pace_backup_${n.year}-${two(n.month)}-${two(n.day)}_${two(n.hour)}${two(n.minute)}_${allActivities.length}c.zip',
          bytes);
      try {
        await c.prune();
      } catch (_) {}
      lastCloudBackup = n;
      lastCloudSize = bytes.length;
      cloudWaitingWifi = false;
      _lastCloudCount = allActivities.length;
      await _saveCloud();
      return true;
    } catch (e) {
      cloudError = '$e';
      if (e is PCloudException && e.message.contains('expirou')) await disconnectPCloud();
      return false;
    } finally {
      cloudBusy = false;
      notifyListeners();
    }
  }

  /// Automático: depois de uma corrida nova ou se passou uma semana.
  Future<void> _autoCloudBackup() async {
    // Nunca envia backup vazio (celular novo ainda sem treinos).
    if (pcloud == null || !cloudAuto || cloudBusy || allActivities.isEmpty) return;
    final last = lastCloudBackup;
    final changed = allActivities.length != _lastCloudCount;
    final old = last == null || DateTime.now().difference(last).inDays >= 7;
    if (!changed && !old) return;
    if (cloudWifiOnly) {
      final net = await PCloudService.network();
      if (net != 'wifi') {
        if (!cloudWaitingWifi) {
          cloudWaitingWifi = true;
          notifyListeners();
        }
        return;
      }
    }
    await backupToCloud();
  }

  Future<({int restored, int skipped})> restoreFromCloud(int fileId) async {
    final c = pcloud!;
    cloudBusy = true;
    notifyListeners();
    try {
      final bytes = await c.download(fileId);
      final r = await BackupCodec.restore(db, bytes);
      profile = await db.getProfile();
      await reload();
      return r;
    } finally {
      cloudBusy = false;
      notifyListeners();
    }
  }

  /// Tempo agora (para o céu da tela Correr).
  WeatherNow? weather;
  bool _weatherBusy = false;

  /// Atualiza a previsão se tiver mais de 30 min (sem internet, mantém a anterior).
  Future<void> refreshWeather(double lat, double lon) async {
    if (!autoBackground || _weatherBusy) return;
    final w = weather;
    if (w != null && DateTime.now().difference(w.fetchedAt).inMinutes < 30) return;
    _weatherBusy = true;
    try {
      final n = await WeatherService.fetch(lat, lon);
      if (n != null) {
        weather = n;
        notifyListeners();
        await db.setKv('weather', jsonEncode(n.toJson()));
      }
    } finally {
      _weatherBusy = false;
    }
  }

  PaceDatabase get db => _db!;

  /// Em testes o trabalho de fundo é chamado à mão (ver [afterChange]).
  bool autoBackground = true;

  /// [beforeReady] roda com o banco aberto e antes de as telas aparecerem.
  Future<void> init({PaceDatabase? database, Future<void> Function()? beforeReady}) async {
    try {
      _db = database ?? await PaceDatabase.open();
      profile = await db.getProfile();
      _setAll(await db.listActivities());
      sport = SportX.parse(await db.getKv('sport'));
      bikeVoiceEveryKm = int.tryParse(await db.getKv('bike_voice_every_km') ?? '') ?? 5;
      priorityMode = (await db.getKv('priority_mode')) != '0';
      finish = GlassFinishX.parse(await db.getKv('glass_finish'));
      accent = AccentX.parse(await db.getKv('accent'));
      HomeWidget.lime = accent == Accent.lime;
      movingLight = (await db.getKv('moving_light')) != '0';
      for (final s in Sport.values) {
        final v = await db.getKv(_placeKey(s));
        _places[s] = v == null || v.isEmpty ? null : v;
      }
      introMode = IntroModeX.parse(await db.getKv('intro_mode'), legacyEnabled: await db.getKv('intro_enabled'));
      try {
        _introRecent = ((jsonDecode(await db.getKv('intro_recent') ?? '[]') as List).cast<String>());
      } catch (_) {}
      coachStyle = CoachStyleX.parse(await db.getKv('coach_style'));
      voiceEveryKm = int.tryParse(await db.getKv('voice_every_km') ?? '') ?? 1;
      await _loadExtras();
      await _loadCloud();
      final last = await db.getKv('intro_last_day');
      final open = await db.listActivities(status: ActivityStatus.inProgress);
      final today = _dayKey(DateTime.now());
      showIntroNow = introEnabled && profile.isComplete && open.isEmpty && (introMode == IntroMode.always || last != today);
    } catch (e) {
      error = 'Não foi possível abrir o banco de dados: $e';
    }
    if (error == null) {
      try {
        await beforeReady?.call();
      } catch (e, s) {
        // Um treino que não dá para continuar não pode impedir o app de abrir.
        FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s, library: 'pace'));
      }
    }
    ready = true;
    notifyListeners();
    if (error == null && autoBackground) unawaited(afterChange());
  }

  Future<void> _loadExtras() async {
    try {
      final raw = await db.getKv('efforts_v1');
      if (raw != null) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        efforts = {
          for (final e in m.entries)
            int.parse(e.key): {for (final x in (e.value as Map<String, dynamic>).entries) int.parse(x.key): (x.value as num).toInt()},
        };
      }
    } catch (_) {
      efforts = {};
    }
    try {
      final p = await db.getKv('plan_active');
      plan = (p == null || p.isEmpty) ? null : ActivePlan.fromJson(jsonDecode(p) as Map<String, dynamic>);
    } catch (_) {
      plan = null;
    }
    try {
      final wr = await db.getKv('weather');
      if (wr != null) {
        final w = WeatherNow.fromJson(jsonDecode(wr) as Map<String, dynamic>);
        // Previsão guardada só vale por 3 horas.
        if (w != null && DateTime.now().difference(w.fetchedAt).inHours < 3) weather = w;
      }
    } catch (_) {}
    try {
      final r = await db.getKv('reminders');
      reminders = r == null ? ReminderSettings.suggested(activities, DateTime.now()) : ReminderSettings.fromJson(jsonDecode(r) as Map<String, dynamic>);
    } catch (_) {}
  }

  /// Depois de abrir o app ou mudar o histórico: esforços novos, plano e lembretes.
  Future<void> afterChange() async {
    await ensureEfforts();
    final p = plan;
    if (p != null) {
      final marked = p.autoMark(activities);
      if (!identical(marked, p)) await _savePlan(marked);
    }
    await rescheduleReminders();
    await _autoCloudBackup();
  }

  /// Calcula (uma vez) os melhores esforços das corridas que ainda não têm.
  Future<void> ensureEfforts() async {
    if (effortsBusy) return;
    final missing = [for (final a in activities) if (a.id != null && !efforts.containsKey(a.id)) a.id!];
    if (missing.isEmpty) return;
    effortsBusy = true;
    notifyListeners();
    try {
      var n = 0;
      for (final id in missing) {
        final pts = await db.getPoints(id);
        efforts = {...efforts, id: bestEfforts(pts)};
        if (++n % 25 == 0) {
          await _saveEfforts();
          notifyListeners();
        }
      }
      await _saveEfforts();
    } catch (_) {
    } finally {
      effortsBusy = false;
      _cache.clear();
      notifyListeners();
    }
  }

  Future<void> _saveEfforts() => db.setKv(
        'efforts_v1',
        jsonEncode({
          for (final e in efforts.entries) '${e.key}': {for (final x in e.value.entries) '${x.key}': x.value},
        }),
      );

  // ---------- Recordes, conquistas e metas (com cache) ----------

  final Map<String, Object> _cache = {};

  T _cached<T extends Object>(String key, T Function() build) {
    final k = '$key:${activities.length}:${activities.isEmpty ? 0 : activities.first.id}:${efforts.length}:${profile.weeklyGoalKm}';
    return (_cache[k] ??= build()) as T;
  }

  Records get records => _cached('records', () => Records.compute(activities, efforts));

  List<Achievement> get badges =>
      _cached('badges', () => computeAchievements(activities, efforts, weeklyGoalKm: profile.weeklyGoalKm));

  GoalStatus goal(GoalPeriod p, DateTime now) => GoalStatus.of(
        p,
        switch (p) {
          GoalPeriod.week => profile.weeklyGoalKm,
          GoalPeriod.month => profile.monthlyGoalKm,
          GoalPeriod.year => profile.yearlyGoalKm,
        },
        activities,
        now,
      );

  // ---------- Plano de treino ----------

  Future<void> _savePlan(ActivePlan? p) async {
    plan = p;
    notifyListeners();
    if (p == null) {
      await db.setKv('plan_active', '');
    } else {
      await db.setKv('plan_active', jsonEncode(p.toJson()));
    }
  }

  Future<void> startPlan(String id, DateTime startDay) async {
    await _savePlan(ActivePlan(planId: id, start: DateTime(startDay.year, startDay.month, startDay.day)));
    await rescheduleReminders();
  }

  Future<void> stopPlan() async {
    pendingPreset = null;
    await _savePlan(null);
    await rescheduleReminders();
  }

  Future<void> toggleSession(int index) async {
    final p = plan;
    if (p == null) return;
    final d = Map<int, int>.from(p.done);
    if (d.containsKey(index)) {
      d.remove(index);
    } else {
      d[index] = 0;
    }
    await _savePlan(p.copyWith(done: d));
    await rescheduleReminders();
  }

  void usePlanSession(int index) {
    final s = plan?.plan?.sessions[index];
    if (s == null) return;
    pendingPreset = RunPreset(
      sessionIndex: index,
      type: s.type,
      byTime: s.byTime,
      value: s.value,
      label: 'Semana ${s.week}, treino ${s.n}',
    );
    notifyListeners();
  }

  void clearPreset() {
    pendingPreset = null;
  }

  // ---------- Lembretes ----------

  Future<void> setReminders(ReminderSettings r) async {
    reminders = r;
    notifyListeners();
    await db.setKv('reminders', jsonEncode(r.toJson()));
    await rescheduleReminders();
  }

  Future<void> rescheduleReminders() async {
    final notes = planReminders(
      activities: activities,
      s: reminders,
      weeklyGoalKm: profile.weeklyGoalKm,
      now: DateTime.now(),
      plan: plan,
    );
    await RunNotification.schedule([for (final n in notes) n.toJson()]);
  }

  static String _dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

  /// Marca a abertura de hoje como vista.
  Future<void> introShown() async {
    showIntroNow = false;
    notifyListeners();
    await db.setKv('intro_last_day', _dayKey(DateTime.now()));
  }

  Future<void> setVoiceEveryKm(int v) async {
    voiceEveryKm = v;
    notifyListeners();
    await db.setKv('voice_every_km', '$v');
  }

  Future<void> setCoachStyle(CoachStyle s) async {
    coachStyle = s;
    notifyListeners();
    await db.setKv('coach_style', s.key);
  }

  Future<void> setIntroMode(IntroMode m) async {
    introMode = m;
    notifyListeners();
    await db.setKv('intro_mode', m.key);
  }

  /// Volta do segundo plano depois de um tempo: no modo "sempre", o Guará aparece de novo.
  void appResumed(Duration away, {required bool recording}) {
    if (introMode != IntroMode.always || recording || !profile.isComplete || showIntroNow) return;
    if (away < const Duration(minutes: 30)) return;
    showIntroNow = true;
    notifyListeners();
  }

  /// Recado da abertura (sem repetir os últimos mostrados).
  IntroMessage pickIntro(DateTime now) {
    final m = IntroMessages.pick(
      name: profile.name,
      now: now,
      runs: activities,
      rides: rides,
      weeklyGoalKm: profile.weeklyGoalKm,
      week: weekStats(now),
      recent: _introRecent,
    );
    _introRecent = [m.text, m.tip, ..._introRecent.where((t) => t != m.text && t != m.tip)].take(16).toList();
    unawaited(db.setKv('intro_recent', jsonEncode(_introRecent)));
    return m;
  }

  Future<void> reload() async {
    _setAll(await db.listActivities());
    _cache.clear();
    notifyListeners();
    if (autoBackground) unawaited(afterChange());
  }

  Future<void> saveProfile(UserProfile p) async {
    await db.saveProfile(p);
    profile = p;
    _cache.clear();
    notifyListeners();
    if (autoBackground) unawaited(rescheduleReminders());
  }

  Future<void> updateActivity(Activity a) async {
    await db.updateActivity(a);
    await reload();
  }

  Future<void> deleteActivity(int id) async {
    await db.deleteActivity(id);
    await reload();
  }

  // ---------- Totais prontos para as telas ----------

  PeriodStats get lifetime => PeriodStats.of(activities);

  DateTime? get firstRunDate => activities.isEmpty ? null : activities.last.start;

  PeriodStats weekStats(DateTime nowLocal, {int weeksAgo = 0}) {
    final start = Periods.weekStart(nowLocal).subtract(Duration(days: 7 * weeksAgo));
    final end = DateTime(start.year, start.month, start.day + 7);
    return PeriodStats.of(Periods.between(activities, start, end));
  }

  /// Mesmo trecho da semana anterior (de segunda até o mesmo dia/hora), para comparação justa.
  PeriodStats lastWeekSameSpan(DateTime nowLocal) {
    final thisStart = Periods.weekStart(nowLocal);
    final start = thisStart.subtract(const Duration(days: 7));
    final end = nowLocal.subtract(const Duration(days: 7));
    return PeriodStats.of(Periods.between(activities, start, end));
  }

  PeriodStats dayStats(DateTime nowLocal) {
    final start = Periods.dayStart(nowLocal);
    final end = DateTime(start.year, start.month, start.day + 1);
    return PeriodStats.of(Periods.between(activities, start, end));
  }
}
