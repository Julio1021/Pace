import 'package:intl/intl.dart';

/// Formatação padrão do app: pt-BR, sistema métrico, 24 h.
class Fmt {
  static final _d0 = NumberFormat('#,##0', 'pt_BR');
  static final _d1 = NumberFormat('#,##0.0', 'pt_BR');
  static final _d2 = NumberFormat('#,##0.00', 'pt_BR');
  static final _int = NumberFormat.decimalPattern('pt_BR');

  /// Distância em km com duas casas: "13,03".
  static String km(double meters, {int decimals = 2}) {
    final v = meters / 1000;
    return switch (decimals) { 0 => _d0.format(v), 1 => _d1.format(v), _ => _d2.format(v) };
  }

  static String kmUnit(double meters, {int decimals = 2}) => '${km(meters, decimals: decimals)} km';

  static String integer(num v) => _int.format(v.round());

  /// Duração "1:03:51" ou "54:12".
  static String duration(num seconds) {
    final s = seconds.round();
    if (s < 0) return '0:00';
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    final ss = sec.toString().padLeft(2, '0');
    if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
    return '$m:$ss';
  }

  /// Duração longa para totais: "12 h 05 min".
  static String durationLong(num seconds) {
    final s = seconds.round();
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    if (h == 0) return '$m min';
    // Em centenas de horas, os minutos só atrapalham.
    if (h >= 100) return '${integer(s / 3600)} h';
    return '$h h ${m.toString().padLeft(2, '0')} min';
  }

  /// Pace m:ss, arredondado ao segundo mais próximo. "—" quando não há dado.
  static String pace(double? secPerKm) {
    if (secPerKm == null || !secPerKm.isFinite || secPerKm <= 0 || secPerKm > 3600) return '—';
    final total = secPerKm.round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  static String paceUnit(double? secPerKm) {
    final p = pace(secPerKm);
    return p == '—' ? p : '$p /km';
  }

  /// Velocidade em km/h com uma casa.
  static String speed(double? mps) {
    if (mps == null || !mps.isFinite || mps <= 0) return '—';
    return _d1.format(mps * 3.6);
  }

  /// Velocidade já em km/h, com uma casa.
  static String kmh(double? kmh) {
    if (kmh == null || !kmh.isFinite || kmh <= 0) return '—';
    return _d1.format(kmh);
  }

  /// Ritmo ou velocidade, conforme a modalidade: "5:12 /km" ou "24,6 km/h".
  static String effort(double? secPerKm, {required bool bike}) {
    if (!bike) return paceUnit(secPerKm);
    if (secPerKm == null || secPerKm <= 0) return '—';
    return '${kmh(3600 / secPerKm)} km/h';
  }

  static String date(DateTime utc) => DateFormat('dd/MM/yyyy').format(utc.toLocal());
  static String time(DateTime utc) => DateFormat('HH:mm').format(utc.toLocal());
  static String dateTime(DateTime utc) => DateFormat("dd/MM/yyyy 'às' HH:mm").format(utc.toLocal());
  static String weekdayDate(DateTime utc) => _cap(DateFormat("EEEE, d 'de' MMMM").format(utc.toLocal()));
  static String monthYear(DateTime local) => _cap(DateFormat('MMMM yyyy').format(local));
  static String monthShort(DateTime local) => _cap(DateFormat('MMM').format(local)).replaceAll('.', '');
  static String dayMonth(DateTime local) => DateFormat('dd/MM').format(local);
  static String weekdayShort(DateTime local) => _cap(DateFormat('E').format(local)).replaceAll('.', '');

  /// Mês por extenso, em minúsculas: "dezembro".
  static String month(DateTime local) => DateFormat('MMMM').format(local);

  /// km com uma casa, sem o ",0" sobrando: "20", "11,2".
  static String kmShort(double meters) {
    final t = km(meters, decimals: 1);
    return t.endsWith(',0') ? t.substring(0, t.length - 2) : t;
  }

  /// "Hoje", "Ontem" ou o dia por extenso (com o ano, se for outro).
  static String day(DateTime utc, DateTime now) {
    final d = utc.toLocal();
    final gap = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inHours / 24;
    if (gap.round() == 0) return 'Hoje';
    if (gap.round() == 1) return 'Ontem';
    if (d.year == now.year) return weekdayDate(utc);
    return DateFormat("d 'de' MMMM 'de' y").format(d);
  }

  /// O mesmo, sem o dia da semana e curto o bastante para dividir a linha: "25 de dezembro", "25/12/2025".
  static String dayTight(DateTime utc, DateTime now) {
    final s = day(utc, now), d = utc.toLocal();
    return s == 'Hoje' || s == 'Ontem' ? s : d.year == now.year ? '${d.day} de ${month(d)}' : date(utc);
  }

  /// Número por extenso no feminino, para "duas corridas".
  static String countWord(int n) => const {1: 'uma', 2: 'duas', 3: 'três', 4: 'quatro', 5: 'cinco', 6: 'seis', 7: 'sete'}[n] ?? integer(n);

  static String cap(String s) => _cap(s);

  static final _unit = RegExp(r'(?<=\d) (km|min|h|s|m|×)(?=[\s.,;:)]|$)|(?<=×) (?=\d)');

  /// Prende a última palavra à de antes, para ela não sobrar sozinha numa linha, e o
  /// número à unidade ("10 km", "6 × 1 min").
  static String tie(String s) {
    s = s.replaceAllMapped(_unit, (m) => '\u00A0${m[1] ?? ''}');
    final i = s.lastIndexOf(' ');
    return i < 0 || s.length - i > 14 ? s : s.replaceRange(i, i + 1, '\u00A0');
  }

  static String percent(double ratio) {
    final v = (ratio * 100).round();
    return '$v%';
  }

  static String signedPercent(double ratio) {
    final v = (ratio * 100).round();
    return v > 0 ? '+$v%' : '$v%';
  }

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
