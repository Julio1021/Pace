import 'black_box.dart';

/// Como o celular se saiu no teste da tela apagada.
enum DarkVerdict { perfect, weak, slow, gpsCut, revived, died, lit, unlocated, cancelled }

/// Resultado do teste: 10 minutos de gravação com a tela apagada, lidos da
/// caixa-preta (vale mesmo se o app tiver sido encerrado no meio).
class DarkResult {
  /// Muda quando o cálculo passa a dizer mais: um resultado antigo é refeito a
  /// partir do arquivo do teste, se ele ainda existir.
  static const current = 2;
  final int version;

  final DarkVerdict verdict;

  /// Posições que vieram do satélite, de quantas esperadas (uma por segundo), e as
  /// que só a fonte reserva (Wi-Fi e torres) deu.
  final int sat, other, expected;

  /// Cada fatia de 10 s, do começo ao fim (0 a 1): só do satélite e de tudo.
  final List<double> satSlices, slices;

  /// Vezes em que o gravador foi religado e segundos que ficou fora do ar.
  final int restarts, downSec;

  /// Segundos com o GPS desligado pelo celular, e o maior tempo seguido sem satélite.
  final int offSec, longestSec;

  /// Intervalo típico entre duas posições do satélite (ms; 0 sem elas).
  final int everyMs;

  /// Satélites em uso e à vista, e a força do sinal em dB-Hz (0 = não medida).
  final int used, seen, signal;

  /// O chip trabalhou em força total. Nulo: teste de antes de ela existir.
  final bool? full;

  /// Vezes em que o chip cochilou, degrau da insistência e segundos de processador dormindo.
  final int naps, force, sleptSec;

  /// Para o GPS não desligar, a tela ficou acesa, bem fraca.
  final bool pocket;

  /// A economia de bateria estava num modo que cala o GPS.
  final bool saver;

  /// Quando a gravação parou de vez.
  final DateTime? stoppedAt;

  const DarkResult({
    required this.verdict,
    required this.sat,
    required this.expected,
    this.other = 0,
    this.satSlices = const [],
    this.slices = const [],
    this.restarts = 0,
    this.downSec = 0,
    this.offSec = 0,
    this.longestSec = 0,
    this.everyMs = 0,
    this.used = 0,
    this.seen = 0,
    this.signal = 0,
    this.full,
    this.naps = 0,
    this.force = 0,
    this.sleptSec = 0,
    this.pocket = false,
    this.saver = false,
    this.stoppedAt,
    this.version = current,
  });

  static const slice = Duration(seconds: 10);

  /// Cobertura por fatia até [until] (o teste pode estar em andamento), de todas as
  /// fontes ou só do satélite.
  static List<double> slicesOf(Iterable<BoxLine> lines, {required DateTime from, required DateTime until, bool satOnly = false}) {
    final n = until.difference(from).inSeconds ~/ slice.inSeconds;
    if (n <= 0) return const [];
    final hit = List.filled(n, 0);
    final count = FixCount();
    for (final l in lines) {
      if (l is! BoxFix || l.at.isBefore(from) || (satOnly && l.backup) || !count.add(l)) continue;
      final i = l.at.difference(from).inSeconds ~/ slice.inSeconds;
      if (i < n) hit[i]++;
    }
    return [for (final h in hit) (h / slice.inSeconds).clamp(0.0, 1.0)];
  }

  static DarkResult of(List<BoxLine> lines, {required DateTime from, required DateTime to}) {
    final r = BoxReport.of(lines, from: from, to: to);
    final end = lines.whereType<BoxEvent>().where((e) => e.code == 'fim').lastOrNull?.at;
    final late = r.firstSat == null || r.firstSat! > const Duration(minutes: 3);
    final DarkVerdict v;
    if (end != null && to.difference(end) > const Duration(seconds: 15)) {
      v = DarkVerdict.cancelled;
    } else if (r.ended || r.down.inSeconds > r.total.inSeconds * 0.3) {
      v = DarkVerdict.died;
    } else if (r.restarts > 0 || r.down > Duration.zero) {
      v = DarkVerdict.revived;
    } else if (r.unlocated) {
      v = DarkVerdict.unlocated;
    } else if (r.off.inSeconds >= 20 && !(r.pocket && r.coverage >= 0.85)) {
      v = DarkVerdict.gpsCut;
    } else if (!late && r.coverage >= 0.85) {
      v = r.dark < 0.6 ? DarkVerdict.lit : DarkVerdict.perfect;
    } else {
      v = !late && r.slow ? DarkVerdict.slow : DarkVerdict.weak;
    }
    return DarkResult(
      verdict: v,
      sat: r.sat.clamp(0, r.expected),
      other: (r.covered - r.sat).clamp(0, r.expected),
      expected: r.expected,
      satSlices: slicesOf(lines, from: from, until: to, satOnly: true),
      slices: slicesOf(lines, from: from, until: to),
      restarts: r.restarts,
      downSec: r.down.inSeconds,
      offSec: r.off.inSeconds,
      longestSec: r.longest.inSeconds,
      everyMs: r.every?.inMilliseconds ?? 0,
      used: r.used,
      seen: r.seen,
      signal: r.signal,
      full: r.full,
      naps: r.naps,
      force: r.force,
      sleptSec: r.slept.inSeconds,
      pocket: r.pocket,
      saver: r.saver,
      stoppedAt: r.ended ? lines.lastOrNull?.at : null,
    );
  }

