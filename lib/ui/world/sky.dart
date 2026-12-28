import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/weather.dart';

/// Momentos do dia mostrados no céu do app.
enum SkyMoment { aurora, sunrise, day, sunset, dusk, night }

/// Nascer e pôr do sol calculados para a data e o lugar (algoritmo da NOAA).
class SunTimes {
  final DateTime sunrise;
  final DateTime sunset;
  const SunTimes(this.sunrise, this.sunset);

  factory SunTimes.of(DateTime localDay, double lat, double lon) {
    final day = DateTime.utc(localDay.year, localDay.month, localDay.day);
    final n = day.difference(DateTime.utc(day.year)).inDays + 1;
    final g = 2 * math.pi / 365 * (n - 1);
    final eq = 229.18 *
        (0.000075 + 0.001868 * math.cos(g) - 0.032077 * math.sin(g) - 0.014615 * math.cos(2 * g) - 0.040849 * math.sin(2 * g));
    final decl = 0.006918 -
        0.399912 * math.cos(g) +
        0.070257 * math.sin(g) -
        0.006758 * math.cos(2 * g) +
        0.000907 * math.sin(2 * g) -
        0.002697 * math.cos(3 * g) +
        0.00148 * math.sin(3 * g);
    final la = lat * math.pi / 180;
    final c = math.cos(90.833 * math.pi / 180) / (math.cos(la) * math.cos(decl)) - math.tan(la) * math.tan(decl);
    final ha = math.acos(c.clamp(-1.0, 1.0)) * 180 / math.pi;
    final rise = 720 - 4 * (lon + ha) - eq;
    final set = 720 - 4 * (lon - ha) - eq;
    // Converte para o fuso do aparelho mantendo o dia local pedido.
    final offset = localDay.timeZoneOffset;
    DateTime at(double minUtc) {
      final local = day.add(Duration(seconds: (minUtc * 60).round())).add(offset);
      return DateTime(local.year, local.month, local.day, local.hour, local.minute, local.second);
    }

    return SunTimes(at(rise), at(set));
  }
}

/// Cores de um instante; interpoladas entre os momentos para a troca ser suave.
class SkyLook {
  /// Céu, de cima para o horizonte.
  final Color top, mid, low;

  /// Sol (ou lua) e a força do brilho em volta.
  final Color sun;
  final double glow;

  /// Serra do horizonte.
  final Color ridge;

  /// Serra dos anos (Evolução): o ano mais antigo e o mais novo.
  final Color far, near;

  /// Gramado e um tom mais claro dele.
  final Color grass, grass2;

  /// Névoa, nuvens e luz rasante.
  final Color mist;
  final double cloud;

  /// 0 = dia, 1 = noite (estrelas).
  final double night;

  /// Postes e janelas acesos.
  final double lights;

  /// Luz da hora sobre o que é desenhado na cena (branco = pleno dia).
  final Color light;

  /// Lago: a cor funda e o brilho das ondas (o alfa é a força).
  final Color water, glint;

  /// Nuvens: o lado do sol e o lado da sombra.
  final Color cloudLit, cloudShade;

  const SkyLook({
    required this.top,
    required this.mid,
    required this.low,
    required this.sun,
    required this.glow,
    required this.ridge,
    required this.far,
    required this.near,
    required this.grass,
    required this.grass2,
    required this.mist,
    required this.cloud,
    required this.night,
    required this.lights,
    required this.light,
    required this.water,
    required this.glint,
    required this.cloudLit,
    required this.cloudShade,
  });

  static SkyLook lerp(SkyLook a, SkyLook b, double t) {
    Color c(Color x, Color y) => Color.lerp(x, y, t)!;
    double d(double x, double y) => x + (y - x) * t;
    return SkyLook(
      top: c(a.top, b.top),
      mid: c(a.mid, b.mid),
      low: c(a.low, b.low),
      sun: c(a.sun, b.sun),
      glow: d(a.glow, b.glow),
      ridge: c(a.ridge, b.ridge),
      far: c(a.far, b.far),
      near: c(a.near, b.near),
      grass: c(a.grass, b.grass),
      grass2: c(a.grass2, b.grass2),
      mist: c(a.mist, b.mist),
      cloud: d(a.cloud, b.cloud),
      night: d(a.night, b.night),
      lights: d(a.lights, b.lights),
      light: c(a.light, b.light),
      water: c(a.water, b.water),
      glint: c(a.glint, b.glint),
      cloudLit: c(a.cloudLit, b.cloudLit),
      cloudShade: c(a.cloudShade, b.cloudShade),
    );
  }

