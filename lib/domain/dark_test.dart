import 'black_box.dart';

/// Como o celular se saiu no teste da tela apagada.
enum DarkVerdict { perfect, weak, gpsCut, revived, died, lit, unlocated, cancelled }

/// Resultado do teste: 10 minutos de gravação com a tela apagada, lidos da
/// caixa-preta (vale mesmo se o app tiver sido encerrado no meio).
class DarkResult {
  final DarkVerdict verdict;

  /// Segundos em que chegou posição, de quantos esperados.
  final int covered, expected;

  /// Cobertura de cada fatia de 10 s, do começo ao fim (0 a 1).
  final List<double> slices;

  /// Vezes em que o gravador foi religado e segundos que ficou fora do ar.
  final int restarts, downSec;

  /// Segundos com o GPS desligado pelo Android.
  final int offSec;

  /// A economia de bateria estava num modo que cala o GPS.
  final bool saver;

  /// Quando a gravação parou de vez.
  final DateTime? stoppedAt;

  const DarkResult({
    required this.verdict,
    required this.covered,
    required this.expected,
    this.slices = const [],
    this.restarts = 0,
    this.downSec = 0,
    this.offSec = 0,
    this.saver = false,
    this.stoppedAt,
  });

  static const slice = Duration(seconds: 10);

  /// Cobertura por fatia até [until] (o teste pode estar em andamento).
  static List<double> slicesOf(Iterable<BoxLine> lines, {required DateTime from, required DateTime until}) {
    final n = until.difference(from).inSeconds ~/ slice.inSeconds;
    if (n <= 0) return const [];
    final hit = List.generate(n, (_) => <int>{});
    for (final l in lines) {
      if (l is! BoxFix || l.at.isBefore(from)) continue;
      final i = l.at.difference(from).inSeconds ~/ slice.inSeconds;
      if (i < n) hit[i].add(l.at.millisecondsSinceEpoch ~/ 1000);
    }
    return [for (final h in hit) (h.length / slice.inSeconds).clamp(0.0, 1.0)];
  }

  static DarkResult of(List<BoxLine> lines, {required DateTime from, required DateTime to}) {
    final r = BoxReport.of(lines, from: from, to: to);
    final end = lines.whereType<BoxEvent>().where((e) => e.code == 'fim').lastOrNull?.at;
    final late = r.firstFix == null || r.firstFix! > const Duration(minutes: 3);
    final DarkVerdict v;
    if (end != null && to.difference(end) > const Duration(seconds: 15)) {
      v = DarkVerdict.cancelled;
    } else if (r.ended || r.down.inSeconds > r.total.inSeconds * 0.3) {
      v = DarkVerdict.died;
    } else if (r.restarts > 0 || r.down > Duration.zero) {
      v = DarkVerdict.revived;
    } else if (r.unlocated) {
      v = DarkVerdict.unlocated;
    } else if (r.off.inSeconds >= 20) {
      v = DarkVerdict.gpsCut;
    } else if (late || r.coverage < 0.85) {
      v = DarkVerdict.weak;
    } else if (r.dark < 0.6) {
      v = DarkVerdict.lit;
    } else {
      v = DarkVerdict.perfect;
    }
    return DarkResult(
      verdict: v,
      covered: r.covered.clamp(0, r.expected),
      expected: r.expected,
      slices: slicesOf(lines, from: from, until: to),
      restarts: r.restarts,
      downSec: r.down.inSeconds,
      offSec: r.off.inSeconds,
      saver: r.saver,
      stoppedAt: r.ended ? lines.lastOrNull?.at : null,
    );
  }

  Map<String, Object?> toJson() => {
        'v': verdict.name,
        'covered': covered,
        'expected': expected,
        'slices': [for (final s in slices) (s * 10).round()],
        'restarts': restarts,
        'down': downSec,
        'off': offSec,
        'saver': saver,
        'stopped': stoppedAt?.millisecondsSinceEpoch,
      };

  static DarkResult? fromJson(Object? j) {
    if (j is! Map) return null;
    final v = DarkVerdict.values.asNameMap()[j['v']];
    if (v == null) return null;
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    final stopped = (j['stopped'] as num?)?.toInt();
    return DarkResult(
      verdict: v,
      covered: n('covered'),
      expected: n('expected'),
      slices: [for (final s in (j['slices'] as List? ?? const [])) (s as num) / 10],
      restarts: n('restarts'),
      downSec: n('down'),
      offSec: n('off'),
      saver: j['saver'] == true,
      stoppedAt: stopped == null ? null : DateTime.fromMillisecondsSinceEpoch(stopped),
    );
  }
}

/// Um teste, em andamento ou terminado.
class DarkTest {
  static const length = Duration(minutes: 10);

  final String session, path;
  final DateTime from, to;

  /// Nulo enquanto não terminou de ser avaliado.
  final DarkResult? result;

  const DarkTest({required this.session, required this.path, required this.from, required this.to, this.result});

  DarkTest withResult(DarkResult r) => DarkTest(session: session, path: path, from: from, to: to, result: r);

  Map<String, Object?> toJson() => {
        'session': session,
        'path': path,
        'from': from.millisecondsSinceEpoch,
        'to': to.millisecondsSinceEpoch,
        'result': result?.toJson(),
      };

  static DarkTest? fromJson(Object? j) {
    if (j is! Map) return null;
    final from = (j['from'] as num?)?.toInt(), to = (j['to'] as num?)?.toInt();
    if (from == null || to == null) return null;
    return DarkTest(
      session: '${j['session']}',
      path: '${j['path']}',
      from: DateTime.fromMillisecondsSinceEpoch(from),
      to: DateTime.fromMillisecondsSinceEpoch(to),
      result: DarkResult.fromJson(j['result']),
    );
  }
}
