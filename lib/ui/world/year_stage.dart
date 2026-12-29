import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../domain/year_review.dart';
import '../../domain/year_story.dart';
import 'guara_rig.dart';
import 'noise.dart';
import 'place_scene.dart';
import 'scenery.dart';
import 'sky.dart';
import 'world_paint.dart';
import 'year_range.dart';

/// Desenhos da retrospectiva, todos feitos com os dados do ano. Cada um pinta
/// a parte de baixo da cena, no verde do app; [t] vai de 0 a 1 enquanto ele se forma.
abstract class YearArt extends CustomPainter {
  final YearStory s;
  final Animation<double> anim;
  final Greens greens;
  YearArt(this.s, this.anim, this.greens) : super(repaint: anim);

  double get t => anim.value;

  @override
  bool shouldRepaint(YearArt o) => o.s != s || o.greens != greens;
}

List<double> _smoothed(List<double> v) {
  List<double> pass(List<double> a, int k) => [
        for (var i = 0; i < a.length; i++)
          () {
            var x = 0.0, n = 0.0;
            for (var j = -k; j <= k; j++) {
              if (i + j < 0 || i + j >= a.length) continue;
              final w = 1 - j.abs() / (k + 1);
              x += a[i + j] * w;
              n += w;
            }
            return x / n;
          }(),
      ];
  return pass(pass(v, 2), 1);
}

/// A montanha do ano: quilômetros por semana, de janeiro a dezembro.
class YearPeak {
  final Path edge, body;
  final Offset Function(double month) top;
  const YearPeak._(this.edge, this.body, this.top);

  factory YearPeak(YearStory s, {required double width, required double base, required double bottom, required double amp, double side = 0, double up = 1}) {
    final row = _smoothed(s.weekKm);
    final hi = math.max(1.0, row.fold(0.0, math.max));
    final h = ridgeProfile(row, hi, width: width, x0: side, x1: width - side, seed: s.review.year % 7);
    final edge = Path();
    for (var c = 0; c < h.length; c++) {
      final x = c * 1.5, y = base - h[c] * amp * up;
      c == 0 ? edge.moveTo(x, y) : edge.lineTo(x, y);
    }
    final body = Path.from(edge)
      ..lineTo(width + 4, bottom)
      ..lineTo(0, bottom)
      ..close();
    // Ponto mais alto dentro do mês (0 = janeiro).
    Offset top(double month) {
      final a = side + (width - side * 2) * month / 12, b = side + (width - side * 2) * (month + 1) / 12;
      var best = (a / 1.5).round();
      for (var c = (a / 1.5).round(); c <= (b / 1.5).round() && c < h.length; c++) {
        if (h[c] > h[best]) best = c;
      }
      return Offset(best * 1.5, base - h[best] * amp * up);
    }

    return YearPeak._(edge, body, top);
  }

  void paint(Canvas g, double base, double amp, Greens greens) {
    g.drawPath(body, Paint()..shader = ui.Gradient.linear(Offset(0, base - amp), Offset(0, base + amp * 0.35), [greens.peak.$1, greens.peak.$2]));
    g.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white,
    );
  }
}

/// Capa: o ano escrito no céu, atrás da montanha que você fez.
class CoverArt extends YearArt {
  CoverArt(super.s, super.anim, super.greens);

  @override
  void paint(Canvas g, Size z) {
    final base = z.height * 0.80, amp = z.height * 0.27;
    final up = Curves.easeOutCubic.transform((t * 1.25).clamp(0.0, 1.0));
    final tp = TextPainter(
      text: TextSpan(text: '${s.review.year}', style: numStyle(z.width * 0.56, color: Colors.white, height: 0.8)),
      textDirection: TextDirection.ltr,
    )..layout();
    final k = (z.width - 28) / tp.width;
    g.save();
    g.translate(14, base - amp * 0.62 - tp.height * k + (1 - up) * 90);
    g.scale(k);
    tp.paint(g, Offset.zero);
    g.restore();
    tp.dispose();
    YearPeak(s, width: z.width, base: base, bottom: z.height, amp: amp, up: up).paint(g, base, amp, greens);
  }
}

/// Quilômetros: uma bandeira de chegada para cada maratona que coube no ano.
class FlagsArt extends YearArt {
  FlagsArt(super.s, super.anim, super.greens);