  static const looks = <SkyMoment, SkyLook>{
    SkyMoment.night: SkyLook(
      top: Color(0xFF07111D), mid: Color(0xFF0F2A3C), low: Color(0xFF2A5667),
      sun: Color(0xFFEAF1E2), glow: 0.28,
      ridge: Color(0xFF0E2531), far: Color(0xFF4A7482), near: Color(0xFF0A2329),
      grass: Color(0xFF164A3F), grass2: Color(0xFF1B5548),
      mist: Color(0xFF4D8089), cloud: 0.10, night: 1, lights: 1, light: Color(0xFF6180A8),
      water: Color(0xFF071A26), glint: Color(0x66A9CBE0), cloudLit: Color(0xFF55708A), cloudShade: Color(0xFF152736),
    ),
    SkyMoment.aurora: SkyLook(
      top: Color(0xFF28406F), mid: Color(0xFFA8748F), low: Color(0xFFF7B98C),
      sun: Color(0xFFFFB26B), glow: 0.8,
      ridge: Color(0xFF2F4468), far: Color(0xFFBE8F94), near: Color(0xFF22324F),
      grass: Color(0xFF2F7463), grass2: Color(0xFF37806D),
      mist: Color(0xFFF0B79B), cloud: 0.40, night: 0.45, lights: 0.6, light: Color(0xFFBDA8CC),
      water: Color(0xFF2B2A48), glint: Color(0x80FFC9A6), cloudLit: Color(0xFFF3B9A0), cloudShade: Color(0xFF6A5A86),
    ),
    SkyMoment.sunrise: SkyLook(
      top: Color(0xFF3F74AE), mid: Color(0xFFA4C6D4), low: Color(0xFFFBE0B4),
      sun: Color(0xFFFFE0A0), glow: 0.85,
      ridge: Color(0xFF3E6E8C), far: Color(0xFFA9B4AC), near: Color(0xFF2F6172),
      grass: Color(0xFF43977A), grass2: Color(0xFF4FA485),
      mist: Color(0xFFFFF0D6), cloud: 0.44, night: 0, lights: 0, light: Color(0xFFFFF2DB),
      water: Color(0xFF24414E), glint: Color(0xB3FFE9BC), cloudLit: Color(0xFFFFF0D2), cloudShade: Color(0xFF9AAABC),
    ),
    SkyMoment.day: SkyLook(
      top: Color(0xFF2B78B8), mid: Color(0xFF7EBCE2), low: Color(0xFFE0F0EC),
      sun: Color(0xFFFFF6D6), glow: 0.7,
      ridge: Color(0xFF35798F), far: Color(0xFF8FB9C1), near: Color(0xFF1F6470),
      grass: Color(0xFF3FA57F), grass2: Color(0xFF4BB28B),
      mist: Color(0xFFFFFFFF), cloud: 0.55, night: 0, lights: 0, light: Color(0xFFFFFFFF),
      water: Color(0xFF0F4650), glint: Color(0xCCFFFFFF), cloudLit: Color(0xFFFFFFFF), cloudShade: Color(0xFFA3BCD3),
    ),
    SkyMoment.sunset: SkyLook(
      top: Color(0xFF3A4684), mid: Color(0xFFC8737C), low: Color(0xFFFFBE85),
      sun: Color(0xFFFFA35C), glow: 0.95,
      ridge: Color(0xFF3F3F6E), far: Color(0xFFCF8F86), near: Color(0xFF3A3560),
      grass: Color(0xFF3C7A66), grass2: Color(0xFF458672),
      mist: Color(0xFFF7B595), cloud: 0.50, night: 0.12, lights: 0.25, light: Color(0xFFE6B8B3),
      water: Color(0xFF38273F), glint: Color(0xB3FFC48E), cloudLit: Color(0xFFFFCDA2), cloudShade: Color(0xFF93668A),
    ),
    SkyMoment.dusk: SkyLook(
      top: Color(0xFF1B2150), mid: Color(0xFF7C4474), low: Color(0xFFF08F6E),
      sun: Color(0xFFFF8A52), glow: 0.75,
      ridge: Color(0xFF2A2A55), far: Color(0xFFB06A78), near: Color(0xFF201F47),
      grass: Color(0xFF22564C), grass2: Color(0xFF296256),
      mist: Color(0xFFC97F86), cloud: 0.35, night: 0.7, lights: 0.9, light: Color(0xFF9987B3),
      water: Color(0xFF1F1833), glint: Color(0x73FF9F86), cloudLit: Color(0xFFE08D88), cloudShade: Color(0xFF4B3866),
    ),
  };
}

