import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pace/domain/coach.dart';

void main() {
  test('estilo discreto e desligado não falam frases', () {
    for (final s in [CoachStyle.discreet, CoachStyle.off]) {
      final c = Coach(style: s);
      expect(c.onStart(), isNull);
      expect(c.onKm(1, 400, splitSec: 400), isNull);
      expect(c.onFinish(3000), isNull);
    }
  });

  test('corrida livre: 1º km e depois a cada 2 km, com 60 s de intervalo', () {
    final c = Coach(style: CoachStyle.energetic, random: math.Random(1));
    expect(c.onStart(), isNotNull);
    expect(c.onKm(1, 360, splitSec: 360), isNotNull);
    expect(c.onKm(2, 720, splitSec: 360), isNull);
    expect(c.onKm(3, 1080, splitSec: 360, avgPrevSec: 360), isNotNull);
    expect(c.onKm(4, 1440, splitSec: 360, avgPrevSec: 360), isNull);
    // Menos de 60 s depois da última frase: não fala.
    expect(c.onResume(1100), isNull);
  });

  test('ritmo mais rápido que a média gera a frase de ritmo', () {
    final c = Coach(style: CoachStyle.energetic, random: math.Random(2));
    c.onKm(1, 360, splitSec: 360);
    final p = c.onKm(3, 1000, splitSec: 330, avgPrevSec: 360);
    expect(CoachPhrases.energetic[CoachMoment.faster], contains(p));
  });

  test('com meta: 25, 50, 75 e 90% uma vez cada, sem repetir frases', () {
    final c = Coach(style: CoachStyle.energetic, hasGoal: true, random: math.Random(3));
    final said = <String>[];
    var mov = 0.0;
    for (var pct = 0.0; pct < 1.0; pct += 0.01) {
      mov += 70;
      final p = c.onProgress(pct, mov);
      if (p != null) said.add(p);
    }
    expect(said.length, 4);
    expect(said.toSet().length, 4);
  });

  test('marco atrasado não dispara os anteriores em sequência', () {
    final c = Coach(style: CoachStyle.gentle, hasGoal: true);
    expect(c.onProgress(0.8, 1000), isNotNull); // 75%
    expect(c.onProgress(0.81, 1100), isNull); // 25 e 50% já marcados
  });

  test('avisos a cada 2 km: frase no 1º aviso e em todos os seguintes', () {
    final c = Coach(style: CoachStyle.energetic, random: math.Random(4));
    expect(c.onKm(2, 700, splitSec: 350, every: 2), isNotNull);
    expect(c.onKm(4, 1400, splitSec: 350, avgPrevSec: 350, every: 2), isNotNull);
    expect(c.onKm(6, 2100, splitSec: 350, avgPrevSec: 350, every: 2), isNotNull);
  });

  test('estilos treinador e aleatório falam; aleatório mistura os bancos', () {
    expect(Coach(style: CoachStyle.trainer, random: math.Random(5)).onStart(), isIn(CoachPhrases.trainer[CoachMoment.start]!));
    final seen = <int>{};
    for (var i = 0; i < 40; i++) {
      final p = Coach(style: CoachStyle.mixed, random: math.Random(i)).onKm(1, 400, splitSec: 400)!;
      for (var b = 0; b < CoachPhrases.all.length; b++) {
        if (CoachPhrases.all[b][CoachMoment.firstKm]!.contains(p)) seen.add(b);
      }
    }
    expect(seen.length, 3);
  });

  test('todo momento tem frase em todos os estilos', () {
    for (final bank in CoachPhrases.all) {
      for (final m in CoachMoment.values) {
        expect(bank[m], isNotEmpty, reason: '$m');
      }
    }
    expect(CoachPhrases.count, greaterThan(150));
  });

  test('frases recentes de outras corridas ficam para depois', () {
    final list = CoachPhrases.energetic[CoachMoment.start]!;
    final recent = list.take(list.length - 1).toSet();
    for (var i = 0; i < 10; i++) {
      final c = Coach(style: CoachStyle.energetic, recent: recent, random: math.Random(i));
      expect(c.onStart(), list.last);
    }
  });

  test('chuva e calor: aviso no início', () {
    final c = Coach(style: CoachStyle.energetic, weather: CoachWeather.rain, random: math.Random(1));
    expect(CoachPhrases.energetic[CoachMoment.rain], contains(c.onStart()));
  });

  test('recorde de distância: perto e batido, uma vez cada', () {
    final c = Coach(style: CoachStyle.gentle, longestM: 10000, random: math.Random(1));
    expect(c.onDistance(9000, 3000), isNull);
    expect(c.onDistance(9600, 3200), CoachPhrases.gentle[CoachMoment.nearLongest]!.first);
    expect(c.onDistance(9700, 3230), isNull);
    expect(c.onDistance(10030, 3330), CoachPhrases.gentle[CoachMoment.newLongest]!.first);
    expect(c.onDistance(11000, 3700), isNull);
    expect(Coach(style: CoachStyle.gentle, longestM: 0).onDistance(5000, 1500), isNull);
  });

  test('segunda metade mais rápida é notada', () {
    final c = Coach(style: CoachStyle.trainer, random: math.Random(1));
    c.onKm(1, 360, splitSec: 360);
    final p = c.onKm(5, 1700, splitSec: 320, avgPrevSec: 350, splits: [360, 360, 340, 325, 320]);
    expect(p, CoachPhrases.trainer[CoachMoment.strongFinish]!.first);
  });
}
