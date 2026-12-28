import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Caixa-preta do treino: o arquivo em que o gravador do Android escreve, linha
/// por linha e na hora, tudo o que o GPS mandou (ver TrackService.kt).
///
/// O app só lê. Se ele fechar ou travar, a escrita continua, e ao voltar ele
/// retoma a leitura exatamente de onde parou.
sealed class BoxLine {
  /// Quando chegou, no relógio do celular.
  final DateTime at;
  const BoxLine(this.at);

  /// Nulo para linha estragada (o celular pode desligar no meio de uma escrita).
  static BoxLine? parse(String line) {
    final f = line.split(',');
    if (f.length < 3) return null;
    final w = int.tryParse(f[1]);
    if (w == null || w <= 0) return null;
    final at = DateTime.fromMillisecondsSinceEpoch(w);
    double? n(int i) {
      final v = double.tryParse(f[i]);
      return v != null && v.isFinite ? v : null;
    }

    switch (f[0]) {
      case 'F' when f.length >= 13:
        final t = int.tryParse(f[2]), lat = n(3), lon = n(4);
        if (t == null || lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) return null;
        return BoxFix(
          at,
          time: DateTime.fromMillisecondsSinceEpoch(t, isUtc: true),
          lat: lat,
          lon: lon,
          accuracy: n(5) ?? 0,
          alt: n(6),
          altAccuracy: n(7),
          speed: n(8),
          speedAccuracy: n(9),
          bearing: n(10),
          backup: f[11] == 'reserva',
          mocked: f[12] == '1',
        );
      case 'B' when f.length >= 12:
        int i(int k) => int.tryParse(f[k]) ?? 0;
        return BoxBeat(
          at,
          silent: Duration(milliseconds: i(3)),
          used: i(4),
          seen: i(5),
          screen: f[6] == '1',
          battery: i(7),
          saver: i(8),
          app: f[9] == '1',
          located: f[10] == '1',
        );
      case 'E' when f.length >= 4:
        return BoxEvent(at, f[2], f.sublist(3).join(','));
      default:
        return null;
    }
  }
}

/// Uma posição do GPS.
class BoxFix extends BoxLine {
  /// Hora do próprio GPS.
  final DateTime time;
  final double lat, lon;

  /// Metros; 0 quando o aparelho não informa.
  final double accuracy;
  final double? alt, altAccuracy, speed, speedAccuracy, bearing;

  /// Veio da fonte reserva, ligada quando o GPS se cala.
  final bool backup;
  final bool mocked;

  const BoxFix(
    super.at, {
    required this.time,
    required this.lat,
    required this.lon,
    this.accuracy = 0,
    this.alt,
    this.altAccuracy,
    this.speed,
    this.speedAccuracy,
    this.bearing,
    this.backup = false,
    this.mocked = false,
  });
}

/// Batida do gravador, a cada 10 s: prova de que ele está vivo e em que condições.
class BoxBeat extends BoxLine {
  /// Tempo desde a última posição.
  final Duration silent;

  /// Satélites usados e à vista; [seen] = -1 com o GPS desligado.
  final int used, seen;
  final bool screen;
  final int battery;

  /// 0 = economia de bateria desligada; 10 + modo de localização quando ligada.
  final int saver;

  /// O processo do app estava no ar.
  final bool app;
  final bool located;

  const BoxBeat(
    super.at, {
    this.silent = Duration.zero,
    this.used = 0,
    this.seen = 0,
    this.screen = false,
    this.battery = 0,
    this.saver = 0,
    this.app = true,
    this.located = true,
  });

  /// O GPS está desligado, não só sem sinal.
  bool get gpsOff => seen < 0;
}

/// Economia de bateria num modo que cala o GPS com a tela apagada (1, 2 e 4).
/// O modo 3, o mais comum, só vale para apps sem um serviço ativo.
bool saverCutsGps(int locationMode) => locationMode == 1 || locationMode == 2 || locationMode == 4;

/// Acontecimento: gravador ligado, religado, tela apagada, GPS mudo…
class BoxEvent extends BoxLine {
  final String code, text;
  const BoxEvent(super.at, this.code, this.text);
}

/// Lê a caixa-preta aos poucos, sempre a partir de [offset].
class BoxReader {
  final File file;

  /// Bytes já lidos (sempre no fim de uma linha inteira).
  int offset;
  BoxReader(String path, {this.offset = 0}) : file = File(path);

  /// Próximas linhas inteiras, cada uma com a posição em que termina no arquivo.
  /// A que ainda está sendo escrita fica para a próxima leitura.
  Future<List<({BoxLine? line, int end})>> read({int max = 1 << 17}) async {
    final Uint8List bytes;
    try {
      final f = await file.open();
      try {
        final len = await f.length();
        if (len <= offset) return const [];
        await f.setPosition(offset);
        bytes = await f.read(len - offset < max ? len - offset : max);
      } finally {
        await f.close();
      }
    } on FileSystemException {
      return const [];
    }
    final out = <({BoxLine? line, int end})>[];
    var from = 0;
    for (var i = 0; i < bytes.length; i++) {
      if (bytes[i] != 10) continue;
      final text = utf8.decode(Uint8List.sublistView(bytes, from, i), allowMalformed: true);
      from = i + 1;
      out.add((line: BoxLine.parse(text), end: offset + from));
    }
    // Lixo sem fim de linha maior que um bloco inteiro: pula, senão a leitura travaria aqui.
    if (out.isEmpty && bytes.length >= max) out.add((line: null, end: offset + bytes.length));
    if (out.isNotEmpty) offset = out.last.end;
    return out;
  }