  @override
  void paint(Canvas g, Size z) {
    final n = math.min(140, s.review.marathons.floor());
    final top = z.height * 0.66, bottom = z.height * 0.95;
    // Mais bandeiras, mais fileiras; as da frente são maiores.
    final rows = n <= 6 ? 1 : (n <= 18 ? 2 : (n <= 40 ? 3 : (n <= 80 ? 4 : 5)));
    final weight = [for (var r = 0; r < rows; r++) 1 / (0.62 + 0.38 * r / math.max(1, rows - 1))];
    final sum = weight.fold(0.0, (a, b) => a + b);
    var left = n, k = 0;
    for (var r = 0; r < rows; r++) {
      final q = r == rows - 1 ? left : math.min(left, (n * weight[r] / sum).round());
      left -= q;
      final f = rows == 1 ? 1.0 : r / (rows - 1);
      final y = rows == 1 ? (top + bottom) / 2 : top + (bottom - top) * math.pow(f, 1.25);
      final size = z.width * (rows == 1 ? 0.13 : lerpD(0.046, rows > 3 ? 0.074 : 0.100, f));
      for (var i = 0; i < q; i++) {
        final x = z.width * (0.06 + 0.88 * (i + 0.5) / q) + size * 0.12 * (hash01(k * 3 + 1) - 0.5);
        final at = ((t * 1.6 - k / math.max(1, n) * 0.6)).clamp(0.0, 1.0);
        k++;
        if (at <= 0) continue;
        _flag(g, Offset(x, y), size, Curves.easeOutBack.transform(at));
      }
    }
  }

  void _flag(Canvas g, Offset foot, double w, double up) {
    final h = w * 2.0 * up, c = w * 0.20;
    g.drawOval(Rect.fromCenter(center: foot, width: w * 0.6, height: w * 0.12), Paint()..color = const Color(0x3306201A));
    g.drawLine(foot, foot - Offset(0, h), Paint()
      ..color = Colors.white
      ..strokeWidth = math.max(1.2, w * 0.055)
      ..strokeCap = StrokeCap.round);
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 4; j++) {
        g.drawRect(Rect.fromLTWH(foot.dx + j * c, foot.dy - h + i * c, c + 0.3, c + 0.3), Paint()..color = (i + j).isEven ? Colors.white : const Color(0xFF0B1D17));
      }
    }
  }
}

/// Cada ponto é um dia do ano; os acesos são os que tiveram corrida.
class DaysArt extends YearArt {
  DaysArt(super.s, super.anim, super.greens);

  @override
  void paint(Canvas g, Size z) {
    const cols = 23;
    final rows = (s.daysInYear / cols).ceil();
    final cell = (z.width - 48) / cols;
    final top = z.height * 0.955 - rows * cell;
    final lit = s.daysInYear * Curves.easeInOutSine.transform(t.clamp(0.0, 1.0));
    for (var d = 0; d < s.daysInYear; d++) {
      final o = Offset(24 + cell * (d % cols + 0.5), top + cell * (d ~/ cols + 0.5));
      final on = s.days.contains(d) && d <= lit;
      g.drawCircle(o, cell * (on ? 0.38 : 0.20), Paint()..color = on ? Colors.white : const Color(0x47FFFFFF));
    }
  }
}

/// O mês mais forte: o Guará finca a bandeira no pico.
class MonthArt extends YearArt {
  MonthArt(super.s, super.anim, super.greens);

