import 'models.dart';

/// Um "título" do ano, escolhido pelos hábitos reais (aparece na retrospectiva).
class YearTitle {
  final String name;
  final String why;
  const YearTitle(this.name, this.why);
}

/// Retrospectiva de um ano de corridas (e pedais), calculada só com os dados do celular.
class YearReview {
  final int year;
  final int runs;
  final double km;
  final double movingSec;
  final int activeDays;
  final double elevGain;
  final double calories;

  /// km por mês (índice 0 = janeiro).
  final List<double> kmByMonth;

  /// Corridas por dia da semana (índice 0 = segunda).
  final List<int> byWeekday;

  /// Corridas por período: madrugada, manhã, tarde, noite.
  final List<int> byDayPart;
  final Activity? longest;
  final Activity? fastest; // melhor pace entre corridas de 5 km ou mais
  final int bestStreakWeeks;
  final double? prevYearKm;
  final int rides;
  final double rideKm;

  const YearReview({
    required this.year,
    required this.runs,
    required this.km,
    required this.movingSec,
    required this.activeDays,
    required this.elevGain,
    required this.calories,
    required this.kmByMonth,
    required this.byWeekday,
    required this.byDayPart,
    required this.longest,
    required this.fastest,
    required this.bestStreakWeeks,
    required this.prevYearKm,
    required this.rides,
    required this.rideKm,
  });

  bool get isEmpty => runs == 0 && rides == 0;

  static const months = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
  static const weekdays = ['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];
  static const dayParts = ['madrugada', 'manhã', 'tarde', 'noite'];

  int get bestMonth {
    var best = 0;
    for (var i = 1; i < 12; i++) {
      if (kmByMonth[i] > kmByMonth[best]) best = i;
    }
    return best;
  }

  int get favoriteWeekday {
    var best = 0;
    for (var i = 1; i < 7; i++) {
      if (byWeekday[i] > byWeekday[best]) best = i;
    }
    return best;
  }

  int get favoriteDayPart {
    var best = 0;
    for (var i = 1; i < 4; i++) {
      if (byDayPart[i] > byDayPart[best]) best = i;
    }
    return best;
  }

  /// Quantas maratonas (42,195 km) cabem nos km do ano.
  double get marathons => km / 42.195;

  /// Variação em relação ao ano anterior (nula sem dados do ano anterior).
  double? get vsPrev {
    final p = prevYearKm;
    if (p == null || p <= 0) return null;
    return (km - p) / p;
  }

  /// O título do ano, pelos hábitos que mais se destacam.
  YearTitle get title {
    if (runs == 0) return const YearTitle('Começo de jornada', 'Todo grande corredor começa com o primeiro treino.');
    final part = favoriteDayPart;
    final share = byDayPart[part] / runs;
    if (bestStreakWeeks >= 20) {
      return YearTitle('Máquina da constância', '$bestStreakWeeks semanas seguidas sem deixar de correr.');
    }
    if (part == 1 && share >= 0.6) {
      return const YearTitle('Madrugador do asfalto', 'A maioria dos seus treinos foi de manhã, antes do mundo acordar.');
    }
    if (part == 0 && share >= 0.3) {
      return const YearTitle('Coruja das ruas', 'Você não tem medo do escuro: muitos treinos de madrugada.');
    }
    if (part == 3 && share >= 0.5) {
      return const YearTitle('Corredor da lua', 'A noite é sua: a maior parte dos treinos depois do pôr do sol.');
    }
    final l = longest;
    if (l != null && l.distanceM >= 21000) {
      return const YearTitle('Fundista de coragem', 'Encarou distâncias de meia maratona ou mais.');
    }
    if (km >= 1000) return const YearTitle('Mil e uma passadas', 'Mais de mil quilômetros em um ano.');
    final we = byWeekday[5] + byWeekday[6];
    if (runs >= 8 && we / runs >= 0.5) {
      return const YearTitle('Guerreiro de fim de semana', 'Sábado e domingo viraram dia de treino.');
    }
    return const YearTitle('Passo firme', 'Um ano de treinos que ficam para a história.');
  }

  static YearReview compute(int year, List<Activity> all) {
    bool inYear(Activity a, int y) => a.start.toLocal().year == y;
    final runs = [for (final a in all) if (!a.isBike && inYear(a, year)) a];
    final rides = [for (final a in all) if (a.isBike && inYear(a, year)) a];
    final prev = [for (final a in all) if (!a.isBike && inYear(a, year - 1)) a];
    final kmByMonth = List<double>.filled(12, 0);
    final byWeekday = List<int>.filled(7, 0);
    final byDayPart = List<int>.filled(4, 0);
    final days = <DateTime>{};
    var km = 0.0, mov = 0.0, elev = 0.0, cal = 0.0;
    Activity? longest, fastest;
    for (final a in runs) {
      final l = a.start.toLocal();
      km += a.distanceM / 1000;
      mov += a.movingSec;
      elev += a.elevGain;
      cal += a.calories ?? 0;
      kmByMonth[l.month - 1] += a.distanceM / 1000;
      byWeekday[l.weekday - 1]++;
      byDayPart[l.hour < 5 ? 0 : l.hour < 12 ? 1 : l.hour < 18 ? 2 : 3]++;
      days.add(DateTime(l.year, l.month, l.day));
      if (longest == null || a.distanceM > longest.distanceM) longest = a;
      final p = a.paceSecPerKm;
      if (a.distanceM >= 5000 && p != null && (fastest == null || p < fastest.paceSecPerKm!)) fastest = a;
    }
    return YearReview(
      year: year,
      runs: runs.length,
      km: km,
      movingSec: mov,
      activeDays: days.length,
      elevGain: elev,
      calories: cal,
      kmByMonth: kmByMonth,
      byWeekday: byWeekday,
      byDayPart: byDayPart,
      longest: longest,
      fastest: fastest,
      bestStreakWeeks: _bestStreak(days),
      prevYearKm: prev.isEmpty ? null : prev.fold<double>(0, (t, a) => t + a.distanceM / 1000),
      rides: rides.length,
      rideKm: rides.fold<double>(0, (t, a) => t + a.distanceM / 1000),
    );
  }

  /// Maior sequência de semanas (segunda a domingo) com pelo menos um treino.
  static int _bestStreak(Set<DateTime> days) {
    if (days.isEmpty) return 0;
    DateTime monday(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));
    final weeks = {for (final d in days) monday(d)}.toList()..sort();
    var best = 1, cur = 1;
    for (var i = 1; i < weeks.length; i++) {
      // Diferença em dias (com tolerância ao horário de verão).
      final gap = (weeks[i].difference(weeks[i - 1]).inHours / 24).round();
      cur = gap == 7 ? cur + 1 : 1;
      if (cur > best) best = cur;
    }
    return best;
  }

  /// Anos que têm treinos (mais recente primeiro).
  static List<int> years(List<Activity> all) {
    final s = {for (final a in all) a.start.toLocal().year}.toList()..sort((a, b) => b.compareTo(a));
    return s;
  }
}
