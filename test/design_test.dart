import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:pace/core/format.dart';
import 'package:pace/core/theme.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/domain/plans.dart';
import 'package:pace/domain/record_history.dart';
import 'package:pace/domain/records.dart';
import 'package:pace/domain/route_profile.dart';
import 'package:pace/domain/year_review.dart';
import 'package:pace/domain/year_story.dart';
import 'package:pace/ui/widgets/pace_ui.dart';
import 'package:pace/ui/world/year_range.dart';

Activity _run(int id, DateTime local, double km, {int paceSec = 330, Sport sport = Sport.run}) => Activity(
      id: id,
      start: local.toUtc(),
      end: local.toUtc().add(Duration(seconds: (km * paceSec).round())),
      movingSec: (km * paceSec).round(),
      elapsedSec: (km * paceSec).round(),
      distanceM: km * 1000,
      type: 'Corrida livre',
      source: ActivitySource.recorded,
      sport: sport,
    );

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  test('botões vivos e links continuam legíveis', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
      return x > y ? x / y : y / x;
    }

    expect(contrast(PaceColors.go, PaceColors.onVivid), greaterThan(7));
    for (final g in const [Greens.mint, Greens.lime]) {
      expect(contrast(g.vivid, PaceColors.onVivid), greaterThan(7));
      expect(contrast(g.bright, PaceColors.onVivid), greaterThan(7));
      expect(contrast(g.dark, const Color(0xFFFFFFFF)), greaterThan(4.5));
      expect(contrast(g.dark, PaceColors.bgLight), greaterThan(4.5));
      expect(contrast(Pal(GlassTone.day, g).greenSoft, PaceColors.ink), greaterThan(7));
    }
  });

  // Na fonte dos testes cada letra tem a largura do corpo (10).
  testWidgets('título em duas linhas não deixa palavra sozinha', (tester) async {
    const st = TextStyle(fontSize: 10);
    String b(String s, double w) => balanceLines(s, st, w, TextScaler.noScaling);
    expect(b('Corra com o pôr do sol', 300), 'Corra com o pôr do sol');
    expect(b('Corra com o pôr do sol', 200), 'Corra com o\npôr do sol');
    expect(b('Bora correr', 60), 'Bora correr');
    expect(b('Uma frase comprida demais para duas linhas', 90), 'Uma frase comprida demais para duas linhas');
  });

  test('tempo longo perde os minutos em centenas de horas', () {
    expect(Fmt.durationLong(5 * 3600 + 240), '5 h 04 min');
    expect(Fmt.durationLong(99 * 3600 + 59 * 60), '99 h 59 min');
    expect(Fmt.durationLong(1229 * 3600 + 45 * 60), '1.230 h');
  });

  group('desenho do treino', () {
    PlanSession find(String plan, bool Function(PlanSession) f) => TrainingPlan.byId(plan)!.sessions.firstWhere(f);

    test('todo treino de todo plano tem desenho', () {
      for (final p in TrainingPlan.all) {
        for (final s in p.sessions) {
          final total = s.shape.fold(0.0, (a, b) => a + b.min);
          expect(s.shape, isNotEmpty, reason: s.detail);
          expect(s.shape.every((b) => b.min > 0 && b.level > 0 && b.level <= 1), isTrue, reason: s.detail);
          if (s.byTime) expect(total, inInclusiveRange(s.value * 0.75, s.value * 1.35), reason: '${s.title}: ${s.detail}');
        }
      }
    });

    test('intervalado tem um bloco forte por tiro', () {
      final s = find('rumo10k', (s) => s.detail.contains('6 × 1 min forte'));
      expect(s.shape.where((b) => b.level == 1).length, 6);
      expect(s.shape.where((b) => b.level == 1).every((b) => b.min == 1), isTrue);
    });

    test('corrida e caminhada alternam', () {
      final s = find('primeiros5k', (s) => s.week == 1);
      expect(s.shape.where((b) => b.level > 0.5).length, 8);
      expect(s.shape.where((b) => b.level < 0.2).length, 8);
    });
  });

  group('história do recorde', () {
    final acts = [for (var i = 0; i < 6; i++) _run(i + 1, DateTime(2024, 1 + i, 10, 7), 6)];
    final efforts = {
      1: {5000: 1700},
      2: {5000: 1720},
      3: {5000: 1650},
      4: {1000: 280},
      5: {5000: 1650},
      6: {5000: 1580},
    };

    test('só entra quem baixou o tempo', () {
      final h = RecordHistory.of(5000, acts, efforts);
      expect(h.all.length, 5);
      expect([for (final r in h.records) r.sec], [1700, 1650, 1580]);
      expect(h.best!.id, Records.compute(acts, efforts).byKey('effort_5000')!.activityId);
      expect(h.best!.sec, Records.compute(acts, efforts).byKey('effort_5000')!.value);
    });

    test('distância sem marca', () => expect(RecordHistory.of(42195, acts, efforts).best, isNull));
  });

  group('ano em desenho', () {
    // Terças e sábados por 10 semanas, uma falha, e mais 3 semanas.
    final acts = <Activity>[];
    var id = 0;
    for (var w = 0; w < 14; w++) {
      if (w == 10) continue;
      for (final d in [1, 5]) {
        acts.insert(0, _run(++id, DateTime(2025, 3, 3 + w * 7 + d, 6, 30), 5.0 + d));
      }
    }
    acts.add(_run(++id, DateTime(2025, 7, 1, 7), 40, sport: Sport.bike));
    final s = YearStory.of(2025, acts);

    test('semanas e dias batem com a retrospectiva', () {
      expect(s.weekKm.length, 53);
      expect(s.weekKm.reduce((a, b) => a + b), closeTo(s.review.km, 0.001));
      expect(s.days.length, s.review.activeDays);
      expect(s.daysInYear, 365);
      expect(YearStory.of(2024, const []).daysInYear, 366);
    });

    test('a sequência marcada tem o tamanho da melhor sequência', () {
      expect(s.review.bestStreakWeeks, 10);
      final (a, b) = s.streak!;
      expect(b - a + 1, 10);
      expect([for (var i = a; i <= b; i++) s.weekKm[i]].where((v) => v > 0).length, greaterThanOrEqualTo(9));
      expect(YearStory.of(2020, acts).streak, isNull);
    });

    test('a serra não passa do teto e zera nas pontas', () {
      final r = YearRidges.of(acts.where((a) => !a.isBike).toList(), DateTime(2025, 12, 31));
      expect(r.years, [2025]);
      final h = ridgeProfile(r.week.single, r.top, width: 360, x0: 6, x1: 308);
      expect(h.every((v) => v >= 0 && v.isFinite && v < 1.25), isTrue);
      expect(h.last, 0);
      expect(h.reduce(math.max), greaterThan(0.6));
    });

    test('ano sem corrida não quebra', () {
      final e = YearReview.compute(2019, acts);
      expect(e.isEmpty, isTrue);
      expect(YearRidges.of(const [], DateTime(2025)).years, [2025]);
    });
  });

  group('perfil do percurso', () {
    List<TrackPoint> circle(int laps, {double r = 60}) => [
          for (var i = 0; i <= laps * 80; i++)
            TrackPoint(
              time: DateTime.utc(2026, 1, 1, 8).add(Duration(seconds: (i * 1.5).round())),
              lat: -22.8 + r / 111195 * math.cos(i / 80 * 2 * math.pi),
              lon: -45.2 + r / (111195 * math.cos(-22.8 * math.pi / 180)) * math.sin(i / 80 * 2 * math.pi),
              alt: 540,
              dist: i * 2 * math.pi * r / 80,
              mov: i * 1.5,
            ),
        ];

    test('voltas na pista viram andares', () {
      final p = RouteProfile.of(circle(8), minPace: 120)!;
      expect(p.height, RouteHeight.laps);
      expect(p.passes, greaterThan(3));
    });

    test('sem pontos não há maquete', () => expect(RouteProfile.of(const []), isNull));

    test('leituras ficam dentro do percurso', () {
      final p = RouteProfile.of(circle(2), minPace: 120)!;
      expect(p.at(0).km, closeTo(0, 0.02));
      expect(p.at(1).km, closeTo(p.km, 0.02));
      for (var i = 0; i < p.s.length; i++) {
        expect(p.lift(i), inInclusiveRange(0, 1));
        expect(p.effort(p.s[i].pace), inInclusiveRange(0, 1));
      }
    });
  });
}