  static const _letters = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];

  @override
  void paint(Canvas g, Size z) {
    final base = z.height * 0.86, amp = z.height * 0.24;
    final up = Curves.easeOutCubic.transform((t * 1.4).clamp(0.0, 1.0));
    final peak = YearPeak(s, width: z.width, base: base, bottom: z.height, amp: amp, side: 10, up: up)..paint(g, base, amp, greens);
    final m = s.review.bestMonth;
    for (var i = 0; i < 12; i++) {
      final tp = TextPainter(
        text: TextSpan(text: _letters[i], style: numStyle(i == m ? 24 : 18, color: Colors.white.withValues(alpha: i == m ? 1 : (greens.accent == Accent.lime ? 0.92 : 0.75)), height: 1)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(g, Offset(10 + (z.width - 20) * (i + 0.5) / 12 - tp.width / 2, base + 22 - (i == m ? 3 : 0)));
      tp.dispose();
    }
    final show = Curves.easeOutBack.transform(((t - 0.55) / 0.35).clamp(0.0, 1.0));
    if (show <= 0) return;
    final o = peak.top(m.toDouble());
    // O Guará fica do lado de dentro da tela, com a mão no mastro.
    final side = o.dx > z.width * 0.62 ? -1.0 : 1.0;
    final h = 112 * show;
    g.drawLine(o + const Offset(0, 6), o - Offset(0, h), Paint()
      ..color = Colors.white
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round);
    g.drawPath(
      Path()
        ..moveTo(o.dx, o.dy - h)
        ..lineTo(o.dx + side * 40, o.dy - h + 12)
        ..lineTo(o.dx, o.dy - h + 25)
        ..close(),
      Paint()..color = PaceColors.gold,
    );
    g.save();
    g.translate(o.dx + side * 25, o.dy + 15);
    g.scale(-0.60 * show * side, 0.60 * show);
    paintGuara(g, GuaraState.wave(0.38), shadow: null);
    g.restore();
  }
}

/// Corrida dos dias da semana numa avenida: cada faixa é um dia, e o que mais
/// teve treino vai na frente.
class AvenueArt extends YearArt {
  AvenueArt(super.s, super.anim, super.greens);

  @override
  void paint(Canvas g, Size z) {
    final v = s.review.byWeekday;
    final hi = math.max(1, v.reduce(math.max));
    final top = z.height * 0.56, lane = z.height * 0.385 / 7;
    final bed = Rect.fromLTWH(0, top, z.width, lane * 7);
    // Avenida: meio-fio dos dois lados e faixas tracejadas entre os dias.
    g.drawRect(bed.inflate(6), Paint()..color = const Color(0xFFF1ECDF));
    g.drawRect(bed, Paint()..shader = ui.Gradient.linear(Offset(0, bed.top), Offset(0, bed.bottom), const [Color(0xFF55646C), Color(0xFF3F4D55)]));
    final race = Curves.easeInOutSine.transform(t.clamp(0.0, 1.0));
    const x0 = 62.0;
    final x1 = z.width - 74;
    for (var i = 1; i < 7; i++) {
      for (var x = 6.0; x < z.width; x += 26) {
        g.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, top + lane * i - 1, 14, 2), const Radius.circular(1)), Paint()..color = Colors.white.withValues(alpha: 0.42));
      }
    }
    final win = s.review.favoriteWeekday;
    for (var i = 0; i < 7; i++) {
      final cy = top + lane * (i + 0.5);
      final name = TextPainter(
        text: TextSpan(text: YearReview.weekdays[i].substring(0, 3), style: const TextStyle(fontFamily: kTextFont, fontSize: 16, height: 1, fontWeight: FontWeight.w700, color: Colors.white)),
        textDirection: TextDirection.ltr,
      )..layout();
      name.paint(g, Offset(16, cy - name.height / 2));
      name.dispose();
      final w = (x1 - x0) * (v[i] / hi) * race;
      if (w > 1) {
        g.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x0, cy - lane * 0.24, w, lane * 0.48), Radius.circular(lane * 0.24)),
          Paint()..color = i == win ? PaceColors.gold : greens.bright.withValues(alpha: 0.80),
        );
      }
      final count = TextPainter(
        text: TextSpan(text: '${(v[i] * race).round()}', style: numStyle(19, color: Colors.white, height: 1)),
        textDirection: TextDirection.ltr,
      )..layout();
      if (i != win) count.paint(g, Offset(x0 + w + 9, cy - count.height / 2));
      count.dispose();
    }
    // O líder corre na faixa dele.
    final cy = top + lane * (win + 1);
    g.save();
    g.translate(x0 + (x1 - x0) * race + 14, cy - 3);
    g.scale(lane * 1.55 / 160);
    paintGuara(g, race < 1 ? GuaraState.run(t * 9) : GuaraState.celebrate(0.12), shadow: const Color(0x3806201A));
    g.restore();
  }
}

/// A maior sequência de semanas: cada barra é uma semana, e as douradas são
/// as que vieram uma atrás da outra.
class StreakArt extends YearArt {
  StreakArt(super.s, super.anim, super.greens);

  @override
  void paint(Canvas g, Size z) {
    final (a, b) = s.streak ?? (0, -1);
    final hi = math.max(1.0, s.weekKm.reduce(math.max));
    final base = z.height * 0.90, amp = z.height * 0.24;
    final slot = (z.width - 40) / 53;
    for (var i = 0; i < 53; i++) {
      final up = Curves.easeOutCubic.transform(((t * 1.7 - i / 53 * 0.7)).clamp(0.0, 1.0));
      final v = s.weekKm[i];
      final h = v <= 0 ? 3.0 : math.max(8.0, amp * math.sqrt(v / hi)) * up;
      final on = i >= a && i <= b;
      g.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(20 + slot * i + slot * 0.14, base - h, slot * 0.72, h), Radius.circular(slot * 0.36)),
        Paint()..color = on ? PaceColors.gold : Colors.white.withValues(alpha: v <= 0 ? 0.4 : 0.62),
      );
    }
    g.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(20 + slot * a, base + 10, slot * (b - a + 1), 5), const Radius.circular(2.5)),
      Paint()..color = PaceColors.gold,
    );
  }
}

