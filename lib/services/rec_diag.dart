import 'dart:convert';

import '../domain/black_box.dart';

/// Diagnóstico de uma gravação: quantos pontos de GPS chegaram, quantos entraram
/// e por que os outros ficaram de fora. Fica salvo para explicar uma corrida
/// que "não gravou" e mostrar em Perfil › Diagnóstico da gravação.
class RecDiag {
  DateTime? startedAt;
  String sport = '';
  String precise = '?'; // localização precisa / aproximada
  String phone = ''; // aparelho e permissões, no início do treino
  int raw = 0;
  int accepted = 0;
  int badAccuracy = 0;
  int jumps = 0;
  int tooClose = 0;
  int mocked = 0;

  /// Vezes em que o GPS mudou de lugar e ficou, e os metros contados pela velocidade
  /// nesses momentos (ver [FixGate]).
  int moved = 0;
  double bridged = 0;
  int old = 0;
  int errors = 0;
  int restarts = 0;
  int backgrounds = 0;
  double? bestAccuracy;
  DateTime? firstRaw;
  DateTime? firstFix;
  DateTime? lastRaw;
  DateTime? lastAccepted;
  bool rescue = false;
  double distanceM = 0;
  double movingSec = 0;

  /// Tempo com o treino valendo (sem a pausa manual) e posições que chegaram
  /// nele, a uma por segundo (ver [FixCount]).
  double runSec = 0;
  int covered = 0;
  FixCount _count = FixCount();

  /// Dessas, as que vieram do satélite; e os intervalos entre elas (sem contar os
  /// sumiços), que dão o ritmo do GPS.
  int sat = 0;
  FixCount _satCount = FixCount();
  DateTime? _satTime;
  double gapSec = 0;
  int gaps = 0;

  /// Batidas do gravador, em quantas o chip estava em força total e o degrau mais
  /// alto a que a insistência com um GPS lento chegou.
  int beats = 0, fullBeats = 0, force = 0;

  /// Maior tempo sem nenhuma posição (s).
  double longestGap = 0;

  /// Vezes em que o app foi reaberto no meio do treino e em que o gravador foi religado.
  int recoveries = 0;
  int revived = 0;
  final List<String> events = [];

  /// Parte do tempo em que o GPS estava mandando posições (0 a 1).
  double? get coverage => runSec < 30 ? null : (covered / runSec).clamp(0.0, 1.0);

  /// Segundos entre uma posição do satélite e a seguinte, em média (nulo com poucas).
  double? get every => gaps < 20 ? null : gapSec / gaps;

  void reset() {
    startedAt = DateTime.now();
    sport = '';
    precise = '?';
    phone = '';
    raw = accepted = badAccuracy = jumps = tooClose = mocked = old = errors = restarts = backgrounds = moved = 0;
    covered = sat = gaps = beats = fullBeats = force = recoveries = revived = 0;
    runSec = longestGap = gapSec = bridged = 0;
    _count = FixCount();
    _satCount = FixCount();
    _satTime = null;
    bestAccuracy = null;
    firstRaw = firstFix = lastRaw = lastAccepted = null;
    rescue = false;
    distanceM = 0;
    movingSec = 0;
    events.clear();
  }

  void log(String e, {DateTime? at}) {
    final t = at ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    events.add('${two(t.hour)}:${two(t.minute)}:${two(t.second)}  $e');
    // Guarda o começo (onde costuma estar a causa) e o fim; corta o meio.
    if (events.length > 200) {
      if (events[40].startsWith('…')) {
        events.removeAt(41);
      } else {
        events[40] = '… (eventos do meio omitidos)';
      }
    }
  }

  void onRaw(BoxFix p, DateTime now) {
    final accuracy = p.accuracy;
    raw++;
    firstRaw ??= now;
    final last = lastRaw;
    if (_count.add(p)) covered++;
    if (!p.backup && _satCount.add(p)) {
      sat++;
      final t = _satTime;
      final gap = t == null ? null : p.time.difference(t).inMilliseconds / 1000;
      if (gap != null && gap > 0 && gap <= 12) {
        gapSec += gap;
        gaps++;
      }
      _satTime = p.time;
    }
    if (last != null) {
      final gap = now.difference(last).inMilliseconds / 1000;
      if (gap > longestGap) longestGap = gap;
    }
    lastRaw = now;
    final b = bestAccuracy;
    if (b == null || accuracy < b) bestAccuracy = accuracy;
  }

