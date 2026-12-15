import 'package:flutter_test/flutter_test.dart';
import 'package:pace/domain/calc.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/services/rec_diag.dart';

void main() {
  test('explica corrida sem nenhuma posição do GPS', () {
    final d = RecDiag()..reset();
    expect(d.explain(), contains('não entregou nenhuma posição'));
  });

  test('explica posições imprecisas e localização aproximada', () {
    final d = RecDiag()
      ..reset()
      ..precise = 'aproximada';
    for (var i = 0; i < 40; i++) {
      d.onRaw(120);
      d.badAccuracy++;
    }
    expect(d.explain(), contains('todas imprecisas'));
    expect(d.explain(), contains('precisa'));
  });

  test('salva e lê de volta', () {
    final d = RecDiag()..reset();
    d.onRaw(8);
    d.onAccepted();
    d.log('teste');
    final back = RecDiag.fromJsonString('{"raw":1,"accepted":1,"events":["x"]}')!;
    expect(back.raw, 1);
    expect(back.events, ['x']);
    expect(d.report(), contains('aproveitadas: 1'));
  });

  test('modo resgate: o filtro aceita precisão maior quando liberado', () {
    final last = TrackPoint(time: DateTime.utc(2026), lat: -22.8, lon: -45.2);
    final t = DateTime.utc(2026).add(const Duration(seconds: 3));
    const lat = -22.8 + 9 / 111195;
    expect(GpsFilter.check(accuracy: 45, lat: lat, lon: -45.2, time: t, lastAccepted: last), GpsVerdict.badAccuracy);
    expect(
      GpsFilter.check(accuracy: 45, lat: lat, lon: -45.2, time: t, lastAccepted: last, maxAccuracy: 50, maxInputAccuracy: 65),
      isNot(GpsVerdict.badAccuracy),
    );
  });

  test('GPS mudo com a tela apagada é apontado, e o começo do registro é mantido', () {
    final d = RecDiag();
    for (var i = 0; i < 33; i++) {
      d.onRaw(5);
      d.onAccepted();
    }
    d.movingSec = 38.5 * 60;
    expect(d.explain(), contains('GPS ficou mudo'));
    for (var i = 0; i < 300; i++) {
      d.log('evento $i');
    }
    expect(d.events.length, lessThanOrEqualTo(201));
    expect(d.events.first, endsWith('Primeiro ponto válido'));
    expect(d.events[1], endsWith('evento 0'));
    expect(d.events.last, endsWith('evento 299'));
    expect(d.events.where((e) => e.startsWith('…')).length, 1);
  });
}
