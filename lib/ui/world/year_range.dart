import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../domain/models.dart';
import '../widgets/pace_ui.dart';
import 'noise.dart';
import 'scene_rise.dart';
import 'scenery.dart';
import 'sky.dart';
import 'world_paint.dart';
import 'world_scene.dart';

/// Quilômetros por semana de cada ano (53 semanas), já suavizados para virar
/// o perfil de uma serra.
class YearRidges {
  final List<int> years;
  final List<List<double>> week;
  final double top;
  const YearRidges._(this.years, this.week, this.top);

  static const _weeks = 53;

  factory YearRidges.of(List<Activity> acts, DateTime now) {
    if (acts.isEmpty) return YearRidges._([now.year], [List.filled(_weeks, 0)], 1);
    final sums = <int, List<double>>{};
    var first = now.year;
    for (final a in acts) {
      final l = a.start.toLocal();
      final day = l.difference(DateTime(l.year)).inDays;
      final w = math.min(_weeks - 1, day ~/ 7);
      (sums[l.year] ??= List.filled(_weeks, 0))[w] += a.distanceM / 1000;
      first = math.min(first, l.year);
    }
    final years = [for (var y = first; y <= math.max(now.year, first); y++) y];
    final rows = [for (final y in years) _smooth(_smooth(sums[y] ?? List.filled(_weeks, 0), 2), 1)];
    final top = rows.expand((r) => r).fold(0.0, math.max);
    return YearRidges._(years, rows, math.max(top, 1));
  }

  static List<double> _smooth(List<double> v, int k) => [
        for (var i = 0; i < v.length; i++)
          () {
            var s = 0.0, n = 0.0;
            for (var j = -k; j <= k; j++) {
              if (i + j < 0 || i + j >= v.length) continue;
              final w = 1 - j.abs() / (k + 1);
              s += v[i + j] * w;
              n += w;
            }
            return s / n;
          }(),
      ];
}

/// Medidas da cena da Evolução.
class YearRangeLayout {
  final double width, topPad;
  final int years;

  /// Altura do texto sobre o céu (título, total e legenda).
  final double text;
  const YearRangeLayout({required this.width, required this.topPad, required this.years, required this.text});

  double get k => width / 360;

  /// Linha de base do ano mais antigo e do mais novo.
  double get back => topPad + text + 78 * k;
  double get front => back + math.min(190.0, 34.0 * (years - 1) + 40) * k;
  double get sheetTop => front + 20 * k;

  /// A beira do lago, no vidro translúcido.
  double get shore => front + 7 * k;
  double get height => sheetTop + 46;
  double base(int i) => years <= 1 ? front : back + math.pow(i / (years - 1), 1.12) * (front - back);
  double get horizon => back + 6;
}

/// A serra que você construiu: cada ano é uma cadeia de montanhas, semana a
/// semana; os mais antigos ficam ao longe. Toque num ano para escolher.
class YearRange extends StatefulWidget {
  final YearRidges data;
  final YearRangeLayout layout;
  final SkyInfo sky;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Altura da cena no vidro translúcido: ao pé da serra há um lago que a reflete e
  /// segue por trás da folha.
  final double? depth;

  /// Onde fica o sol no céu da cena, para o reflexo.
  final Offset body;
  const YearRange({super.key, required this.data, required this.layout, required this.sky, required this.selected, required this.onSelect, this.depth, this.body = Offset.zero});

  @override
  State<YearRange> createState() => YearRangeState();
}

