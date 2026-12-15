import 'package:flutter_test/flutter_test.dart';
import 'package:pace/domain/ghost.dart';
import 'package:pace/domain/home_widget_data.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/domain/year_review.dart';

Activity run(DateTime localStart, double km, double paceSec, {Sport sport = Sport.run, double elev = 0}) => Activity(
      id: localStart.millisecondsSinceEpoch ~/ 1000,
      start: localStart.toUtc(),
      distanceM: km * 1000,
      movingSec: (km * paceSec).round(),
      elapsedSec: (km * paceSec).round(),
      elevGain: elev,
      sport: sport,
    );

void main() {
  group('Retrospectiva', () {
    test('soma o ano, separa pedal e acha os destaques', () {
      final all = [
        run(DateTime(2026, 1, 5, 6), 5, 330, elev: 40), // segunda, manhã
        run(DateTime(2026, 1, 12, 6), 10, 340, elev: 60), // semana seguinte
        run(DateTime(2026, 1, 19, 7), 21.1, 360), // terceira semana seguida
        run(DateTime(2026, 3, 7, 19), 5, 300), // sábado à noite, o mais rápido
        run(DateTime(2026, 5, 2, 6), 2, 280), // curta: não conta como mais rápida
        run(DateTime(2026, 6, 1, 8), 30, 120, sport: Sport.bike),
        run(DateTime(2025, 6, 1, 8), 12, 330),
      ];
      final r = YearReview.compute(2026, all);
      expect(r.runs, 5);
      expect(r.km, closeTo(43.1, 1e-9));
      expect(r.rides, 1);
      expect(r.rideKm, 30);
      expect(r.longest!.distanceM, 21100);
      expect(r.fastest!.distanceM, 5000);
      expect(r.fastest!.start, DateTime(2026, 3, 7, 19).toUtc());
      expect(r.bestStreakWeeks, 3);
      expect(r.bestMonth, 0); // janeiro
      expect(r.favoriteWeekday, 0); // segunda
      expect(r.favoriteDayPart, 1); // manhã
      expect(r.prevYearKm, 12);
      expect(r.elevGain, 100);
      expect(r.kmByMonth[2], 5);
      expect(YearReview.years(all), [2026, 2025]);
    });

    test('ano vazio', () {
      final r = YearReview.compute(2024, [run(DateTime(2026, 1, 5, 6), 5, 330)]);
      expect(r.isEmpty, isTrue);
      expect(r.bestStreakWeeks, 0);
      expect(r.longest, isNull);
    });
  });

  group('Fantasma', () {
    List<TrackPoint> track(double meters, double secPerKm) {
      final t0 = DateTime.utc(2026, 1, 1, 9);
      return [
        for (var d = 0.0; d <= meters; d += 5)
          TrackPoint(time: t0.add(Duration(milliseconds: (d / 1000 * secPerKm * 1000).round())), lat: -22.8 + d / 111195, lon: -42.5, dist: d, mov: d / 1000 * secPerKm),
        // ponto final fora do passo de 20 m
        TrackPoint(time: t0.add(Duration(seconds: (meters + 7) ~/ 1000 * secPerKm.round())), lat: -22.8 + (meters + 7) / 111195, lon: -42.5, dist: meters + 7, mov: (meters + 7) / 1000 * secPerKm),
      ];
    }

    test('treino anterior: tempo, distância, posição e quem está na frente', () {
      final a = run(DateTime(2026, 1, 1, 6), 3, 300);
      final g = Ghost.fromRun(a, track(3000, 300))!;
      expect(g.isPace, isFalse);
      expect(g.totalDist, closeTo(3007, 1e-6), reason: 'inclui o ponto final');
      expect(g.timeAt(1000), closeTo(300, 1e-6));
      expect(g.timeAt(1010), closeTo(303, 1e-6));
      expect(g.timeAt(4000), isNull);
      expect(g.distAt(600), closeTo(2000, 1e-6));
      expect(g.distAt(99999), g.totalDist);
      // Eu a 1 km em 290 s: 10 s à frente (negativo).
      expect(g.delta(1000, 290), closeTo(-10, 1e-6));
      expect(g.delta(1000, 315), closeTo(15, 1e-6));
      final pos = g.positionAt(300)!;
      expect(pos.$1, closeTo(-22.8 + 1000 / 111195, 1e-7));
      expect(g.activityId, a.id);
    });

    test('ignora pausas e começa do zero', () {
      final t0 = DateTime.utc(2026, 1, 1, 9);
      final pts = <TrackPoint>[
        for (var d = 100.0; d <= 1100; d += 10)
          TrackPoint(time: t0, lat: -22.8, lon: -42.5, dist: d, mov: d / 1000 * 300 + 30, paused: d > 500 && d < 600),
      ];
      final g = Ghost.fromRun(run(DateTime(2026, 1, 1), 1, 300), pts)!;
      expect(g.dist.first, 0);
      expect(g.mov.first, 0);
      expect(g.totalDist, closeTo(1000, 1e-6));
    });

    test('treino curto demais não vira fantasma', () {
      expect(Ghost.fromRun(run(DateTime(2026, 1, 1), 0.2, 300), track(200, 300)), isNull);
      expect(Ghost.fromRun(run(DateTime(2026, 1, 1), 0, 300), const []), isNull);
    });

    test('ritmo-alvo', () {
      final g = Ghost.pace(300);
      expect(g.isPace, isTrue);
      expect(g.timeAt(2500), 750);
      expect(g.distAt(150), 500);
      expect(g.positionAt(10), isNull);
      expect(g.delta(1000, 280), -20);
    });
  });

  group('Widget da tela inicial', () {
    final now = DateTime(2026, 12, 16, 10); // quarta-feira
    test('meta da semana com progresso e quanto falta', () {
      final runs = [
        run(DateTime(2026, 12, 14, 6), 5, 330), // segunda desta semana
        run(DateTime(2026, 12, 8, 6), 6, 330), // semana passada
        run(DateTime(2026, 12, 1, 6), 6, 330), // retrasada
      ];
      final d = HomeWidgetData.week(runs: runs, goalKm: 20, now: now);
      expect(d.value, '5,0');
      expect(d.sub, 'de 20 km');
      expect(d.progress, 25);
      expect(d.foot, contains('Faltam 15,0 km'));
      expect(d.foot, contains('km/dia'));
      expect(HomeWidgetData.streakWeeks(runs, now), 3);
    });

    test('meta batida e sem meta', () {
      final runs = [run(DateTime(2026, 12, 16, 6), 21, 330)];
      final hit = HomeWidgetData.week(runs: runs, goalKm: 20, now: now);
      expect(hit.progress, 100);
      expect(hit.foot, startsWith('Meta batida'));
      final free = HomeWidgetData.week(runs: runs, goalKm: 0, now: now);
      expect(free.progress, -1);
      expect(free.title, 'Esta semana');
      expect(free.sub, 'km · 1 corrida');
    });

    test('corrida ao vivo', () {
      final d = HomeWidgetData.live(distanceM: 3456, movingSec: 1200, paused: false, bike: false, goalProgress: 0.5);
      expect(d.title, 'Correndo agora');
      expect(d.value, '3,46');
      expect(d.progress, 50);
      expect(d.button, contains('Abrir'));
      expect(d.toMap()['progress'], 50);
    });
  });
}