/// Tudo o que a tela precisa saber sobre o céu agora.
class SkyInfo {
  final DateTime now;
  final SunTimes sun;
  final SkyMoment moment;
  final SkyLook look;

  /// Tempo agora (null = sem previsão; o céu fica só pelo horário).
  final WeatherNow? weather;

  /// Entre quais momentos estamos, e quanto já passou de um para o outro.
  final SkyMoment from, to;
  final double mix;
  const SkyInfo(this.now, this.sun, this.moment, this.look, this.from, this.to, this.mix, [this.weather]);

  static const _names = {
    SkyMoment.night: 'noite',
    SkyMoment.aurora: 'aurora',
    SkyMoment.sunrise: 'nascer',
    SkyMoment.day: 'dia',
    SkyMoment.sunset: 'por',
    SkyMoment.dusk: 'anoitecer',
  };

  /// Imagem de tempo fechado, tingida por [dim] conforme a hora.
  static const cloudy = 'nublado';

  /// Imagens de paisagem que formam a luz de agora e o peso de cada uma, por
  /// cima das anteriores (a primeira é a base).
  List<(String, double)> get lights {
    final o = (overcast * 1.25).clamp(0.0, 1.0);
    return [
      if (o < 0.995) (_names[from]!, 1),
      if (o < 0.995 && mix > 0.02 && to != from) (_names[to]!, mix),
      if (o > 0.12) (cloudy, o),
    ];
  }

  static const _dims = {
    SkyMoment.night: Color(0xFF26384C),
    SkyMoment.aurora: Color(0xFF7F7C9C),
    SkyMoment.sunrise: Color(0xFFEADFD2),
    SkyMoment.day: Color(0xFFFFFFFF),
    SkyMoment.sunset: Color(0xFFC9A9A4),
    SkyMoment.dusk: Color(0xFF5C5476),
  };

  /// Quanta luz sobra com o tempo fechado nesta hora.
  Color get dim {
    final c = Color.lerp(_dims[from], _dims[to], mix)!;
    return Color.lerp(c, Color.from(alpha: 1, red: c.r * 0.78, green: c.g * 0.82, blue: c.b * 0.88), rain.clamp(0.0, 1.0))!;
  }

  /// Quanto o céu está fechado (0 limpo … 1 tempestade).
  double get overcast => switch (weather?.kind) {
        null || WeatherKind.clear => 0,
        WeatherKind.partly => 0.18,
        WeatherKind.cloudy => 0.55,
        WeatherKind.fog => 0.5,
        WeatherKind.snow => 0.55,
        WeatherKind.drizzle => 0.62,
        WeatherKind.rain => 0.78,
        WeatherKind.storm => 0.95,
      };

  /// Chuva: 0 nada, 0,35 garoa, 1 chuva, 1,6 tempestade.
  double get rain => switch (weather?.kind) {
        WeatherKind.drizzle => 0.35,
        WeatherKind.rain => 1.0,
        WeatherKind.storm => 1.6,
        _ => 0,
      };

  double get fog => switch (weather?.kind) {
        WeatherKind.fog => 1.0,
        WeatherKind.drizzle => 0.35,
        WeatherKind.rain => 0.2,
        _ => 0,
      };

