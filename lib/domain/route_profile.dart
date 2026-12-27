import 'dart:math' as math;

import 'calc.dart';
import 'models.dart';

/// Um ponto do percurso reamostrado: posição em metros a partir do centro,
/// ritmo e altitude daquele trecho.
class RouteSample {
  final double x, y;
  final double lat, lon;
  final double km;

  /// Ritmo em s/km (já suavizado).
  final double pace;
  final double? alt;
  const RouteSample({required this.x, required this.y, required this.lat, required this.lon, required this.km, required this.pace, this.alt});
}

/// O que a altura da maquete representa.
enum RouteHeight { altitude, pace, laps }

/// Percurso em passos iguais de distância, pronto para a maquete em 3D e para
/// o gráfico de esforço.
class RouteProfile {
  final List<RouteSample> s;

  /// Faixa de ritmo sem os extremos (2% mais rápidos e mais lentos).
  final double fast, slow;
  final double? minAlt, maxAlt;
  final RouteHeight height;

  /// Quantas vezes, em média, o traçado passa pelo mesmo lugar.
  final double passes;

  const RouteProfile._(this.s, this.fast, this.slow, this.minAlt, this.maxAlt, this.height, this.passes);

  double get km => s.last.km;

  /// Alcance do desenho a partir do centro, em metros.
  double get radius => s.fold(1.0, (m, p) => math.max(m, math.sqrt(p.x * p.x + p.y * p.y)));

  /// 0 = mais lento, 1 = mais rápido.
  double effort(double pace) => slow - fast < 1 ? 0.6 : ((slow - pace) / (slow - fast)).clamp(0.0, 1.0);

  /// Altura relativa (0 a 1) do ponto [i] na maquete.
  double lift(int i) => switch (height) {
        RouteHeight.altitude => (s[i].alt! - minAlt!) / (maxAlt! - minAlt!),
        RouteHeight.pace => effort(s[i].pace),
        RouteHeight.laps => i / (s.length - 1),
      };

  /// Amostra na fração [f] (0 a 1) da distância.
  RouteSample at(double f) {
    final x = f.clamp(0.0, 1.0) * (s.length - 1);
    final i = math.min(x.floor(), s.length - 2);
    final t = x - i;
    final a = s[i], b = s[i + 1];
    double l(double p, double q) => p + (q - p) * t;
    return RouteSample(
      x: l(a.x, b.x),
      y: l(a.y, b.y),
      lat: l(a.lat, b.lat),
      lon: l(a.lon, b.lon),
      km: l(a.km, b.km),
      pace: l(a.pace, b.pace),
      alt: a.alt == null || b.alt == null ? null : l(a.alt!, b.alt!),
    );
  }

  /// Nulo quando não há trajeto suficiente. [n] é o número de passos.
  static RouteProfile? of(List<TrackPoint> all, {int n = 260, double minPace = 120}) {
    final p = [for (final t in all) if (!t.paused) t];
    if (p.length < 8) return null;
    final d0 = p.first.dist, total = p.last.dist - d0;
    if (total < 150) return null;

    var j = 0;
    // Interpola lat, lon, altitude e tempo a [d] metros da largada.
    ({double lat, double lon, double? alt, double mov}) read(double d) {
      final x = d0 + d.clamp(0.0, total);
      while (j > 0 && p[j].dist > x) {
        j--;
      }
      while (j < p.length - 2 && p[j + 1].dist < x) {
        j++;
      }
      final a = p[j], b = p[j + 1];
      final gap = b.dist - a.dist;
      final t = gap <= 0 ? 0.0 : ((x - a.dist) / gap).clamp(0.0, 1.0);
      return (
        lat: a.lat + (b.lat - a.lat) * t,
        lon: a.lon + (b.lon - a.lon) * t,
        alt: a.alt == null || b.alt == null ? (a.alt ?? b.alt) : a.alt! + (b.alt! - a.alt!) * t,
        mov: a.mov + (b.mov - a.mov) * t,
      );
    }

    final win = (total / 70).clamp(60.0, 260.0);
    final lat = <double>[], lon = <double>[], pace = <double>[];
    final alt = <double?>[];
    for (var i = 0; i <= n; i++) {
      final d = total * i / n;
      final q = read(d);
      lat.add(q.lat);
      lon.add(q.lon);
      alt.add(q.alt);
      final a = math.max(0.0, d - win), b = math.min(total, d + win);
      final v = Calc.pace(read(b).mov - read(a).mov, b - a) ?? 0;
      pace.add(v.clamp(minPace, 1200).toDouble());
    }
    final smoothPace = Calc.movingAverage(pace, 5);
    final hasAlt = alt.every((a) => a != null);
    final smoothAlt = hasAlt ? Calc.movingAverage([for (final a in alt) a!], 7) : null;

    var la0 = lat.first, la1 = lat.first, lo0 = lon.first, lo1 = lon.first;
    for (var i = 0; i <= n; i++) {
      la0 = math.min(la0, lat[i]);
      la1 = math.max(la1, lat[i]);
      lo0 = math.min(lo0, lon[i]);
      lo1 = math.max(lo1, lon[i]);
    }
    final cLat = (la0 + la1) / 2, cLon = (lo0 + lo1) / 2;
    final kx = 111195.0 * math.cos(cLat * math.pi / 180), ky = 111195.0;
    final samples = [
      for (var i = 0; i <= n; i++)
        RouteSample(
          x: (lon[i] - cLon) * kx,
          y: (cLat - lat[i]) * ky,
          lat: lat[i],
          lon: lon[i],
          km: total * i / n / 1000,
          pace: smoothPace[i],
          alt: smoothAlt?[i],
        ),
    ];

    final sorted = [...smoothPace]..sort();
    final p2 = sorted[(n * 0.02).round()], p98 = sorted[(n * 0.98).round()];
    final fast = p2 - (p98 - p2) * 0.05, slow = p98 + (p98 - p2) * 0.05;
    double? minAlt, maxAlt;
    if (smoothAlt != null) {
      minAlt = smoothAlt.reduce(math.min);
      maxAlt = smoothAlt.reduce(math.max);
    }

    // Voltas no mesmo lugar: conta quantos quadrados de 30 m o traçado ocupa.
    const cell = 30.0;
    final cells = <(int, int)>{};
    final steps = (total / 15).ceil().clamp(n, 6000);
    for (var i = 0; i <= steps; i++) {
      final q = read(total * i / steps);
      cells.add((((q.lon - cLon) * kx / cell).floor(), ((q.lat - cLat) * ky / cell).floor()));
    }
    // Um traçado que nunca repete ocupa ~1,25 quadrado a cada 30 m.
    final passes = total / (cells.length * cell) * 1.25;

    final RouteHeight h;
    if (passes > 2.8) {
      h = RouteHeight.laps;
    } else if (minAlt != null && maxAlt! - minAlt >= 8) {
      h = RouteHeight.altitude;
    } else {
      h = RouteHeight.pace;
    }
    return RouteProfile._(samples, fast, slow, minAlt, maxAlt, h, passes);
  }
}
