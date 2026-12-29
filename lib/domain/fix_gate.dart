import 'dart:math' as math;

import 'calc.dart';
import 'models.dart';

/// Uma posição à espera de confirmação, com o relógio do treino de quando chegou.
class HeldFix {
  /// Hora do GPS (UTC) e hora em que o gravador a recebeu.
  final DateTime time, at;
  final double lat, lon, accuracy;
  final double? alt;

  /// Velocidade medida pelo satélite (m/s), se veio, e a que fica no ponto.
  final double? doppler;
  final double speed;

  /// Tempo em movimento e pausa automática naquele instante.
  final double mov;
  final bool paused;

  const HeldFix({
    required this.time,
    required this.at,
    required this.lat,
    required this.lon,
    required this.accuracy,
    this.alt,
    this.doppler,
    required this.speed,
    required this.mov,
    this.paused = false,
  });

  List<num?> toJson() => [
        time.millisecondsSinceEpoch,
        at.millisecondsSinceEpoch,
        lat,
        lon,
        accuracy,
        alt,
        doppler,
        speed,
        mov,
        paused ? 1 : 0,
      ];

  static HeldFix fromJson(List<Object?> j) {
    double? n(int i) => (j[i] as num?)?.toDouble();
    return HeldFix(
      time: DateTime.fromMillisecondsSinceEpoch((j[0] as num).toInt(), isUtc: true),
      at: DateTime.fromMillisecondsSinceEpoch((j[1] as num).toInt()),
      lat: n(2)!,
      lon: n(3)!,
      accuracy: n(4)!,
      alt: n(5),
      doppler: n(6),
      speed: n(7)!,
      mov: n(8)!,
      paused: j[9] == 1,
    );
  }
}

/// Onde a pessoa está quando o GPS muda de ideia.
///
/// O começo de um trecho espera três posições seguidas que batam entre si: a
/// primeira, às vezes, vem de outro lugar. No meio do treino, uma posição que
/// exigiria correr mais do que dá fica à espera. Se as seguintes voltam para o
/// caminho, era só um erro. Se ficam no lugar novo, o trecho recomeça dali: o salto
/// não vira distância, e os metros daqueles segundos vêm da velocidade medida pelo
/// satélite. Nada do que esperou se perde.
class FixGate {
  /// Posições seguidas que confirmam um começo de trecho e uma mudança de lugar.
  /// Com o sinal piorando, o mais provável é ser erro, e a mudança espera mais.
  static const atStart = 3, midway = 4, midwayWeak = 8;

  /// Depois de tantas posições sem voltar ao caminho nem se firmar, vale a última.
  static const patience = 8;

  /// Até quanto depois da largada uma mudança de lugar mostra que o começo é que
  /// estava errado.
  static const falseStart = Duration(seconds: 20);

  /// Posições à espera, todas do mesmo lugar.
  final held = <HeldFix>[];
  int _tries = 0;

  /// Metros que a velocidade diz que foram corridos e as posições ainda não
  /// mostraram: o GPS às vezes fica para trás e alcança de uma vez.
  double _owed = 0;

  /// Tempo em movimento na última posição boa.
  double? _seen;

  bool get waiting => held.isNotEmpty;

  static double _sec(DateTime a, DateTime b) => b.difference(a).inMilliseconds / 1000;

  /// Dá para ter ido de uma à outra? A folga é a imprecisão das duas.
  static bool _agree(HeldFix a, HeldFix b, double maxSpeed) =>
      Calc.haversine(a.lat, a.lon, b.lat, b.lon) <= maxSpeed * _sec(a.time, b.time) + (a.accuracy + b.accuracy) / 4;

  /// Longe demais do caminho até para a imprecisão que a própria posição informa.
  static bool tooFar(HeldFix f, TrackPoint last, double maxSpeed) =>
      Calc.haversine(last.lat, last.lon, f.lat, f.lon) > maxSpeed * _sec(last.time, f.time) + 2.5 * f.accuracy;

  /// Põe [f] à espera. Se ela não bate com as outras, elas saem: devolve quantas.
  int add(HeldFix f, {required double maxSpeed}) {
    _tries++;
    final out = held.isNotEmpty && !_agree(held.last, f, maxSpeed) ? drop() : 0;
    held.add(f);
    return out;
  }

  /// As que esperavam eram um erro. Devolve quantas saem.
  int drop() {
    final n = held.length;
    held.clear();
    return n;
  }

  /// O que esperava já basta? [from]: precisão do último ponto do caminho (nula no
  /// começo de um trecho).
  bool ready({double? from}) {
    if (held.isEmpty) return false;
    final acc = held.last.accuracy;
    final need = from == null ? atStart : (acc > 10 && acc > from * 1.5 ? midwayWeak : midway);
    if (held.length >= need || _tries >= patience) return true;
    // GPS lento, com uma posição a cada vários segundos: duas já contam.
    return held.length >= 2 && _sec(held.first.time, held.last.time) >= need * 2;
  }

  /// [f] continua no lugar novo, e não no caminho de antes? Ganha o lugar em que a
  /// velocidade exigida fica mais perto da de agora ([pace], se o satélite não disse).
  bool stays(HeldFix f, {required TrackPoint last, required double maxSpeed, double? pace}) {
    final h = held.last;
    if (!_agree(h, f, maxSpeed)) return false;
    final back = Calc.haversine(last.lat, last.lon, f.lat, f.lon) / _sec(last.time, f.time);
    if (!(back <= maxSpeed)) return true;
    final here = Calc.haversine(h.lat, h.lon, f.lat, f.lon) / _sec(h.time, f.time);
    final v = f.doppler ?? pace ?? here;
    return (here - v).abs() <= (back - v).abs();
  }

  /// Chegou uma posição boa, no caminho.
  void good(HeldFix f, {double? pace}) {
    _tries = 0;
    final s = _seen;
    if (s != null && f.mov > s) {
      final dt = f.mov - s;
      _owed = _owed * math.exp(-dt / 30) + (f.doppler ?? pace ?? 0) * dt;
    }
    _seen = f.mov;
  }

  /// [meters] entraram na distância. Num trecho novo ([fresh]) não há o que dever.
  void counted(double meters, {bool fresh = false}) => _owed = fresh ? 0 : (_owed - meters).clamp(0.0, 30.0);

  /// Metros corridos enquanto o GPS mudava de lugar, pela velocidade.
  double bridge({double? pace}) {
    final f = held.first;
    return _owed + (f.doppler ?? pace ?? 0) * math.max(0, f.mov - (_seen ?? f.mov));
  }

  /// O que esperava, para entrar no treino.
  List<HeldFix> take() {
    final out = List.of(held);
    held.clear();
    _tries = 0;
    return out;
  }

  void reset() {
    held.clear();
    _tries = 0;
    _owed = 0;
    _seen = null;
  }

  /// Guardado com o treino, para continuar igual depois de o app ser reaberto.
  Map<String, Object?> toJson() => {
        'held': [for (final f in held) f.toJson()],
        'tries': _tries,
        'owed': _owed,
        'seen': _seen,
      };

  void restore(Object? j) {
    reset();
    if (j is! Map) return;
    held.addAll([for (final f in (j['held'] as List?) ?? const []) HeldFix.fromJson((f as List).cast<Object?>())]);
    _tries = (j['tries'] as num?)?.toInt() ?? 0;
    _owed = (j['owed'] as num?)?.toDouble() ?? 0;
    _seen = (j['seen'] as num?)?.toDouble();
  }
}
