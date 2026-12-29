import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pace/domain/calc.dart';
import 'package:pace/domain/coach.dart';
import 'package:pace/domain/fix_gate.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/services/recorder.dart';

import 'fake_track.dart';

const _cfg = RunConfig(coachStyle: CoachStyle.off);

/// O pior afastamento entre o que foi gravado e o caminho feito.
double _worst(Iterable<TrackPoint> pts) => pts.fold(0, (m, p) => Stage.off(p) > m ? Stage.off(p) : m);

/// O GPS erra a largada e o meio do caminho; o treino não pode sentir.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(Stage, Recorder)> go([RunConfig cfg = _cfg]) async {
    final s = await Stage.open();
    final r = s.app();
    await r.start(cfg);
    return (s, r);
  }

  test('sem erro do GPS, nada muda: conta desde a primeira posição', () async {
    final (s, r) = await go();
    await s.pass(2, r);
    expect(r.points, isEmpty); // ainda conferindo
    await s.pass(1, r);
    expect(r.points, isNotEmpty);
    expect(r.points.first.mov, closeTo(1, 0.3));
    await s.pass(117, r);
    expect(r.distance, closeTo(119 * 3, 5));
    expect(r.diag.jumps, 0);
    expect(r.diag.moved, 0);
    expect(r.diag.raw, r.diag.accepted + r.diag.tooClose);
  });

  test('a primeira posição de outro lugar não entra no mapa nem atrasa a conta', () async {
    // A largada de 28/12: a primeira a mais de 70 m; as outras certas.
    final (s, r) = await go();
    s
      ..east = 95
      ..north = 60
      ..accuracy = 12;
    await s.pass(1, r);
    s
      ..east = 0
      ..north = 0
      ..accuracy = 4;
    await s.pass(119, r);
    expect(_worst(r.points), lessThan(3));
    expect(r.points.first.mov, closeTo(2, 0.3));
    expect(r.distance, closeTo(118 * 3, 5));
    expect(r.diag.jumps, 1);
    expect(r.diag.events.any((e) => e.contains('no começo: descartada')), isTrue);
    final id = await r.finish();
    expect(_worst(await s.db.getPoints(id!)), lessThan(3));
    expect((await s.db.getActivity(id))!.distanceM, closeTo(118 * 3, 5));
  });

  test('largada errada por 9 s: o começo errado sai do mapa, e o banco também', () async {
    final (s, r) = await go();
    s.east = 110;
    await s.pass(9, r);
    expect(r.points, isNotEmpty);
    s.east = 0;
    await s.pass(3, r);
    expect(_worst(r.points), greaterThan(100)); // ainda não dá para saber quem está certo
    await s.pass(228, r);
    expect(_worst(r.points), lessThan(3));
    expect(r.distance, closeTo(239 * 3, 8));
    expect(r.diag.moved, 1);
    final id = (await r.finish())!;
    final saved = await s.db.getPoints(id);
    expect(saved.length, r.points.length);
    expect(_worst(saved), lessThan(3));
    // Com distância já no primeiro ponto, a parcial conta desde o começo do treino.
    final split = Calc.splits(saved).single;
    expect(split.distM, closeTo(saved.last.dist, 0.01));
    expect(split.sec, closeTo(saved.last.mov, 0.01));
  });

  for (final jump in const [30.0, 60.0, 120.0]) {
    test('o GPS muda ${jump.round()} m de lugar e fica: o salto não vira distância', () async {
      final (s, r) = await go();
      await s.pass(150, r);
      s.east = jump;
      await s.pass(150, r);
      expect(r.distance, closeTo(299 * 3, 7));
      expect(r.diag.moved, 1);
      expect(r.diag.jumps, 0);
      expect(r.diag.bridged, lessThan(8));
      // E de volta.
      s.east = 0;
      await s.pass(150, r);
      expect(r.distance, closeTo(449 * 3, 12)); // a última posição pode ainda não ter entrado: 3 m
      expect(r.moving, closeTo(450, 1));
    });
  }

  test('sem a velocidade do satélite, os metros vêm do ritmo de agora', () async {
    final (s, r) = await go();
    s.doppler = false;
    await s.pass(150, r);
    s.east = 80;
    await s.pass(150, r);
    expect(r.distance, closeTo(299 * 3, 8));
    expect(r.points.every((p) => (p.speed ?? 0) < 9), isTrue);
  });

  test('posição solta e rajada curta: o caminho segue como se nada fosse', () async {
    final (s, r) = await go();
    final (calmS, calm) = await go();
    Future<void> both(int n) async {
      await s.pass(n, r);
      await calmS.pass(n, calm);
    }

    await both(100);
    s.east = -90;
    await both(1); // uma só
    s.east = 0;
    await both(60);
    s.north = 70;
    await both(3); // três seguidas
    s.north = 0;
    await both(100);
    expect(_worst(r.points), lessThan(3));
    expect(r.distance, closeTo(calm.distance, 1));
    expect(r.diag.jumps, 4);
    expect(r.diag.moved, 0);
  });

  test('com o sinal piorando, a posição longe espera mais antes de valer', () async {
    final (s, r) = await go();
    await s.pass(100, r);
    s
      ..east = 90
      ..accuracy = 15;
    await s.pass(6, r);
    s
      ..east = 0
      ..accuracy = 4;
    await s.pass(100, r);
    expect(_worst(r.points), lessThan(3));
    expect(r.distance, closeTo(205 * 3, 6));
    expect(r.diag.jumps, 6);
  });

  test('o GPS fica para trás e alcança de uma vez: a distância é a corrida', () async {
    final (s, r) = await go();
    await s.pass(100, r);
    for (var i = 1; i <= 10; i++) {
      s.north = -2.2 * i; // anda 0,8 m por segundo em vez de 3
      await s.pass(1, r);
    }
    s.north = 0;
    await s.pass(60, r);
    expect(r.distance, closeTo(169 * 3, 14));
  });

  test('GPS lento, uma posição a cada 5 s: nem a largada nem o salto custam metros', () async {
    final (s, r) = await go();
    s.every = 5;
    await s.pass(200, r);
    expect(r.distance, closeTo(195 * 3, 16));
    s.east = 150;
    await s.pass(200, r);
    expect(r.distance, closeTo(395 * 3, 22));
    expect(r.diag.moved, 1);
  });

  test('pedal: a mesma regra, com a velocidade da bicicleta', () async {
    final (s, r) = await go(const RunConfig(coachStyle: CoachStyle.off, sport: Sport.bike, type: 'Pedal livre'));
    s.speed = 8;
    await s.pass(120, r);
    s.east = 130;
    await s.pass(120, r);
    expect(r.distance, closeTo(239 * 8, 20));
    expect(r.diag.moved, 1);
  });

  test('pausar e retomar: a volta também espera confirmar, sem perder nada', () async {
    final (s, r) = await go();
    await s.pass(60, r);
    r.pause();
    await s.pass(30, r); // andou 90 m com o treino pausado
    r.resume();
    s.east = 80;
    await s.pass(1, r); // a primeira depois da pausa vem de outro lugar
    s.east = 0;
    await s.pass(60, r);
    expect(r.distance, closeTo((59 + 59) * 3, 7));
    expect(_worst(r.points), lessThan(3));
  });

  test('terminar logo depois de começar guarda o lugar', () async {
    final (s, r) = await go();
    await s.pass(2, r);
    expect(r.points, isEmpty);
    final id = await r.finish();
    expect(await s.db.getPoints(id!), isNotEmpty);
  });

  test('app encerrado no meio da dúvida: termina igual ao de quem nunca caiu', () async {
    // Cai em cada um dos segundos em que há posições à espera.
    for (var at = 1; at <= 5; at++) {
      final calm = await Stage.open(), rough = await Stage.open();
      final a = calm.app();
      var b = rough.app();
      await a.start(_cfg);
      await b.start(_cfg);
      Future<void> both(int n, {double east = 0, bool dead = false}) async {
        calm.east = rough.east = east;
        await calm.pass(n, a);
        await rough.pass(n, dead ? null : b);
      }

      Future<void> fall(int n, {double east = 0}) async {
        await both(n, east: east, dead: true);
        b = rough.reopen();
        await b.wake();
      }

      await both(1, east: 90);
      if (at <= 3) await both(at);
      await fall(4); // na largada
      await both(120);
      await both(at, east: 60);
      await fall(6, east: 60); // no salto
      await both(90, east: 60);
      await both(at);
      await fall(3); // na volta
      await both(90);
      expect(b.points.length, a.points.length, reason: 'queda no segundo $at');
      expect(b.distance, closeTo(a.distance, 0.01), reason: 'queda no segundo $at');
      expect(b.diag.jumps, a.diag.jumps);
      expect(b.diag.moved, a.diag.moved);
      expect(_worst(a.points.where((p) => p.dist < 300)), lessThan(3));
      expect(a.distance, closeTo((a.moving - 2) * 3, 12));
    }
  });

  test('o que está à espera é guardado e volta igual', () {
    final gate = FixGate();
    final t = DateTime.utc(2026, 12, 28, 21, 11, 3);
    HeldFix f(int i, {double? v = 2.7}) =>
        HeldFix(time: t.add(Duration(seconds: i)), at: t.add(Duration(seconds: i)).toLocal(), lat: -22.8 + i * 2.7 / 111195, lon: -45.2, accuracy: 4, doppler: v, speed: 2.7, mov: i.toDouble());
    gate
      ..good(f(0))
      ..good(f(1))
      ..counted(1.2)
      ..add(f(2, v: null), maxSpeed: 9)
      ..add(f(3), maxSpeed: 9);
    final back = FixGate()..restore(jsonDecode(jsonEncode(gate.toJson())));
    expect(jsonEncode(back.toJson()), jsonEncode(gate.toJson()));
    expect(back.held.first.time, f(2).time);
    expect(back.held.first.doppler, isNull);
    expect(back.bridge(pace: 3), closeTo(gate.bridge(pace: 3), 1e-9));
    expect(FixGate()..restore(null), isA<FixGate>().having((g) => g.waiting, 'à espera', isFalse));
  });

  test('duas leituras quase juntas não são um salto', () {
    final last = TrackPoint(time: DateTime.utc(2026), lat: -22.8, lon: -45.2);
    final v = GpsFilter.check(accuracy: 5, lat: -22.8 + 4 / 111195, lon: -45.2, time: DateTime.utc(2026).add(const Duration(milliseconds: 60)), lastAccepted: last);
    expect(v, GpsVerdict.tooClose);
  });
}