  void onBeat(BoxBeat b) {
    beats++;
    if ((b.raws ?? 0) >= 5) fullBeats++;
    if (b.force > force) force = b.force;
  }

  void onAccepted([DateTime? at]) {
    final now = at ?? DateTime.now();
    accepted++;
    if (firstFix == null) {
      firstFix = now;
      final s = startedAt;
      log('Primeiro ponto válido${s == null ? '' : ' após ${now.difference(s).inSeconds} s'}', at: at);
    }
    lastAccepted = now;
  }

  /// Explicação curta, em português simples, do que aconteceu.
  String explain() {
    if (raw == 0) {
      return 'O celular não entregou nenhuma posição de GPS ao app. '
          'Normalmente é a economia de bateria fechando o app em segundo plano, ou a localização desligada.';
    }
    if (accepted == 0 && badAccuracy > 0) {
      final b = bestAccuracy;
      return 'Chegaram $raw posições, mas todas imprecisas'
          '${b == null ? '' : ' (melhor: ${b.round()} m)'}. '
          '${precise == 'aproximada' ? 'A localização do PACE está como "aproximada": troque para "precisa". ' : ''}'
          'Ao ar livre, espere o sinal ficar "Bom" antes de iniciar.';
    }
    if (accepted < 3) {
      return 'Chegaram $raw posições e só $accepted foram aproveitadas. '
          'O GPS ficou sem sinal bom durante quase todo o treino.';
    }
    // O GPS manda ~1 posição por segundo; bem menos que isso = ficou mudo boa parte do tempo.
    final c = coverage, e = every;
    if (c != null && runSec > 120 && c < 0.85 && e != null && e >= 1.8 && longestGap < 15) {
      return 'O celular mandou o GPS devagar: em média uma posição a cada ${e.toStringAsFixed(1).replaceAll('.', ',')} s, '
          'em vez de uma por segundo. A distância pode sair um pouco menor nas curvas.';
    }
    if (c != null && runSec > 120 && c < 0.85) {
      return 'O GPS ficou mudo em parte do treino: chegou posição em ${(c * 100).round()}% do tempo '
          'e a maior falha durou ${_span(longestGap)}. Os avisos abaixo mostram o motivo.';
    }
    if (c == null && movingSec > 120 && raw < movingSec * 0.3) {
      final pct = (raw / movingSec * 100).round();
      return 'O GPS ficou mudo durante boa parte do treino: chegaram $raw posições, '
          'cerca de $pct% do esperado. Quase sempre é o Android cortando a localização '
          'com a tela apagada ou o app em segundo plano.';
    }
    if (c != null) {
      return 'Gravação completa: chegou posição em ${(c * 100).round()}% do tempo'
          '${longestGap >= 5 ? ', e a maior falha durou ${_span(longestGap)}' : ', sem falhas'}.';
    }
    return 'Gravação normal: $raw posições recebidas, $accepted aproveitadas.';
  }

  static String _span(double sec) {
    final s = sec.round();
    return s < 90 ? '$s segundos' : '${(s / 60).round()} minutos';
  }

