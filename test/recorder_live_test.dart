import 'package:flutter_test/flutter_test.dart';
import 'package:pace/domain/coach.dart';
import 'package:pace/domain/ghost.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/services/recorder.dart';

import 'fake_track.dart';

const _cfg = RunConfig(coachStyle: CoachStyle.off, autoLapM: 500);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('app encerrado várias vezes: o treino termina igual ao de quem nunca caiu', () async {
    final calm = await Stage.open(), rough = await Stage.open();
    final a = calm.app();
    var b = rough.app();
    await a.start(_cfg);
    await b.start(_cfg);
    Future<void> both(int s, {bool dead = false}) async {
      await calm.pass(s, a);
      await rough.pass(s, dead ? null : b);
    }

    Future<void> fall(int away) async {
      await both(away, dead: true);
      b = rough.reopen();
      await b.wake();
      expect(b.state, RecState.running);
      expect(b.woke, isTrue);
    }

    await both(130);
    await fall(3);
    await both(241);
    calm.speed = rough.speed = 0; // parou no semáforo: pausa automática
    await both(25);
    expect(b.autoPaused, isTrue);
    await fall(20);
    expect(b.autoPaused, isTrue);
    calm.speed = rough.speed = 3.2;
    await both(300);
    await fall(250);
    await both(100);

    expect(b.points.length, a.points.length);
    expect(b.distance, closeTo(a.distance, 0.01));
    expect(b.moving, closeTo(a.moving, 0.3));
    expect([for (final s in b.splits) s.sec.round()], [for (final s in a.splits) s.sec.round()]);
    expect(b.laps.length, a.laps.length);
    expect(b.diag.recoveries, 3);
    expect(b.diag.runSec, closeTo(a.diag.runSec, 0.3));
    expect(b.diag.covered, a.diag.covered);
    expect(b.diag.coverage, greaterThan(0.98));

    final idA = await a.finish(), idB = await b.finish();
    final ra = (await calm.db.getActivity(idA!))!, rb = (await rough.db.getActivity(idB!))!;
    expect(rb.distanceM, closeTo(ra.distanceM, 0.01));
    expect(rb.movingSec, ra.movingSec);
    expect(rb.status, ActivityStatus.done);
    expect(rb.lapCount, ra.lapCount);
    expect(await rough.db.getKv(Recorder.liveKey), isNull);
    expect(rough.track.running, isFalse);
  });

  test('enquanto esteve fora, fala só o último km e a meta uma vez', () async {
    final s = await Stage.open();
    var r = s.app();
    await r.start(const RunConfig(coachStyle: CoachStyle.off, goalType: GoalType.distance, goalValue: 1500));
    await s.pass(60, r);
    s.said.clear();
    await s.pass(700); // passou de 1, 2 km e da meta com o app fora
    r = s.reopen();
    await r.wake();
    await s.pass(3, r);
    expect(r.splits.length, 2);
    expect(s.said.where((t) => t.contains('quilômetro.') || t.contains('quilômetros.')), hasLength(1));
    expect(s.said.any((t) => t.startsWith('2 quilômetros.')), isTrue);
    expect(s.said.where((t) => t.startsWith('Meta atingida!')), hasLength(1));
    // Só o app caiu: não há por que assustar com "retomada".
    expect(s.said.any((t) => t.contains('retomada')), isFalse);
    expect(r.config.goalValue, 1500);
  });

  test('tudo caiu por 70 s: volta sozinho, conta o tempo e avisa', () async {
    final s = await Stage.open();
    var r = s.app();
    await r.start(_cfg);
    await s.pass(200, r);
    final d0 = r.distance, m0 = r.moving;
    s.track.running = false;
    await s.pass(70);
    s.track.running = true;
    s.event('religado', 'Gravador religado (alarme de segurança)');
    await s.pass(2);
    r = s.reopen();
    s.said.clear();
    await r.wake();
    await s.pass(30, r);
    expect(r.moving - m0, closeTo(102, 2));
    expect(r.distance - d0, closeTo(306, 12));
    expect(s.said, contains('Corrida retomada.'));
    expect(r.diag.revived, 1);
  });

  test('celular desligado por 5 min: o trecho sem gravação fica de fora', () async {
    final s = await Stage.open();
    var r = s.app();
    await r.start(_cfg);
    await s.pass(200, r);
    final d0 = r.distance, m0 = r.moving;
    s.track.running = false;
    await s.pass(300);
    s.track.running = true;
    s.event('religado', 'Gravador religado (o celular reiniciou)');
    await s.pass(5);
    r = s.reopen();
    await r.wake();
    expect(r.state, RecState.running);
    await s.pass(60, r);
    expect(r.moving - m0, closeTo(65, 3));
    expect(r.distance - d0, closeTo(192, 15));
  });

  test('fora por meia hora: não volta a gravar do nada, mas nada se perde', () async {
    final s = await Stage.open();
    var r = s.app();
    await r.start(_cfg);
    await s.pass(100, r);
    await s.pass(200); // o app caiu; o gravador seguiu mais um pouco
    s.track.running = false;
    await s.pass(1800);
    r = s.reopen();
    await r.wake();
    expect(r.state, RecState.idle);
    expect(s.track.on, isFalse);
    final a = await s.openRun();
    final pts = await s.db.getPoints(a.id!);
    expect(pts.last.dist, closeTo(890, 15));

    // Retomar: a meia hora parada não entra na conta.
    await r.resumeInterrupted(a);
    expect(r.state, RecState.running);
    expect(r.config.autoLapM, 500);
    s.track.running = true;
    await s.pass(60, r);
    expect(r.distance, closeTo(890 + 175, 20));
    expect(r.moving, closeTo(360, 4));
    await r.discard();
    expect(s.track.running, isFalse);
  });

  test('salvar como está e descartar desligam o GPS', () async {
    for (final save in [true, false]) {
      final s = await Stage.open();
      var r = s.app();
      await r.start(_cfg);
      await s.pass(400, r);
      s.track.running = false;
      await s.pass(900);
      r = s.reopen();
      await r.wake();
      s.track.on = s.track.running = true; // o Android religou o serviço por conta própria
      final a = await s.openRun();
      if (save) {
        await r.saveInterrupted(a);
        final done = (await s.db.getActivity(a.id!))!;
        expect(done.status, ActivityStatus.done);
        expect(done.distanceM, closeTo(1190, 15));
        expect(done.lapCount, 2);
      } else {
        await r.discardInterrupted(a);
        expect(await s.db.getActivity(a.id!), isNull);
      }
      expect(s.track.running, isFalse);
      expect(await s.db.getKv(Recorder.liveKey), isNull);
    }
  });

  test('pausado continua pausado', () async {
    final s = await Stage.open();
    var r = s.app();
    await r.start(_cfg);
    await s.pass(100, r);
    r.pause();
    await s.pass(5, r);
    final d = r.distance, m = r.moving;
    await s.pass(120);
    r = s.reopen();
    await r.wake();
    expect(r.state, RecState.paused);
    expect(r.distance, d);
    expect(r.moving, closeTo(m, 0.01));
    r.resume();
    await s.pass(30, r);
    expect(r.moving, closeTo(m + 30, 1.5));
    // O que andou pausado não entra.
    expect(r.distance, closeTo(d + 85, 12));
  });

  test('o fantasma e a configuração voltam iguais', () async {
    final s = await Stage.open();
    var r = s.app();
    await r.start(RunConfig(ghost: Ghost.pace(330), voice: false, voiceEveryKm: 2, type: 'Longão', coachStyle: CoachStyle.gentle));
    await s.pass(300, r);
    final delta = r.ghostDelta;
    r = s.reopen();
    await r.wake();
    expect(r.ghost!.paceSecPerKm, 330);
    expect(r.ghostDelta, delta);
    expect(r.config.voice, isFalse);
    expect(r.config.voiceEveryKm, 2);
    expect(r.config.type, 'Longão');
    expect(r.config.coachStyle, CoachStyle.gentle);
  });

  test('gravador fora do ar: o app chama de volta', () async {
    final s = await Stage.open();
    final r = s.app();
    await r.start(_cfg);
    await s.pass(60, r);
    s.track.running = false;
    await s.pass(14, r);
    expect(s.track.kicks, 0);
    await s.pass(30, r);
    expect(s.track.kicks, inInclusiveRange(2, 4));
  });

  test('GPS mudo: avisa uma vez, conta o tempo e avisa quando volta', () async {
    final s = await Stage.open();
    final r = s.app();
    await r.start(_cfg);
    await s.pass(60, r);
    s.said.clear();
    s.gps = false;
    await s.pass(40, r);
    expect(s.said, isEmpty);
    await s.pass(80, r);
    expect(s.said, ['Sem sinal do GPS. O tempo continua contando.']);
    expect(s.track.buzzes, 1);
    expect(s.track.kicks, 0); // quem insiste no GPS é o gravador
    expect(r.moving, closeTo(180, 2));
    expect(r.currentPace, isNull); // "agora" não pode ser um ritmo de dois minutos atrás
    s.gps = true;
    await s.pass(5, r);
    expect(s.said.last, 'GPS de volta.');
    expect(r.distance, closeTo(185 * 3, 20));
  });

  test('abrir o app com o GPS mudo chama o gravador de novo', () async {
    final s = await Stage.open();
    final r = s.app();
    await r.start(_cfg);
    await s.pass(60, r);
    r.onForeground();
    expect(s.track.starts, 1); // com o GPS chegando, não mexe em nada
    s.gps = false;
    await s.pass(30, r);
    r.onForeground();
    expect(s.track.starts, 2);
  });

  test('fonte reserva imprecisa não inventa distância', () async {
    final s = await Stage.open();
    final r = s.app();
    await r.start(_cfg);
    await s.pass(60, r);
    final d = r.distance;
    s.gps = false;
    for (var i = 0; i < 15; i++) {
      // Wi-Fi: 26 m de precisão, pulando de um lado para o outro da rua.
      final ms = s.now.millisecondsSinceEpoch;
      s.track.write(s.now, 'F,$ms,$ms,${-22.8 + (s.x + (i.isEven ? 25 : -25)) / 111195},-45.2,26.0,,,,,,reserva,0');
      await s.pass(1, r);
    }
    expect(r.distance, d);
    expect(r.diag.badAccuracy, 15);
  });

  test('economia de bateria cortando o GPS: diz a causa', () async {
    final s = await Stage.open();
    final r = s.app();
    await r.start(_cfg);
    await s.pass(60, r);
    s.said.clear();
    s.saver = 11;
    s.gps = false;
    await s.pass(35, r);
    expect(s.said, ['A economia de bateria está desligando o GPS.']);
    expect(r.gpsWarning, contains('economia de bateria'));
  });

  test('posição ruim do Wi-Fi não esconde que o GPS foi cortado', () async {
    final s = await Stage.open();
    final r = s.app();
    await r.start(_cfg);
    await s.pass(60, r);
    s.said.clear();
    s.saver = 11;
    s.gps = false;
    for (var i = 0; i < 8; i++) {
      // Torre de celular: chega sempre, mas com 800 m de erro.
      final ms = s.now.millisecondsSinceEpoch;
      s.track.write(s.now, 'F,$ms,$ms,-22.81,-45.21,800.0,,,,,,reserva,0');
      await s.pass(5, r);
    }
    expect(s.said, ['A economia de bateria está desligando o GPS.']);
    expect(r.gpsSilentSec, greaterThanOrEqualTo(38));
    expect(r.gpsWarning, contains('economia de bateria'));
    s.gps = true;
    await s.pass(3, r);
    expect(s.said.last, 'GPS de volta.');
  });

  test('modo bolso: diz por que a tela ficou acesa', () async {
    final s = await Stage.open();
    final r = s.app();
    await r.start(_cfg);
    await s.pass(30, r);
    s.said.clear();
    s.event('corta', 'O celular desliga o GPS com a tela apagada: ela fica acesa, bem fraca');
    await s.pass(5, r);
    expect(s.said, ['O celular desligou o GPS com a tela apagada. Deixei a tela acesa, bem fraca.']);
    expect(r.litForGps, isTrue);
    await r.finish();
    r.clear();
    expect(r.litForGps, isFalse);
  });

  test('localização desligada: avisa na hora', () async {
    final s = await Stage.open();
    final r = s.app();
    await r.start(_cfg);
    await s.pass(60, r);
    s.said.clear();
    s.gps = false;
    s.located = false;
    s.event('localizacao', 'Localização do celular desligada');
    await s.pass(60, r);
    expect(s.said, ['A localização do celular foi desligada. Ligue de novo para continuar gravando.']);
    expect(r.locationOff, isTrue);
    expect(r.gpsWarning, 'A localização do celular está desligada');
  });

  test('sem treino guardado, um gravador esquecido é desligado', () async {
    final s = await Stage.open();
    s.track
      ..on = true
      ..running = true
      ..session = 'treino-99-1';
    s.track.write(s.now, 'E,${s.now.millisecondsSinceEpoch},inicio,Gravador ligado');
    final r = s.app();
    await r.wake();
    expect(r.state, RecState.idle);
    expect(s.track.stops, 1);
  });

  test('terminar sem GPS vale o tempo que estava na tela', () async {
    final s = await Stage.open();
    final r = s.app();
    await r.start(_cfg);
    await s.pass(120, r);
    s.gps = false;
    await s.pass(60, r);
    final id = await r.finish();
    expect((await s.db.getActivity(id!))!.movingSec, closeTo(180, 2));
  });
}