  Map<String, Object?> toJson() => {
        'ver': version,
        'v': verdict.name,
        'sat': sat,
        'other': other,
        'expected': expected,
        'satSlices': [for (final s in satSlices) (s * 10).round()],
        'slices': [for (final s in slices) (s * 10).round()],
        'restarts': restarts,
        'down': downSec,
        'off': offSec,
        'longest': longestSec,
        'every': everyMs,
        'used': used,
        'seen': seen,
        'signal': signal,
        'full': full,
        'naps': naps,
        'force': force,
        'slept': sleptSec,
        'pocket': pocket,
        'saver': saver,
        'stopped': stoppedAt?.millisecondsSinceEpoch,
      };

  static DarkResult? fromJson(Object? j) {
    if (j is! Map) return null;
    final v = DarkVerdict.values.asNameMap()[j['v']];
    if (v == null) return null;
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    List<double> bars(String k) => [for (final s in (j[k] as List? ?? const [])) (s as num) / 10];
    final stopped = (j['stopped'] as num?)?.toInt();
    // Os primeiros resultados não separavam as fontes.
    final old = j['ver'] == null;
    return DarkResult(
      version: old ? 1 : n('ver'),
      verdict: v,
      sat: old ? n('covered') : n('sat'),
      other: n('other'),
      expected: n('expected'),
      satSlices: bars(old ? 'slices' : 'satSlices'),
      slices: bars('slices'),
      restarts: n('restarts'),
      downSec: n('down'),
      offSec: n('off'),
      longestSec: n('longest'),
      everyMs: n('every'),
      used: n('used'),
      seen: n('seen'),
      signal: n('signal'),
      full: j['full'] as bool?,
      naps: n('naps'),
      force: n('force'),
      sleptSec: n('slept'),
      pocket: j['pocket'] == true,
      saver: j['saver'] == true,
      stoppedAt: stopped == null ? null : DateTime.fromMillisecondsSinceEpoch(stopped),
    );
  }

  /// O que foi medido, em pares de nome e valor, para mostrar e para enviar.
  List<(String, String)> get facts => [
        // Com meia dúzia de posições não há ritmo a mostrar.
        if (everyMs > 0 && sat >= 60) ('Ritmo do GPS', everyMs < 1300 ? 'uma posição por segundo' : 'uma a cada $everySec s'),
        if (seen > 0) ('Satélites em uso', '$used de $seen'),
        if (full case final f?) ('Força total', f ? 'o celular aceitou' : 'o celular não aceitou'),
      ];

  /// Intervalo típico em segundos: "5" ou "5,3".
  String get everySec => (everyMs / 1000).toStringAsFixed(1).replaceAll('.', ',').replaceAll(',0', '');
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

  /// Tudo o que ajuda a entender o resultado, em texto, para enviar.
  String report(List<BoxLine> lines, {String phone = ''}) {
    String two(int v) => v.toString().padLeft(2, '0');
    String hm(DateTime d) => '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
    final r = result, beats = lines.whereType<BoxBeat>().toList();
    return [
      'Teste da tela apagada (PACE)',
      '${two(from.day)}/${two(from.month)}/${from.year}, das ${hm(from)} às ${hm(to)}',
      if (phone.isNotEmpty) phone,
      if (r != null) ...[
        'Resultado: ${r.verdict.name}',
        'Satélite: ${r.sat} de ${r.expected} · Wi-Fi e torres: ${r.other}',
        for (final (k, v) in r.facts) '$k: $v',
        'Sinal: ${r.signal == 0 ? '?' : '${r.signal} dB-Hz'} · maior falha: ${r.longestSec} s · GPS desligado: ${r.offSec} s',
        'Cochilos do chip: ${r.naps} · insistência: ${r.force} · processador dormiu: ${r.sleptSec} s · modo bolso: ${r.pocket ? 'sim' : 'não'}',
        'Barras: ${[for (var i = 0; i < r.slices.length; i++) '${(r.satSlices[i] * 10).round()}/${(r.slices[i] * 10).round()}'].join(' ')}',
      ],
      if (beats.isNotEmpty) 'Bateria: de ${beats.first.battery}% a ${beats.last.battery}% · economia: ${beats.last.saver}',
      '',
      for (final e in lines.whereType<BoxEvent>().take(60)) '${hm(e.at)}  ${e.text}',
    ].join('\n');
  }
}
