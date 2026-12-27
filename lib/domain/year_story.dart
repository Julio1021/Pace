import 'dart:math' as math;

import 'models.dart';
import 'year_review.dart';

/// O ano semana a semana e dia a dia, para os desenhos da retrospectiva.
class YearStory {
  final YearReview review;

  /// Quilômetros de corrida em cada uma das 53 semanas do ano.
  final List<double> weekKm;

  /// Dias do ano (0 = 1º de janeiro) com corrida.
  final Set<int> days;
  final int daysInYear;

  /// Semanas (índices em [weekKm]) da maior sequência sem falhar, inclusive.
  final (int, int)? streak;
  const YearStory({required this.review, required this.weekKm, required this.days, required this.daysInYear, required this.streak});

  factory YearStory.of(int year, List<Activity> all) {
    final r = YearReview.compute(year, all);
    final first = DateTime.utc(year);
    final len = DateTime.utc(year + 1).difference(first).inDays;
    final week = List<double>.filled(53, 0);
    final days = <int>{};
    final mondays = <DateTime>{};
    for (final a in all) {
      if (a.isBike) continue;
      final l = a.start.toLocal();
      if (l.year != year) continue;
      final d = DateTime.utc(l.year, l.month, l.day);
      final i = d.difference(first).inDays;
      days.add(i);
      week[math.min(52, i ~/ 7)] += a.distanceM / 1000;
      mondays.add(d.subtract(Duration(days: d.weekday - 1)));
    }
    // A mesma conta da retrospectiva: semanas de segunda a domingo seguidas.
    (int, int)? best;
    var run = 0, top = 0;
    DateTime? last;
    for (final m in mondays.toList()..sort()) {
      run = last != null && m.difference(last).inDays == 7 ? run + 1 : 1;
      last = m;
      if (run > top) {
        top = run;
        final from = m.subtract(Duration(days: 7 * (run - 1)));
        int at(DateTime d) => (d.difference(first).inDays / 7).floor().clamp(0, 52);
        best = (at(from), at(m));
      }
    }
    return YearStory(review: r, weekKm: week, days: days, daysInYear: len, streak: best);
  }
}
