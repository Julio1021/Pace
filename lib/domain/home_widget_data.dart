import '../core/format.dart';
import 'models.dart';
import 'stats.dart';

/// Textos do widget da tela inicial. Calculado aqui (puro, testável) e
/// desenhado pelo Android com RemoteViews.
class HomeWidgetData {
  final String title;
  final String value;
  final String sub;
  final String foot;
  final String button;

  /// 0–100, ou -1 para esconder a barra.
  final int progress;

  const HomeWidgetData({
    required this.title,
    required this.value,
    required this.sub,
    required this.foot,
    required this.button,
    required this.progress,
  });

  Map<String, Object> toMap() => {
        'title': title,
        'value': value,
        'sub': sub,
        'foot': foot,
        'button': button,
        'progress': progress,
      };

  /// Semanas seguidas com pelo menos uma corrida (a atual conta se já tiver).
  static int streakWeeks(List<Activity> runs, DateTime now) {
    var wk = Periods.weekStart(now);
    bool has(DateTime from) => Periods.between(runs, from, from.add(const Duration(days: 7))).isNotEmpty;
    if (!has(wk)) wk = wk.subtract(const Duration(days: 7));
    var n = 0;
    while (n < 520 && has(wk)) {
      n++;
      wk = wk.subtract(const Duration(days: 7));
    }
    return n;
  }

  /// Fora da corrida: a meta da semana (ou os km da semana, sem meta).
  static HomeWidgetData week({required List<Activity> runs, required double goalKm, required DateTime now}) {
    final start = Periods.weekStart(now);
    final week = PeriodStats.of(Periods.between(runs, start, start.add(const Duration(days: 7))));
    final km = week.distanceM / 1000;
    final streak = streakWeeks(runs, now);
    final daysLeft = 7 - (now.weekday - 1); // contando hoje
    final ranToday = runs.any((a) {
      final l = a.start.toLocal();
      return l.year == now.year && l.month == now.month && l.day == now.day;
    });
    final streakTxt = streak >= 2 ? '🔥 $streak semanas seguidas' : null;

    if (goalKm <= 0) {
      return HomeWidgetData(
        title: 'Esta semana',
        value: Fmt.km(week.distanceM, decimals: 1),
        sub: week.count == 1 ? 'km · 1 corrida' : 'km · ${week.count} corridas',
        foot: streakTxt ?? (ranToday ? 'Treino de hoje feito ✓' : 'Bora correr?'),
        button: 'Correr  ▶',
        progress: -1,
      );
    }
    final left = goalKm - km;
    final pct = (km / goalKm * 100).clamp(0, 100).round();
    final String foot;
    if (left <= 0.005) {
      foot = streakTxt != null ? 'Meta batida! · $streakTxt' : 'Meta batida! Cada km agora é bônus';
    } else if (ranToday) {
      foot = 'Treino de hoje feito ✓ · faltam ${Fmt.km(left * 1000, decimals: 1)} km';
    } else {
      final perDay = left / daysLeft;
      foot = daysLeft <= 1
          ? 'Último dia: faltam ${Fmt.km(left * 1000, decimals: 1)} km'
          : 'Faltam ${Fmt.km(left * 1000, decimals: 1)} km · ≈ ${Fmt.km(perDay * 1000, decimals: 1)} km/dia';
    }
    return HomeWidgetData(
      title: 'Meta da semana',
      value: Fmt.km(week.distanceM, decimals: 1),
      sub: 'de ${Fmt.km(goalKm * 1000, decimals: goalKm % 1 == 0 ? 0 : 1)} km',
      foot: foot,
      button: 'Correr  ▶',
      progress: pct,
    );
  }

  /// Durante a corrida: distância ao vivo e botão para voltar à tela da corrida.
  static HomeWidgetData live({
    required double distanceM,
    required double movingSec,
    required bool paused,
    required bool bike,
    double? goalProgress,
    String? detail,
  }) {
    return HomeWidgetData(
      title: paused ? 'Pausada' : (bike ? 'Pedalando agora' : 'Correndo agora'),
      value: Fmt.km(distanceM),
      sub: 'km · ${Fmt.duration(movingSec)}',
      foot: detail ?? (paused ? 'Toque para retomar' : 'Gravando no PACE'),
      button: 'Abrir  ▶',
      progress: goalProgress == null ? -1 : (goalProgress.clamp(0.0, 1.0) * 100).round(),
    );
  }
}