  /// Todas as linhas boas até o fim do arquivo.
  Future<List<BoxLine>> readAll() async {
    final all = <BoxLine>[];
    while (true) {
      final part = await read();
      if (part.isEmpty) return all;
      all.addAll([
        for (final e in part)
          if (e.line case final l?) l,
      ]);
    }
  }
}

/// Conta posições a uma por segundo. Com o GPS e a fonte reserva ligados juntos
/// elas chegam em dobro; as que vêm quase coladas valem uma só.
class FixCount {
  static const _apart = Duration(milliseconds: 500);
  DateTime? _last;
  int total = 0;

  bool add(DateTime at) {
    final l = _last;
    if (l != null && at.difference(l) < _apart) return false;
    _last = at;
    total++;
    return true;
  }
}

/// O que um trecho da caixa-preta mostra: quanto chegou e por que faltou.
class BoxReport {
  final Duration total;

  /// Posições que chegaram, sem contar as quase juntas (ver [FixCount]).
  final int covered;

  /// Demora até a primeira posição (nulo se não chegou nenhuma).
  final Duration? firstFix;

  /// Maior tempo sem posição depois da primeira.
  final Duration longest;

  /// Vezes em que o gravador precisou ser religado e o tempo que ficou fora do ar.
  final int restarts;
  final Duration down;

  /// Terminou fora do ar, sem voltar.
  final bool ended;

  /// Vezes em que o Android encerrou o app (a gravação seguiu).
  final int appDowns;

  /// Parte do tempo com a tela apagada (0 a 1).
  final double dark;

  /// Tempo mudo com o GPS desligado pelo Android e só procurando sinal.
  final Duration off, weak;

  /// A economia de bateria estava num modo que cala o GPS.
  final bool saver;

  /// A localização do celular foi desligada no meio.
  final bool unlocated;

  const BoxReport({
    required this.total,
    required this.covered,
    required this.firstFix,
    required this.longest,
    required this.restarts,
    required this.down,
    required this.ended,
    required this.appDowns,
    required this.dark,
    required this.off,
    required this.weak,
    required this.saver,
    required this.unlocated,
  });

  /// O GPS manda uma posição por segundo.
  int get expected => total.inSeconds;

  /// Parte do esperado que chegou, contando desde a primeira posição.
  double get coverage {
    final f = firstFix;
    if (f == null) return 0;
    final want = (total - f).inSeconds;
    return want <= 0 ? 0 : (covered / want).clamp(0.0, 1.0);
  }

  /// Mais que isto sem linha nenhuma (as batidas vêm a cada 10 s) = fora do ar.
  static const _deaf = Duration(seconds: 25);

  static BoxReport of(Iterable<BoxLine> lines, {required DateTime from, required DateTime to}) {
    var last = from, lastFix = from;
    DateTime? first;
    var longest = Duration.zero, down = Duration.zero, off = Duration.zero, weak = Duration.zero;
    var restarts = 0, appDowns = 0, beats = 0, darkBeats = 0;
    var saver = false, unlocated = false;
    final count = FixCount();
    void silence(DateTime at) {
      final gap = at.difference(last);
      if (gap > _deaf) down += gap;
    }

    for (final l in lines) {
      if (l.at.isBefore(from) || l.at.isAfter(to)) continue;
      silence(l.at);
      last = l.at;
      switch (l) {
        case BoxFix():
          first ??= l.at;
          final gap = l.at.difference(lastFix);
          if (!identical(first, l.at) && gap > longest) longest = gap;
          lastFix = l.at;
          count.add(l.at);
        case BoxBeat():
          beats++;
          if (!l.screen) darkBeats++;
          if (l.silent.inSeconds >= 10) {
            if (l.gpsOff) {
              off += const Duration(seconds: 10);
            } else {
              weak += const Duration(seconds: 10);
            }
          }
          if (l.saver >= 10 && saverCutsGps(l.saver - 10)) saver = true;
          if (!l.located) unlocated = true;
        case BoxEvent(:final code):
          if (code == 'religado') restarts++;
          if (code == 'app_caiu') appDowns++;
      }
    }
    final ended = to.difference(last) > _deaf;
    silence(to);
    if (first != null && to.difference(lastFix) > longest) longest = to.difference(lastFix);
    return BoxReport(
      total: to.difference(from),
      covered: count.total,
      firstFix: first?.difference(from),
      longest: longest,
      restarts: restarts,
      down: down,
      ended: ended,
      appDowns: appDowns,
      dark: beats == 0 ? 0 : darkBeats / beats,
      off: off,
      weak: weak,
      saver: saver,
      unlocated: unlocated,
    );
  }
}