  String report() {
    String t(DateTime? d) => d == null ? '—' : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';
    return [
      'Diagnóstico da gravação (PACE)',
      'Início: ${startedAt?.toString().substring(0, 19) ?? '—'} · $sport',
      phone.isEmpty ? 'Localização: $precise' : phone,
      'Distância: ${(distanceM / 1000).toStringAsFixed(2)} km · Tempo: ${(movingSec / 60).toStringAsFixed(1)} min',
      'Posições recebidas: $raw · aproveitadas: $accepted',
      'Descartadas: imprecisas $badAccuracy · saltos $jumps · perto demais $tooClose · antigas $old · simuladas $mocked',
      if (moved > 0) 'O GPS mudou de lugar $moved×: ${bridged.round()} m contados pela velocidade',
      'Melhor precisão: ${bestAccuracy?.round() ?? '—'} m · 1ª posição ${t(firstRaw)} · 1º ponto válido ${t(firstFix)}',
      if (coverage case final c?) 'Posição em ${(c * 100).round()}% do tempo · maior falha: ${_span(longestGap)}',
      'Do satélite: $sat · Wi-Fi e torres: ${covered > sat ? covered - sat : 0}'
          '${every == null ? '' : ' · uma a cada ${every!.toStringAsFixed(1).replaceAll('.', ',')} s'}',
      if (beats > 0) 'Força total do GPS: ${fullBeats * 4 >= beats ? 'sim' : 'não'} · insistência: $force',
      'App reaberto no meio: $recoveries× · gravador religado: $revived×',
      'Erros do GPS: $errors · reconexões: $restarts · modo resgate: ${rescue ? 'sim' : 'não'} · app em 2º plano: $backgrounds×',
      '',
      explain(),
      '',
      'Eventos:',
      ...events,
    ].join('\n');
  }

  /// Os números, para guardar junto com os pontos: assim continuam exatos se o app
  /// for reaberto (o registro completo é salvo com menos frequência).
  Map<String, num> get counters => {
        'raw': raw,
        'accepted': accepted,
        'badAccuracy': badAccuracy,
        'jumps': jumps,
        'tooClose': tooClose,
        'moved': moved,
        'bridged': bridged,
        'old': old,
        'covered': covered,
        'sat': sat,
        'gapSec': gapSec,
        'gaps': gaps,
        'beats': beats,
        'fullBeats': fullBeats,
        'force': force,
        'runSec': runSec,
        'longestGap': longestGap,
        'revived': revived,
        'recoveries': recoveries,
        if (lastRaw != null) 'lastRaw': lastRaw!.millisecondsSinceEpoch,
      };

  set counters(Map<String, num> c) {
    int n(String k, int now) => c[k]?.toInt() ?? now;
    raw = n('raw', raw);
    accepted = n('accepted', accepted);
    badAccuracy = n('badAccuracy', badAccuracy);
    jumps = n('jumps', jumps);
    tooClose = n('tooClose', tooClose);
    moved = n('moved', moved);
    bridged = c['bridged']?.toDouble() ?? bridged;
    old = n('old', old);
    covered = n('covered', covered);
    sat = n('sat', sat);
    gapSec = c['gapSec']?.toDouble() ?? gapSec;
    gaps = n('gaps', gaps);
    beats = n('beats', beats);
    fullBeats = n('fullBeats', fullBeats);
    force = n('force', force);
    runSec = c['runSec']?.toDouble() ?? runSec;
    longestGap = c['longestGap']?.toDouble() ?? longestGap;
    revived = n('revived', revived);
    recoveries = n('recoveries', recoveries);
    final t = c['lastRaw']?.toInt();
    lastRaw = t == null ? null : DateTime.fromMillisecondsSinceEpoch(t);
  }

  /// Continua o diagnóstico de antes de o app ser reaberto.
  void copyFrom(RecDiag? o) {
    reset();
    if (o == null) return;
    startedAt = o.startedAt;
    sport = o.sport;
    precise = o.precise;
    phone = o.phone;
    raw = o.raw;
    accepted = o.accepted;
    badAccuracy = o.badAccuracy;
    jumps = o.jumps;
    tooClose = o.tooClose;
    moved = o.moved;
    bridged = o.bridged;
    mocked = o.mocked;
    old = o.old;
    errors = o.errors;
    restarts = o.restarts;
    backgrounds = o.backgrounds;
    bestAccuracy = o.bestAccuracy;
    firstRaw = o.firstRaw;
    firstFix = o.firstFix;
    rescue = o.rescue;
    distanceM = o.distanceM;
    movingSec = o.movingSec;
    runSec = o.runSec;
    covered = o.covered;
    sat = o.sat;
    gapSec = o.gapSec;
    gaps = o.gaps;
    beats = o.beats;
    fullBeats = o.fullBeats;
    force = o.force;
    longestGap = o.longestGap;
    recoveries = o.recoveries;
    revived = o.revived;
    events.addAll(o.events);
  }

