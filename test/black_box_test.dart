import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pace/domain/black_box.dart';
import 'package:pace/domain/dark_test.dart';
import 'package:pace/state/dark_controller.dart';
import 'package:pace/ui/screens/dark_screen.dart';

import 'helpers.dart';

final _t0 = DateTime(2026, 12, 28, 6);
int _ms(int sec) => _t0.add(Duration(seconds: sec)).millisecondsSinceEpoch;

/// Posição medida em [sec] e entregue em [came] (se não vier, na mesma hora).
String fix(num sec, {num? came, double acc = 4.5, String from = 'gps'}) {
  final t = _t0.millisecondsSinceEpoch + (sec * 1000).round();
  return 'F,${came == null ? t : _t0.millisecondsSinceEpoch + (came * 1000).round()},$t,-22.8,-45.2,$acc,540.0,3.0,3.1,0.4,12.0,$from,0';
}

/// Batida: silêncio em segundos, satélites à vista (-1 = GPS desligado). [now] é
/// o que ela diz desde a força total: sinal, medidas, cochilos, degrau, sono e bolso.
String beat(int sec, {int silent = 0, int seen = 14, int used = 9, bool screen = false, int saver = 0, bool located = true, String? now}) =>
    'B,${_ms(sec)},0,${silent * 1000},$used,$seen,${screen ? 1 : 0},80,$saver,1,${located ? 1 : 0},0${now == null ? '' : ',$now'}';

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
      expect(r.sat, 600);
      expect(r.other, 0);
      expect(r.expected, 600);
      expect(r.slices.length, 60);
      expect(r.slices.every((s) => s >= 0.9), isTrue);
    });

    test('primeira posição demorou um pouco: ainda passa', () {
      final r = judge(tenMinutes(from: 40));
      expect(r.verdict, DarkVerdict.perfect);
      expect(r.sat, 561);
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
      expect(back.sat, r.sat);
      expect(back.downSec, r.downSec);
      expect(back.slices.length, 60);
      expect(back.satSlices, back.slices);
      expect(back.version, DarkResult.current);
    });
  });

  group('de onde veio e por que faltou', () {
    /// Dez minutos em que cada segundo escreve as linhas que [of] mandar.
    DarkResult ten(Iterable<String> Function(int s) of) => judge(lines([for (var s = 0; s <= 600; s++) ...of(s)]));

    test('dentro de casa, só o Wi-Fi responde', () {
      // O teste de 28/12: o GPS procurando, e a reserva com uma posição a cada 5,3 s.
      final r = ten((s) => [
            if (s >= 10 && (s * 10) % 53 < 10) fix(s, from: 'reserva', acc: 18),
            if (s > 0 && s % 10 == 0) beat(s, seen: 6, used: 0, screen: s <= 20),
          ]);
      expect(r.verdict, DarkVerdict.weak);
      expect(r.sat, 0);
      expect(r.other, greaterThan(100));
      expect(r.satSlices.every((v) => v == 0), isTrue);
      expect(r.slices[20], greaterThan(0));
      expect(r.full, isNull);
      expect(darkText(r).$2, allOf(contains('Wi-Fi'), contains('ar livre')));
    });

    test('com céu aberto, uma posição a cada 5 s é o celular', () {
      List<String> at(int s, String? now) => [
            if (s % 5 == 0 && s > 0) fix(s, acc: 5),
            if (s % 10 == 0 && s > 0) beat(s, used: 14, seen: 31, now: now),
          ];
      final old = ten((s) => at(s, null));
      expect(old.verdict, DarkVerdict.slow);
      expect(old.everySec, '5');
      expect(old.used, 14);
      expect(darkText(old).$2, contains('antes da força total'));
      final now = ten((s) => at(s, '38,10,0,3,0,0'));
      expect(now.full, isTrue);
      expect(now.force, 3);
      expect(now.signal, 38);
      expect(darkText(now).$2, contains('insistiu'));
    });

    test('GPS desligado não se esconde atrás do Wi-Fi', () {
      final r = ten((s) => [
            if (s > 8 && s < 20) fix(s),
            if (s >= 28 && s % 5 == 0) fix(s, from: 'reserva', acc: 22),
            if (s % 10 == 0 && s > 0) beat(s, seen: s < 20 ? 14 : -1, used: s < 20 ? 9 : 0),
          ]);
      expect(r.verdict, DarkVerdict.gpsCut);
      expect(r.offSec, greaterThan(500));
      expect(darkText(r).$2, contains('só o Wi-Fi'));
    });

    test('modo bolso: a tela acesa de propósito não reprova', () {
      final r = ten((s) => [
            if (s > 5 && !(s > 30 && s < 64)) fix(s),
            if (s % 10 == 0 && s > 0) beat(s, seen: s > 30 && s < 64 ? -1 : 14, screen: s >= 60, now: '38,10,0,0,0,${s >= 60 ? 1 : 0}'),
          ]);
      expect(r.verdict, DarkVerdict.perfect);
      expect(r.pocket, isTrue);
      expect(darkText(r).$1, contains('tela acesa'));
    });

    test('celular que cochila e entrega cinco de uma vez não perdeu nenhuma', () {
      final r = ten((s) => [
            if (s > 0 && s % 5 == 0)
              for (var i = 4; i >= 0; i--) fix(s - i, came: s),
            if (s > 0 && s % 10 == 0) beat(s, now: '38,10,0,0,${s * 800},0'),
          ]);
      expect(r.verdict, DarkVerdict.perfect);
      expect(r.sat, 600);
      expect(r.sleptSec, 480);
    });

    test('GPS e reserva juntos valem uma por segundo', () {
      final n = FixCount();
      for (final l in lines([
        for (var s = 1; s <= 60; s++) ...[fix(s), fix(s + 0.2, from: 'reserva')],
      ])) {
        n.add(l as BoxFix);
      }
      expect(n.total, 60);
    });

    test('batida com tudo', () {
      final b = BoxLine.parse(beat(10, now: '37,10,2,1,4500,1'))! as BoxBeat;
      expect((b.signal, b.raws, b.naps, b.force, b.slept.inMilliseconds, b.pocket), (37, 10, 2, 1, 4500, true));
      final old = BoxLine.parse(beat(10))! as BoxBeat;
      expect((old.raws, old.pocket), (null, false));
    });

    test('resultado antigo é refeito a partir do arquivo', () async {
      final db = await openTestDb();
      final file = File('${Directory.systemTemp.createTempSync('teste').path}/teste-1.log');
      file.writeAsStringSync([
        for (var s = 1; s <= 600; s++) ...[
          if (s >= 10 && s % 5 == 0) '${fix(s, from: 'reserva', acc: 18)}\n',
          if (s % 10 == 0) '${beat(s, seen: 6, used: 0)}\n',
        ],
      ].join());
      Map<String, Object?> saved(String path) => {
            'session': 'teste-1',
            'path': path,
            'from': _ms(0),
            'to': _ms(600),
            'result': {'v': 'weak', 'covered': 119, 'expected': 600, 'slices': List.filled(60, 2)},
          };
      await db.setKv(DarkController.key, jsonEncode(saved(file.path)));
      final c = DarkController(db);
      await c.load();
      expect(c.test!.result!.version, DarkResult.current);
      expect(c.test!.result!.other, 119);
      expect(c.test!.result!.sat, 0);
      expect(await c.report('Celular de teste'), allOf(contains('Wi-Fi e torres: 119'), contains('Celular de teste')));

      // Sem o arquivo, fica o que havia.
      await db.setKv(DarkController.key, jsonEncode(saved('/nada')));
      final d = DarkController(db);
      await d.load();
      expect(d.test!.result!.version, 1);
      expect(d.test!.result!.sat, 119);
      expect(darkText(d.test!.result!).$2, contains('Refaça'));
    });
  });
}
