import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pace/domain/black_box.dart';
import 'package:pace/domain/dark_test.dart';

final _t0 = DateTime(2026, 12, 28, 6);
int _ms(int sec) => _t0.add(Duration(seconds: sec)).millisecondsSinceEpoch;

String fix(int sec, {double lat = -22.8, double lon = -45.2}) =>
    'F,${_ms(sec)},${_ms(sec)},$lat,$lon,4.5,540.0,3.0,3.1,0.4,12.0,gps,0';

/// Batida: silêncio em segundos, satélites à vista (-1 = GPS desligado).
String beat(int sec, {int silent = 0, int seen = 14, bool screen = false, int saver = 0, bool located = true}) =>
    'B,${_ms(sec)},0,${silent * 1000},9,$seen,${screen ? 1 : 0},80,$saver,1,${located ? 1 : 0},0';

List<BoxLine> lines(Iterable<String> l) => [
      for (final s in l)
        if (BoxLine.parse(s) case final x?) x,
    ];

/// Dez minutos de teste: posição a cada segundo e batida a cada dez, menos nos
/// trechos [mute] (GPS calado) e [dead] (gravador fora do ar).
List<BoxLine> tenMinutes({
  (int, int)? mute,
  (int, int)? dead,
  int seen = 14,
  bool screen = false,
  int saver = 0,
  int from = 0,
  int until = 600,
}) {
  bool within((int, int)? r, int s) => r != null && s >= r.$1 && s < r.$2;
  final out = <String>['E,${_ms(0)},inicio,Gravador ligado'];
  for (var s = 1; s <= until; s++) {
    if (within(dead, s)) continue;
    if (dead != null && s == dead.$2) out.add('E,${_ms(s)},religado,Gravador religado (alarme de segurança)');
    if (s >= from && !within(mute, s)) out.add(fix(s));
    if (s % 10 == 0) out.add(beat(s, silent: within(mute, s) ? s - mute!.$1 : 0, seen: within(mute, s) ? seen : 14, screen: screen, saver: saver));
  }
  return lines(out);
}

DarkResult judge(List<BoxLine> l) => DarkResult.of(l, from: _t0, to: _t0.add(DarkTest.length));

void main() {
  group('linhas', () {
    test('posição, batida e acontecimento', () {
      final f = BoxLine.parse('F,1766912400000,1766912399000,-22.8000001,-45.2000002,4.5,,,3.12,,,gps,0')! as BoxFix;
      expect(f.at.millisecondsSinceEpoch, 1766912400000);
      expect(f.time.isUtc, isTrue);
      expect(f.lat, -22.8000001);
      expect(f.speed, 3.12);
      expect(f.alt, isNull);
      expect(f.mocked, isFalse);
      final b = BoxLine.parse('B,1766912400000,120,9000,0,-1,0,81,11,1,1,1')! as BoxBeat;
      expect(b.gpsOff, isTrue);
      expect(b.silent.inSeconds, 9);
      expect(saverCutsGps(b.saver - 10), isTrue);
      final e = BoxLine.parse('E,1766912400000,religado,Gravador religado (alarme, 70 s)')! as BoxEvent;
      expect(e.code, 'religado');
      expect(e.text, 'Gravador religado (alarme, 70 s)');
    });

    test('linha estragada não derruba a leitura', () {
      for (final s in ['', 'F', 'F,abc,1,2,3', 'F,1766912400000,1766912399000,95.0,-45.2,1,,,,,,gps,0', 'F,176691240', 'X,1766912400000,a,b', 'B,1766912400000,1']) {
        expect(BoxLine.parse(s), isNull, reason: s);
      }
    });
  });

  group('leitura aos poucos', () {
    late File file;
    setUp(() => file = File('${Directory.systemTemp.createTempSync('caixa').path}/t.log'));

    test('a linha que ainda está sendo escrita fica para depois', () async {
      final whole = '${fix(1)}\n${fix(2)}\n';
      file.writeAsStringSync('$whole${fix(3).substring(0, 20)}');
      final r = BoxReader(file.path);
      expect((await r.read()).length, 2);
      expect(r.offset, whole.length);
      expect(await r.read(), isEmpty);
      file.writeAsStringSync('${fix(3).substring(20)}\n', mode: FileMode.append);
      final last = await r.read();
      expect((last.single.line! as BoxFix).at, _t0.add(const Duration(seconds: 3)));
    });

    test('continua do ponto guardado e lê em blocos', () async {
      file.writeAsStringSync([for (var i = 1; i <= 500; i++) '${fix(i)}\n'].join());
      final a = BoxReader(file.path);
      final first = await a.read(max: 1000);
      final b = BoxReader(file.path, offset: first.last.end);
      final rest = await b.readAll();
      expect(first.length + rest.length, 500);
      expect(rest.first.at, _t0.add(Duration(seconds: first.length + 1)));
    });

    test('arquivo que ainda não existe é só vazio', () async {
      expect(await BoxReader('${file.path}.nada').read(), isEmpty);
    });
  });

  group('teste da tela apagada', () {
    test('tudo certo', () {
      final r = judge(tenMinutes());
      expect(r.verdict, DarkVerdict.perfect);
      expect(r.covered, 600);
      expect(r.expected, 600);
      expect(r.slices.length, 60);
      expect(r.slices.every((s) => s >= 0.9), isTrue);
    });

    test('primeira posição demorou um pouco: ainda passa', () {
      final r = judge(tenMinutes(from: 40));
      expect(r.verdict, DarkVerdict.perfect);
      expect(r.covered, 561);
      expect(r.slices.first, 0);
    });

    test('dentro de casa: o GPS procura e não acha', () {
      expect(judge(tenMinutes(mute: (30, 590), seen: 4)).verdict, DarkVerdict.weak);
      expect(judge(tenMinutes(from: 700)).verdict, DarkVerdict.weak);
    });

    test('Android desliga o GPS com a tela apagada', () {
      final r = judge(tenMinutes(mute: (60, 600), seen: -1, saver: 11));
      expect(r.verdict, DarkVerdict.gpsCut);
      expect(r.saver, isTrue);
      expect(r.offSec, greaterThan(480));
    });

    test('encerrado e religado', () {
      final r = judge(tenMinutes(dead: (200, 262)));
      expect(r.verdict, DarkVerdict.revived);
      expect(r.restarts, 1);
      expect(r.downSec, closeTo(62, 3));
    });

    test('encerrado e não voltou', () {
      final r = judge(tenMinutes(until: 300));
      expect(r.verdict, DarkVerdict.died);
      expect(r.stoppedAt, _t0.add(const Duration(seconds: 300)));
    });

    test('tela acesa não prova nada', () {
      expect(judge(tenMinutes(screen: true)).verdict, DarkVerdict.lit);
    });

    test('um treino começou no meio', () {
      final l = [...tenMinutes(until: 100), ...lines(['E,${_ms(101)},fim,Outra gravação começou'])];
      expect(judge(l).verdict, DarkVerdict.cancelled);
    });

    test('guarda e lê de volta', () {
      final r = judge(tenMinutes(dead: (200, 262)));
      final back = DarkResult.fromJson(r.toJson())!;
      expect(back.verdict, r.verdict);
      expect(back.covered, r.covered);
      expect(back.downSec, r.downSec);
      expect(back.slices.length, 60);
    });
  });
}