  Map<String, Object?> toJson() => {
        'startedAt': startedAt?.toIso8601String(),
        'sport': sport,
        'precise': precise,
        'phone': phone,
        'raw': raw,
        'accepted': accepted,
        'badAccuracy': badAccuracy,
        'jumps': jumps,
        'tooClose': tooClose,
        'moved': moved,
        'bridged': bridged,
        'mocked': mocked,
        'old': old,
        'errors': errors,
        'restarts': restarts,
        'backgrounds': backgrounds,
        'bestAccuracy': bestAccuracy,
        'firstRaw': firstRaw?.toIso8601String(),
        'firstFix': firstFix?.toIso8601String(),
        'rescue': rescue,
        'distanceM': distanceM,
        'movingSec': movingSec,
        'runSec': runSec,
        'covered': covered,
        'sat': sat,
        'gapSec': gapSec,
        'gaps': gaps,
        'beats': beats,
        'fullBeats': fullBeats,
        'force': force,
        'longestGap': longestGap,
        'recoveries': recoveries,
        'revived': revived,
        'events': events,
      };

  static RecDiag? fromJsonString(String? s) {
    if (s == null || s.isEmpty) return null;
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      DateTime? d(Object? v) => v == null ? null : DateTime.tryParse('$v');
      final r = RecDiag()
        ..startedAt = d(j['startedAt'])
        ..sport = '${j['sport'] ?? ''}'
        ..precise = '${j['precise'] ?? '?'}'
        ..phone = '${j['phone'] ?? ''}'
        ..raw = (j['raw'] as num?)?.toInt() ?? 0
        ..accepted = (j['accepted'] as num?)?.toInt() ?? 0
        ..badAccuracy = (j['badAccuracy'] as num?)?.toInt() ?? 0
        ..jumps = (j['jumps'] as num?)?.toInt() ?? 0
        ..tooClose = (j['tooClose'] as num?)?.toInt() ?? 0
        ..moved = (j['moved'] as num?)?.toInt() ?? 0
        ..bridged = (j['bridged'] as num?)?.toDouble() ?? 0
        ..mocked = (j['mocked'] as num?)?.toInt() ?? 0
        ..old = (j['old'] as num?)?.toInt() ?? 0
        ..errors = (j['errors'] as num?)?.toInt() ?? 0
        ..restarts = (j['restarts'] as num?)?.toInt() ?? 0
        ..backgrounds = (j['backgrounds'] as num?)?.toInt() ?? 0
        ..bestAccuracy = (j['bestAccuracy'] as num?)?.toDouble()
        ..firstRaw = d(j['firstRaw'])
        ..firstFix = d(j['firstFix'])
        ..rescue = j['rescue'] == true
        ..distanceM = (j['distanceM'] as num?)?.toDouble() ?? 0
        ..movingSec = (j['movingSec'] as num?)?.toDouble() ?? 0
        ..runSec = (j['runSec'] as num?)?.toDouble() ?? 0
        ..covered = (j['covered'] as num?)?.toInt() ?? 0
        ..sat = (j['sat'] as num?)?.toInt() ?? 0
        ..gapSec = (j['gapSec'] as num?)?.toDouble() ?? 0
        ..gaps = (j['gaps'] as num?)?.toInt() ?? 0
        ..beats = (j['beats'] as num?)?.toInt() ?? 0
        ..fullBeats = (j['fullBeats'] as num?)?.toInt() ?? 0
        ..force = (j['force'] as num?)?.toInt() ?? 0
        ..longestGap = (j['longestGap'] as num?)?.toDouble() ?? 0
        ..recoveries = (j['recoveries'] as num?)?.toInt() ?? 0
        ..revived = (j['revived'] as num?)?.toInt() ?? 0;
      r.events.addAll(((j['events'] as List?) ?? const []).map((e) => '$e'));
      return r;
    } catch (_) {
      return null;
    }
  }
}