/// Pódio com o título do ano.
class PodiumArt extends YearArt {
  PodiumArt(super.s, super.anim, super.greens);

  @override
  void paint(Canvas g, Size z) {
    final cx = z.width / 2, ground = z.height * 0.94, w = z.width * 0.27;
    void block(double x, double h, String n, Color c) {
      final r = Rect.fromLTRB(x - w / 2, ground - h, x + w / 2, ground);
      g.drawRRect(RRect.fromRectAndCorners(r, topLeft: const Radius.circular(8), topRight: const Radius.circular(8)), Paint()..color = c);
      final tp = TextPainter(text: TextSpan(text: n, style: numStyle(52, color: greens.onSolid, height: 1)), textDirection: TextDirection.ltr)..layout();
      tp.paint(g, Offset(x - tp.width / 2, r.top + 14));
      tp.dispose();
    }

    g.drawOval(Rect.fromCenter(center: Offset(cx, ground), width: w * 3.3, height: 18), Paint()..color = const Color(0x4006201A));
    block(cx - w, 78, '2', greens.low);
    block(cx + w, 58, '3', greens.low);
    block(cx, 116, '1', greens.solid);
    final jump = Curves.easeOutBack.transform((t * 1.5).clamp(0.0, 1.0));
    g.save();
    g.translate(cx - 4, ground - 116 - 60 * (1 - jump));
    g.scale(z.width / 390 * 1.12);
    paintGuara(g, GuaraState.celebrate(t * 5), shadow: t >= 0.6 ? const Color(0x3806201A) : null);
    g.restore();
  }
}

/// O céu (ou, com [land], o gramado à beira do lago) num momento do dia, de 0
/// (antes de clarear) a 1 (noite fechada): a retrospectiva atravessa um dia
/// inteiro. As nuvens passam entre os dois.
class DayPainter extends CustomPainter {
  final Animation<double> day;
  final double horizon;

  final bool land;

  /// Estrada em vez de gramado (parte do pedal).
  final bool road;
  DayPainter(this.day, this.horizon, {this.land = false, this.road = false}) : super(repaint: day);

  static SkyInfo skyAt(double p) {
    final sun = SunTimes.of(DateTime(2026, 9, 22), SkyInfo.defaultLat, SkyInfo.defaultLon);
    final from = sun.sunrise.subtract(const Duration(minutes: 46)), to = sun.sunset.add(const Duration(minutes: 85));
    return SkyInfo.at(from.add(Duration(seconds: (to.difference(from).inSeconds * p).round())));
  }

  /// Imagens de [place] nas horas entre os momentos [a] e [b].
  static List<String> hours(String place, double a, double b) => {
        for (var p = math.max(0.0, a); p < math.min(1.0, b) + 0.02; p += 0.02) ...scenesFor(skyAt(math.min(p, 1)), [place]),
      }.toList();

  @override
  void paint(Canvas g, Size s) {
    final sky = skyAt(day.value);
    final y = s.height * horizon;
    if (land) {
      if (road) return paintFront(g, s, sky, Place.road.image, y);
      paintLawn(g, s, sky, y);
      // Perto de quem olha a grama se acalma, para os números lerem bem.
      final calm = mixC(sky.look.grass, const Color(0xFF05271B), 0.62);
      g.drawRect(
        Rect.fromLTRB(0, y + 24, s.width, s.height),
        Paint()..shader = ui.Gradient.linear(Offset(0, y + 24), Offset(0, s.height), [calm.withValues(alpha: 0), calm.withValues(alpha: 0.70)]),
      );
      return;
    }
    // O sol cruza a tela abaixo do texto, da esquerda para a direita.
    final p = sky.dayProgress.clamp(0.0, 1.0);
    final sun = Offset(s.width * (0.12 + 0.76 * p), y * (1.02 - 0.40 * math.sin(math.pi * p)));
    paintSky(g, s, y, sky, body: sky.sunUp ? sun : null, weight: 0.46);
  }

  @override
  bool shouldRepaint(DayPainter o) => o.horizon != horizon || o.land != land || o.road != road;
}