class YearRangeState extends State<YearRange> with SingleTickerProviderStateMixin {
  late final AnimationController _rise = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late _Relief _relief = _Relief(widget.data, widget.layout);
  Greens _greens = Greens.mint;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _greens = Pal.of(context).greens;
    if (_started) return;
    _started = true;
    motionOn(context) ? _rise.forward() : _rise.value = 1;
  }

  @override
  void didUpdateWidget(YearRange old) {
    super.didUpdateWidget(old);
    final l = widget.layout, o = old.layout;
    if (old.data != widget.data || l.width != o.width || l.topPad != o.topPad || l.text != o.text) {
      _relief = _Relief(widget.data, l);
      if (old.data != widget.data && motionOn(context)) _rise.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _rise.dispose();
    _mirror?.dispose();
    _deep.dispose();
    super.dispose();
  }

  /// Escolhe o ano cuja encosta está sob o dedo.
  void pick(Offset at) {
    final l = widget.layout;
    if (at.dy < l.topPad + l.text - 10) return;
    final x = (at.dx / _Relief.step).round().clamp(0, _relief.columns - 1);
    for (var i = widget.data.years.length - 1; i >= 0; i--) {
      if (l.base(i) - _relief.high[i][x] <= at.dy) {
        final y = widget.data.years[i];
        if (y != widget.selected) {
          HapticFeedback.selectionClick();
          widget.onSelect(y);
        }
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Serra dos anos, de ${widget.data.years.first} a ${widget.data.years.last}. Ano escolhido: ${widget.selected}',
        child: widget.depth == null
            ? _range()
            : Stack(
                children: [
                  _range(),
                  Positioned.fill(
                    top: widget.layout.shore,
                    child: SceneryBuilder(
                      names: Scenery.clouds,
                      builder: (context, ready) => LakeClock(
                        builder: (context, sec) => RepaintBoundary(child: CustomPaint(painter: _MirrorPainter(this, sec))),
                      ),
                    ),
                  ),
                ],
              ),
      );

  Widget _range() => RepaintBoundary(
        child: CustomPaint(
          size: Size(widget.layout.width, widget.layout.height),
          painter: _RangePainter(_relief, widget.data, widget.layout, widget.sky, widget.selected, _rise, _greens, scroll: widget.depth == null ? null : SceneRise.of(context)?.rise),
        ),
      );

  ui.Image? _mirror;
  Object? _mirrorKey;
  final _deep = DeepWater();

  /// Foto da serra e do céu, para o reflexo; refeita enquanto ela sobe.
  ui.Image _reflection() {
    final l = widget.layout, key = (_relief, widget.selected, skyKey(widget.sky), (_rise.value * 60).round(), l.shore, _greens);
    if (_mirror == null || key != _mirrorKey) {
      final old = _mirror, k = _rise.isAnimating ? 0.6 : 1.6, s = Size(l.width, l.shore);
      final rec = ui.PictureRecorder(), g = Canvas(rec)..scale(k);
      g.clipRect(Offset.zero & s);
      // Na água os contornos se desmancham.
      g.saveLayer(null, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 1.1, sigmaY: 2.0, tileMode: TileMode.clamp));
      paintSky(g, s, l.horizon, widget.sky, body: widget.body);
      _RangePainter(_relief, widget.data, l, widget.sky, widget.selected, _rise, _greens, mirror: true).paint(g, Size(l.width, l.height));
      g.restore();
      paintCalmTop(g, l.width, widget.sky);
      final pic = rec.endRecording();
      _mirror = pic.toImageSync((s.width * k).ceil(), (s.height * k).ceil());
      pic.dispose();
      _mirrorKey = key;
      old?.dispose();
    }
    return _mirror!;
  }
}

/// O lago ao pé da serra.
class _MirrorPainter extends CustomPainter {
  final YearRangeState scene;
  final ValueListenable<double> sec;
  _MirrorPainter(this.scene, this.sec) : super(repaint: Listenable.merge([sec, scene._rise]));

  @override
  void paint(Canvas g, Size s) => scene._deep.paint(g, Offset.zero & s, scene._reflection(), scene.widget.sky, sec.value, unit: scene.widget.layout.k, deep: 128 * scene.widget.layout.k);

  @override
  bool shouldRepaint(_MirrorPainter o) => true;
}

/// Perfil de uma cadeia de montanhas: a altura (0 a ~1) a cada [step] pontos,
/// a partir dos quilômetros por semana. Some nas pontas e tem textura de pedra.
List<double> ridgeProfile(
  List<double> row,
  double top, {
  required double width,
  required double x0,
  required double x1,
  double step = 1.5,
  double k = 1,
  int seed = 0,
}) {
  final n = (width / step).ceil() + 1;
  double g(int i) => row[i.clamp(0, row.length - 1)];
  return [
    for (var c = 0; c < n; c++)
      () {
        final x = c * step;
        final u = (x - x0) / (x1 - x0) * (row.length - 1);
        if (u < -1.5 || u > row.length + 0.5) return 0.0;
        final q = u.clamp(0.0, row.length - 1.0);
        final a = math.min(q.floor(), row.length - 2);
        final f = q - a;
        final m1 = (g(a + 1) - g(a - 1)) / 2, m2 = (g(a + 2) - g(a)) / 2, f2 = f * f, f3 = f2 * f;
        final v = math.max(0.0, (2 * f3 - 3 * f2 + 1) * g(a) + (f3 - 2 * f2 + f) * m1 + (-2 * f3 + 3 * f2) * g(a + 1) + (f3 - f2) * m2);
        final e = math.min(smooth(-1.5, 1, u), 1 - smooth(row.length - 2.0, row.length + 0.5, u));
        final rock = 1 + 0.16 * (ridged1(x / k / 17 + seed * 9, seed + 3, 3) - 0.45);
        return v / top * e * rock;
      }(),
  ];
}

/// Alturas prontas de cada ano, coluna a coluna.
class _Relief {
  static const step = 1.5;
  final int columns;
  final List<List<double>> high;
  _Relief._(this.columns, this.high);

  factory _Relief(YearRidges d, YearRangeLayout l) {
    final out = <List<double>>[];
    for (final (i, row) in d.week.indexed) {
      final t = d.years.length <= 1 ? 1.0 : i / (d.years.length - 1);
      final amp = (112 + 14 * t) * l.k;
      out.add([for (final v in ridgeProfile(row, d.top, width: l.width, x0: 6 * l.k, x1: l.width - 52 * l.k, k: l.k, seed: i)) v * amp]);
    }
    return _Relief._((l.width / step).ceil() + 1, out);
  }
}

class _RangePainter extends CustomPainter {
  final _Relief r;
  final YearRidges d;
  final YearRangeLayout l;
  final SkyInfo sky;
  final int selected;
  final Animation<double> rise;
  final Greens greens;

  /// É o reflexo no lago: sem os anos e sem o contorno branco.
  final bool mirror;

  /// Quanto a cena já subiu com a rolagem: as serras de trás descem um pouco por trás
  /// das da frente.
  final ValueListenable<double>? scroll;
  _RangePainter(this.r, this.d, this.l, this.sky, this.selected, this.rise, this.greens, {this.mirror = false, this.scroll}) : super(repaint: scroll == null ? rise : Listenable.merge([rise, scroll]));

  @override
  void paint(Canvas g, Size s) {
    final look = sky.look;
    final n = d.years.length;
    for (var i = 0; i < n; i++) {
      final t = n <= 1 ? 1.0 : i / (n - 1);
      // As de trás sobem primeiro.
      final up = Curves.easeOutCubic.transform(((rise.value - 0.30 * t) / 0.70).clamp(0.0, 1.0));
      final base = l.base(i) + (scroll?.value ?? 0) * 0.16 * (1 - t);
      final on = d.years[i] == selected;
      final edge = Path();
      for (var c = 0; c < r.columns; c++) {
        final x = c * _Relief.step, y = base - r.high[i][c] * up;
        c == 0 ? edge.moveTo(x, y) : edge.lineTo(x, y);
      }
      final body = Path.from(edge)
        ..lineTo(s.width + 4, s.height)
        ..lineTo(0, s.height)
        ..close();
      final col = mixC(look.far, look.near, math.pow(t, 0.8).toDouble());
      final top = base - 100 * l.k, low = base + 24 * l.k;
      g.drawPath(
        body,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, top),
            Offset(0, low),
            on
                ? [for (final c in [greens.ridge.$1, greens.ridge.$2]) mirror ? mixC(c, look.water, greens.sink) : c]
                : [mixC(col, look.sun, 0.22 * (1 - t * 0.7)), mixC(col, mixC(look.far, look.mist, 0.3), 0.38 * (1 - t))],
          ),
      );
      g.drawPath(
        edge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = on ? 2 : 0.9
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.white.withValues(alpha: mirror ? (on ? 0.16 : 0.10) : (on ? 1 : 0.18 + 0.10 * t)),
      );
      if (mirror) continue;
      // Com a serra subindo os anos se apertam: só o escolhido fica.
      final seen = on ? 1.0 : 1 - smooth(110, 210, scroll?.value ?? 0);
      if (seen <= 0) continue;
      final label = TextPainter(
        text: TextSpan(
          text: '${d.years[i]}',
          style: numStyle(
            (on ? 17 : 14.5) * l.k,
            // Encostas claras (as de longe, de dia) pedem letra escura.
            color: (!on && mixC(col, look.mist, 0.3 * (1 - t)).computeLuminance() > 0.24 ? const Color(0xFF0E3338) : Colors.white).withValues(alpha: seen),
            weight: on ? FontWeight.w700 : FontWeight.w500,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(g, Offset(s.width - 12 * l.k - label.width, base - label.height - 2));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_RangePainter o) => o.r != r || o.selected != selected || o.sky.look != sky.look || o.scroll != scroll || o.greens != greens;
}
