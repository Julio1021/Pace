import 'models.dart';

/// "Fantasma": um adversário para correr contra — um treino anterior seu
/// (com o trajeto, para aparecer no mapa) ou um ritmo-alvo constante.
class Ghost {
  /// Texto curto para a tela ("Seu treino de 14/12" ou "Ritmo 5:00/km").
  final String label;

  /// Amostras do treino anterior: distância (m) e tempo em movimento (s), crescentes.
  final List<double> dist;
  final List<double> mov;
  final List<double> lat;
  final List<double> lon;

  /// Ritmo-alvo em s/km (quando não é um treino anterior).
  final double? paceSecPerKm;

  /// Id da corrida usada como fantasma (para salvar a escolha).
  final int? activityId;

  const Ghost._({
    required this.label,
    this.dist = const [],
    this.mov = const [],
    this.lat = const [],
    this.lon = const [],
    this.paceSecPerKm,
    this.activityId,
  });

  bool get isPace => paceSecPerKm != null;

  /// Distância total do fantasma (infinita no ritmo-alvo).
  double get totalDist => isPace ? double.infinity : (dist.isEmpty ? 0 : dist.last);
  double get totalSec => isPace ? double.infinity : (mov.isEmpty ? 0 : mov.last);

  factory Ghost.pace(double secPerKm) => Ghost._(label: 'Ritmo-alvo', paceSecPerKm: secPerKm);

  /// Monta o fantasma a partir dos pontos de um treino (amostra a cada ~20 m,
  /// ignorando trechos pausados). Nulo se o treino não tem trajeto útil.
  static Ghost? fromRun(Activity a, List<TrackPoint> pts, {String? label}) {
    final d = <double>[0], m = <double>[0], la = <double>[], lo = <double>[];
    TrackPoint? first, last;
    for (final p in pts) {
      if (p.paused) continue;
      last = p;
      if (first == null) {
        first = p;
        la.add(p.lat);
        lo.add(p.lon);
        d[0] = p.dist;
        m[0] = p.mov;
        continue;
      }
      if (p.dist - d.last >= 20 && p.mov > m.last) {
        d.add(p.dist);
        m.add(p.mov);
        la.add(p.lat);
        lo.add(p.lon);
      }
    }
    // Inclui o ponto final, para o fantasma terminar exatamente onde o treino terminou.
    if (last != null && !identical(last, first) && last.dist > d.last + 0.5 && last.mov > m.last) {
      d.add(last.dist);
      m.add(last.mov);
      la.add(last.lat);
      lo.add(last.lon);
    }
    if (first == null || d.length < 3 || d.last - d.first < 300) return null;
    // Começa do zero, mesmo que o primeiro ponto já tenha distância/tempo.
    final d0 = d.first, m0 = m.first;
    return Ghost._(
      label: label ?? 'Seu treino',
      dist: [for (final v in d) v - d0],
      mov: [for (final v in m) v - m0],
      lat: la,
      lon: lo,
      activityId: a.id,
    );
  }

  /// Tempo (s) que o fantasma levou para chegar à distância [meters].
  /// Nulo além do fim do treino anterior.
  double? timeAt(double meters) {
    final p = paceSecPerKm;
    if (p != null) return meters / 1000 * p;
    if (dist.isEmpty || meters > dist.last) return null;
    if (meters <= 0) return 0;
    var lo = 0, hi = dist.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (dist[mid] < meters) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final f = (meters - dist[lo]) / (dist[hi] - dist[lo]);
    return mov[lo] + (mov[hi] - mov[lo]) * f;
  }

  /// Distância do fantasma depois de [seconds] em movimento.
  double distAt(double seconds) {
    final p = paceSecPerKm;
    if (p != null) return seconds / p * 1000;
    if (mov.isEmpty) return 0;
    if (seconds >= mov.last) return dist.last;
    var lo = 0, hi = mov.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (mov[mid] < seconds) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final f = (seconds - mov[lo]) / (mov[hi] - mov[lo]);
    return dist[lo] + (dist[hi] - dist[lo]) * f;
  }

  /// Posição do fantasma no mapa depois de [seconds] (só para treino anterior).
  (double, double)? positionAt(double seconds) {
    if (isPace || lat.isEmpty) return null;
    if (seconds >= mov.last) return (lat.last, lon.last);
    var i = 0;
    while (i < mov.length - 1 && mov[i + 1] < seconds) {
      i++;
    }
    if (i >= mov.length - 1) return (lat.last, lon.last);
    final f = ((seconds - mov[i]) / (mov[i + 1] - mov[i])).clamp(0.0, 1.0);
    return (lat[i] + (lat[i + 1] - lat[i]) * f, lon[i] + (lon[i + 1] - lon[i]) * f);
  }

  /// Diferença em segundos na mesma distância: negativo = você está à frente.
  double? delta(double myMeters, double mySeconds) {
    final g = timeAt(myMeters);
    return g == null ? null : mySeconds - g;
  }
}