  double get wind => (weather?.windy ?? false) ? 2.6 : (weather?.kind == WeatherKind.storm ? 2.0 : 1.0);

  /// Aplica o tempo sobre o céu do horário (a paisagem continua a mesma).
  SkyInfo withWeather(WeatherNow? w) {
    if (w == null) return this;
    final base = SkyInfo(now, sun, moment, look, from, to, mix, w);
    final o = base.overcast;
    final wet = w.wet;
    Color grey(Color c, double k) {
      final l = c.computeLuminance();
      final g = Color.lerp(const Color(0xFF3A4556), const Color(0xFFDDE4EC), l.clamp(0.0, 1.0))!;
      var out = Color.lerp(c, g, k)!;
      if (wet) out = Color.lerp(out, const Color(0xFF2F3A4A), 0.18 * k)!;
      return out;
    }

    final l = look;
    final nl = SkyLook(
      top: grey(l.top, o * 0.85),
      mid: grey(l.mid, o * 0.85),
      low: grey(l.low, o * 0.8),
      sun: w.hot ? const Color(0xFFFFB347) : l.sun,
      glow: l.glow * (1 - o * 0.9),
      ridge: grey(l.ridge, o * 0.55),
      far: grey(l.far, o * 0.6),
      near: grey(l.near, o * 0.5),
      grass: grey(l.grass, o * 0.32),
      grass2: grey(l.grass2, o * 0.32),
      mist: Color.lerp(l.mist, wet ? const Color(0xFFAEB8C4) : const Color(0xFFE6EBF0), o * (1 - 0.6 * l.night))!,
      cloud: math.max(l.cloud, o <= 0 ? 0.0 : (0.35 + 0.4 * o) * (1 - 0.55 * l.night)),
      night: l.night,
      // Com o tempo fechado as luzes da rua acendem mesmo de dia.
      lights: math.max(l.lights, w.wet || w.kind == WeatherKind.fog ? 0.55 : 0.0),
      light: Color.lerp(l.light, Color.from(alpha: 1, red: l.light.r * 0.70, green: l.light.g * 0.76, blue: l.light.b * 0.84), o)!,
      water: grey(l.water, o * 0.55),
      glint: l.glint.withValues(alpha: l.glint.a * (1 - 0.7 * o)),
      cloudLit: grey(l.cloudLit, o * 0.8),
      cloudShade: grey(l.cloudShade, o * 0.8),
    );
    return SkyInfo(now, sun, moment, nl, from, to, mix, w);
  }

  /// Lugar padrão quando ainda não há corrida com GPS (Vale do Paraíba).
  static const defaultLat = -22.81;
  static const defaultLon = -45.19;

  factory SkyInfo.at(DateTime now, {double lat = defaultLat, double lon = defaultLon}) {
    final s = SunTimes.of(now, lat, lon);
    final sr = s.sunrise, ss = s.sunset;
    DateTime m(DateTime b, int min) => b.add(Duration(minutes: min));
    // Quadros-chave: entre eles as cores se misturam.
    final keys = <(DateTime, SkyMoment)>[
      (m(sr, -95), SkyMoment.night),
      (m(sr, -35), SkyMoment.aurora),
      (m(sr, 15), SkyMoment.sunrise),
      (m(sr, 100), SkyMoment.day),
      (m(ss, -110), SkyMoment.day),
      (m(ss, -25), SkyMoment.sunset),
      (m(ss, 20), SkyMoment.dusk),
      (m(ss, 70), SkyMoment.night),
    ];
    var look = SkyLook.looks[SkyMoment.night]!;
    var from = SkyMoment.night, to = SkyMoment.night, mix = 0.0;
    for (var i = 0; i < keys.length - 1; i++) {
      final a = keys[i], b = keys[i + 1];
      if (!now.isBefore(a.$1) && now.isBefore(b.$1)) {
        final t = now.difference(a.$1).inSeconds / b.$1.difference(a.$1).inSeconds;
        final e = t * t * (3 - 2 * t);
        look = SkyLook.lerp(SkyLook.looks[a.$2]!, SkyLook.looks[b.$2]!, e);
        (from, to, mix) = (a.$2, b.$2, e);
      }
    }
    SkyMoment moment;
    if (now.isBefore(m(sr, -60))) {
      moment = SkyMoment.night;
    } else if (now.isBefore(m(sr, -2))) {
      moment = SkyMoment.aurora;
    } else if (now.isBefore(m(sr, 75))) {
      moment = SkyMoment.sunrise;
    } else if (now.isBefore(m(ss, -90))) {
      moment = SkyMoment.day;
    } else if (now.isBefore(m(ss, 3))) {
      moment = SkyMoment.sunset;
    } else if (now.isBefore(m(ss, 45))) {
      moment = SkyMoment.dusk;
    } else {
      moment = SkyMoment.night;
    }
    return SkyInfo(now, s, moment, look, from, to, mix);
  }

  String get label => switch (moment) {
        SkyMoment.aurora => 'amanhecer',
        SkyMoment.sunrise => 'nascer do sol',
        SkyMoment.day => now.hour < 12 ? 'manhã' : 'tarde',
        SkyMoment.sunset => 'pôr do sol',
        SkyMoment.dusk => 'anoitecer',
        SkyMoment.night => now.hour < 5 ? 'madrugada' : 'noite',
      };

  String get phrase {
    final wp = weather?.phrase;
    if (wp != null) return wp;
    final list = switch (moment) {
      SkyMoment.aurora => ['Ar fresquinho lá fora. Bora?', 'Ainda está escuro: vá de roupa clara'],
      SkyMoment.sunrise => ['O dia está nascendo. Bora?', 'Começar o dia correndo é outro nível'],
      SkyMoment.day => now.hour >= 10 && now.hour < 16
          ? ['Sol forte: leve água e se hidrate', 'Bom momento para sair']
          : ['Bom momento para sair', 'Que tal uns quilômetros agora?'],
      SkyMoment.sunset => ['Fim de tarde perfeito para correr', 'Corra com o pôr do sol'],
      SkyMoment.dusk => ['A luz está indo: use algo refletivo', 'Anoitecendo: seja visto, use refletivo'],
      SkyMoment.night => ['Corrida noturna pede roupa refletiva', 'Noite tranquila para uns quilômetros'],
    };
    return list[now.day % list.length];
  }

  /// Texto sobre o céu e sobre o gramado: sempre branco (as cores do céu são
  /// escolhidas para dar contraste).
  Color get onSky => Colors.white;
  Color get onGround => Colors.white;

  /// Quanto do dia já passou, do nascer (0) ao pôr do sol (1).
  double get dayProgress {
    final span = sun.sunset.difference(sun.sunrise).inSeconds;
    return span <= 0 ? 0.5 : now.difference(sun.sunrise).inSeconds / span;
  }

  bool get sunUp => dayProgress > -0.05 && dayProgress < 1.05;

  /// Onde o sol ou a lua aparece, em frações da largura e da altura do céu.
  /// O sol nasce à direita, sobe até o meio do céu e se põe à esquerda.
  ({double x, double y}) get bodyAt {
    if (!sunUp) return (x: 0.79, y: 0.45);
    final p = dayProgress.clamp(0.0, 1.0);
    final elev = math.pow(math.sin(math.pi * p), 0.75).toDouble();
    final y = 0.985 - elev * 0.56;
    if (p <= 0.5) return (x: 0.74 + 0.07 * math.sin(math.pi * p), y: y);
    final k = (p - 0.5) / 0.5;
    final e = k * k * (3 - 2 * k);
    return (x: 0.81 - 0.54 * e, y: y);
  }

  /// Fração iluminada da lua (0 nova, 1 cheia) e se está crescendo.
  ({double lit, bool waxing}) get moon {
    const synodic = 29.530588853;
    final ref = DateTime.utc(2000, 1, 6, 18, 14);
    final days = now.toUtc().difference(ref).inSeconds / 86400;
    final age = ((days % synodic) + synodic) % synodic / synodic;
    return (lit: (1 - math.cos(2 * math.pi * age)) / 2, waxing: age < 0.5);
  }
}
