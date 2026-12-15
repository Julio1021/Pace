import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/year_review.dart';
import '../../state/app_state.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';

/// Retrospectiva do ano em "stories": toque à direita avança, à esquerda volta,
/// segure para pausar. A última tela vira uma imagem para compartilhar.
class YearReviewScreen extends StatefulWidget {
  final int year;
  const YearReviewScreen({super.key, required this.year});

  @override
  State<YearReviewScreen> createState() => _YearReviewScreenState();
}

class _Slide {
  final List<Color> colors;
  final Widget Function(YearReview r) build;
  const _Slide(this.colors, this.build);
}

class _YearReviewScreenState extends State<YearReviewScreen> with SingleTickerProviderStateMixin {
  late final YearReview _r;
  late final List<_Slide> _slides;
  int _i = 0;
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(seconds: 7))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
  final _shareKey = GlobalKey();
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    _r = YearReview.compute(widget.year, app.allActivities);
    _slides = _buildSlides(_r);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && motionOn(context)) _t.forward();
    });
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  bool get _last => _i == _slides.length - 1;

  void _next() {
    if (_last) {
      _t.stop();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _i++);
    _restart();
  }

  void _prev() {
    if (_i == 0) {
      _restart();
      return;
    }
    setState(() => _i--);
    _restart();
  }

  void _restart() {
    _t.reset();
    if (!_last && motionOn(context)) _t.forward();
  }

  Future<void> _share() async {
    setState(() => _sharing = true);
    try {
      final b = _shareKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null) return;
      final img = await b.toImage(pixelRatio: 1080 / b.size.width);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/pace_retrospectiva_${_r.year}.png');
      await f.writeAsBytes(data.buffer.asUint8List());
      await SharePlus.instance.share(ShareParams(
        files: [XFile(f.path, mimeType: 'image/png')],
        text: 'Meu ${_r.year} no PACE: ${Fmt.kmUnit(_r.km * 1000, decimals: 0)} em ${_r.runs} corridas!',
      ));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  List<_Slide> _buildSlides(YearReview r) {
    final s = <_Slide>[
      _Slide(const [Color(0xFF0B3D33), Color(0xFF0B0F17)], (r) => _Intro(r: r)),
      _Slide(const [Color(0xFF12B886), Color(0xFF0B4D3B)], (r) => _KmSlide(r: r)),
      _Slide(const [Color(0xFF6D4AE0), Color(0xFF241657)], (r) => _TimeSlide(r: r)),
      _Slide(const [Color(0xFFD9580D), Color(0xFF4A1B05)], (r) => _MonthSlide(r: r)),
      _Slide(const [Color(0xFF1B6FB8), Color(0xFF0B2240)], (r) => _HabitsSlide(r: r)),
      if (r.longest != null) _Slide(const [Color(0xFFC2255C), Color(0xFF3D0A1E)], (r) => _MarksSlide(r: r)),
      if (r.bestStreakWeeks >= 2) _Slide(const [Color(0xFF0EA5A4), Color(0xFF07343A)], (r) => _StreakSlide(r: r)),
      if (r.rides > 0) _Slide(const [Color(0xFF3B5BDB), Color(0xFF141E4D)], (r) => _BikeSlide(r: r)),
      _Slide(const [Color(0xFFF2B705), Color(0xFF5C3B00)], (r) => _TitleSlide(r: r)),
    ];
    s.add(_Slide(const [Color(0xFF111827), Color(0xFF0B0F17)], (r) => const SizedBox()));
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final slide = _slides[_i];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: AnimatedContainer(
          duration: const Duration(milliseconds: 500),
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: slide.colors),
          ),
          child: Stack(
            children: [
              // Toques: esquerda volta, direita avança; segurar pausa.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => d.localPosition.dx < MediaQuery.sizeOf(context).width * 0.3 ? _prev() : _next(),
                  onLongPressStart: (_) => _t.stop(),
                  onLongPressEnd: (_) {
                    if (!_last && motionOn(context)) _t.forward();
                  },
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: !_last,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(26, pad.top + 58, 26, pad.bottom + 26),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 420),
                      switchInCurve: Curves.easeOutCubic,
                      transitionBuilder: (c, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(a), child: c),
                      ),
                      child: KeyedSubtree(
                        key: ValueKey(_i),
                        child: _last ? _finalSlide() : IgnorePointer(child: slide.build(_r)),
                      ),
                    ),
                  ),
                ),
              ),
              // Barrinhas de progresso e fechar
              Positioned(
                top: pad.top + 10,
                left: 12,
                right: 12,
                child: Row(
                  children: [
                    for (var k = 0; k < _slides.length; k++) ...[
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: AnimatedBuilder(
                            animation: _t,
                            builder: (context, _) => LinearProgressIndicator(
                              minHeight: 3,
                              value: k < _i ? 1 : (k == _i ? (_last ? 1 : _t.value) : 0),
                              color: Colors.white,
                              backgroundColor: Colors.white.withValues(alpha: 0.25),
                            ),
                          ),
                        ),
                      ),
                      if (k < _slides.length - 1) const SizedBox(width: 4),
                    ],
                  ],
                ),
              ),
              Positioned(
                top: pad.top + 20,
                right: 4,
                child: IconButton(
                  tooltip: 'Fechar',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _finalSlide() {
    return Column(
      children: [
        const Text('Seu ano em um cartão', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Expanded(
          child: Center(
            child: FittedBox(
              child: RepaintBoundary(key: _shareKey, child: _ShareCard(r: _r)),
            ),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton.icon(
            onPressed: _sharing ? null : _share,
            style: FilledButton.styleFrom(backgroundColor: PaceColors.mintBright, foregroundColor: PaceColors.bgDark),
            icon: const Icon(Icons.ios_share_rounded),
            label: const Text('Compartilhar', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
        ),
        TextButton(
          onPressed: () {
            setState(() => _i = 0);
            _restart();
          },
          child: const Text('Ver de novo', style: TextStyle(color: Colors.white70)),
        ),
      ],
    );
  }
}

// ---------------- Peças comuns ----------------

const _white = Colors.white;
const _soft = Color(0xD9FFFFFF);

class _Kicker extends StatelessWidget {
  final String text;
  const _Kicker(this.text);
  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: const TextStyle(color: _soft, fontWeight: FontWeight.w800, letterSpacing: 1.6, fontSize: 13));
}

class _Big extends StatelessWidget {
  final double value;
  final String Function(double) format;
  final double size;
  final String? unit;
  const _Big({required this.value, required this.format, this.size = 96, this.unit});

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          CountUp(value: value, format: format, style: numStyle(size, color: _white, height: 1), ms: 1400),
          if (unit != null) ...[
            const SizedBox(width: 8),
            Text(unit!, style: TextStyle(color: _soft, fontSize: size * 0.3, fontWeight: FontWeight.w800)),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final String text;
  final double size;
  const _Line(this.text, {this.size = 20});
  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(color: _white, fontSize: size, fontWeight: FontWeight.w700, height: 1.3));
}

class _Bars extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final int highlight;
  const _Bars({required this.values, required this.labels, required this.highlight});

  @override
  Widget build(BuildContext context) {
    final max = values.fold<double>(0, (m, v) => v > m ? v : m);
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: max <= 0 ? 0 : values[i] / max),
                      duration: Duration(milliseconds: motionOn(context) ? 700 + i * 60 : 0),
                      curve: Curves.easeOutCubic,
                      builder: (context, f, _) => Container(
                        height: 4 + 116 * f,
                        decoration: BoxDecoration(
                          color: i == highlight ? _white : _white.withValues(alpha: 0.32),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(labels[i],
                        style: TextStyle(
                            color: i == highlight ? _white : _soft, fontSize: 11, fontWeight: i == highlight ? FontWeight.w900 : FontWeight.w600)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- Telas ----------------

class _Intro extends StatelessWidget {
  final YearReview r;
  const _Intro({required this.r});
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(),
        const Center(child: Guara(pose: GuaraPose.wave, size: 190, waves: 3)),
        const SizedBox(height: 22),
        const _Kicker('Retrospectiva'),
        const SizedBox(height: 6),
        Text('Seu ${r.year}\nno PACE', style: numStyle(54, color: _white, height: 1.02)),
        const SizedBox(height: 14),
        const _Line('Preparei um resumo do seu ano. Bora relembrar?', size: 18),
        const Spacer(),
        const Center(child: Text('Toque para avançar', style: TextStyle(color: _soft, fontWeight: FontWeight.w600))),
      ],
    );
  }
}

class _KmSlide extends StatelessWidget {
  final YearReview r;
  const _KmSlide({required this.r});
  @override
  Widget build(BuildContext context) {
    final vs = r.vsPrev;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const _Kicker('Em quilômetros'),
        const SizedBox(height: 10),
        const _Line('Você correu', size: 26),
        _Big(value: r.km, format: (v) => Fmt.km(v * 1000, decimals: v >= 100 ? 0 : 1), unit: 'km', size: 104),
        const SizedBox(height: 18),
        if (r.marathons >= 1) _Line(_marathonLine(r.marathons)),
        if (vs != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: _white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(999)),
            child: Text(
              vs >= 0
                  ? '${(vs * 100).round()}% a mais que em ${r.year - 1}'
                  : '${(-vs * 100).round()}% a menos que em ${r.year - 1}',
              style: const TextStyle(color: _white, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ],
    );
  }
}

class _TimeSlide extends StatelessWidget {
  final YearReview r;
  const _TimeSlide({required this.r});
  @override
  Widget build(BuildContext context) {
    final hours = r.movingSec / 3600;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const _Kicker('Tempo dedicado'),
        const SizedBox(height: 10),
        _Big(value: hours, format: (v) => Fmt.integer(v), unit: hours.round() == 1 ? 'hora' : 'horas', size: 104),
        const _Line('correndo, em', size: 22),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(child: _Stat(value: '${r.runs}', label: r.runs == 1 ? 'corrida' : 'corridas')),
            Expanded(child: _Stat(value: '${r.activeDays}', label: r.activeDays == 1 ? 'dia ativo' : 'dias ativos')),
          ],
        ),
        if (r.calories > 0) ...[
          const SizedBox(height: 18),
          _Line('E queimou cerca de ${Fmt.integer(r.calories)} kcal pelo caminho.', size: 18),
        ],
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  const _Stat({required this.value, required this.label});
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: numStyle(44, color: _white, height: 1)),
          Text(label, style: const TextStyle(color: _soft, fontWeight: FontWeight.w700, fontSize: 15)),
        ],
      );
}

class _MonthSlide extends StatelessWidget {
  final YearReview r;
  const _MonthSlide({required this.r});
  @override
  Widget build(BuildContext context) {
    final m = r.bestMonth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const _Kicker('Seu mês mais forte'),
        const SizedBox(height: 10),
        Text(YearReview.months[m][0].toUpperCase() + YearReview.months[m].substring(1), style: numStyle(64, color: _white, height: 1)),
        const SizedBox(height: 6),
        _Line('${Fmt.km(r.kmByMonth[m] * 1000, decimals: 1)} km só nesse mês.', size: 20),
        const SizedBox(height: 30),
        _Bars(
          values: r.kmByMonth,
          labels: const ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'],
          highlight: m,
        ),
      ],
    );
  }
}

class _HabitsSlide extends StatelessWidget {
  final YearReview r;
  const _HabitsSlide({required this.r});
  @override
  Widget build(BuildContext context) {
    final d = r.favoriteWeekday;
    final part = r.favoriteDayPart;
    final day = YearReview.weekdays[d];
    final article = d >= 5 ? 'o' : 'a';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const _Kicker('Seus hábitos'),
        const SizedBox(height: 10),
        _Line('Seu dia favorito é $article', size: 22),
        Text(day[0].toUpperCase() + day.substring(1), style: numStyle(60, color: _white, height: 1.05)),
        const SizedBox(height: 8),
        _Line('e você prefere correr de ${YearReview.dayParts[part]}.', size: 20),
        const SizedBox(height: 30),
        _Bars(
          values: [for (final v in r.byWeekday) v.toDouble()],
          labels: const ['S', 'T', 'Q', 'Q', 'S', 'S', 'D'],
          highlight: d,
        ),
      ],
    );
  }
}

class _MarksSlide extends StatelessWidget {
  final YearReview r;
  const _MarksSlide({required this.r});
  @override
  Widget build(BuildContext context) {
    final l = r.longest!;
    final f = r.fastest;
    // Pão de Açúcar tem 396 m: uma comparação divertida para a subida acumulada.
    final sugar = r.elevGain / 396;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const _Kicker('Seus marcos'),
        const SizedBox(height: 16),
        _Mark(icon: Icons.straighten_rounded, title: 'Corrida mais longa', value: Fmt.kmUnit(l.distanceM), sub: Fmt.date(l.start)),
        if (f != null)
          _Mark(
            icon: Icons.bolt_rounded,
            title: 'Mais rápida (5 km ou mais)',
            value: '${Fmt.pace(f.paceSecPerKm)} /km',
            sub: '${Fmt.kmUnit(f.distanceM)} · ${Fmt.date(f.start)}',
          ),
        if (r.elevGain >= 100)
          _Mark(
            icon: Icons.terrain_rounded,
            title: 'Subida acumulada',
            value: '${Fmt.integer(r.elevGain)} m',
            sub: sugar >= 1 ? '≈ ${Fmt.integer(sugar)}× o Pão de Açúcar' : 'Cada ladeira contou',
          ),
      ],
    );
  }
}

class _Mark extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String sub;
  const _Mark({required this.icon, required this.title, required this.value, required this.sub});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: _white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(16)),
              child: Icon(icon, color: _white, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(color: _soft, fontWeight: FontWeight.w700)),
                  Text(value, style: numStyle(30, color: _white, height: 1.1)),
                  Text(sub, style: const TextStyle(color: _soft, fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
      );
}

class _StreakSlide extends StatelessWidget {
  final YearReview r;
  const _StreakSlide({required this.r});
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const _Kicker('Constância'),
        const SizedBox(height: 10),
        _Big(value: r.bestStreakWeeks.toDouble(), format: (v) => Fmt.integer(v), unit: 'semanas', size: 110),
        const _Line('seguidas sem deixar de correr. Isso é disciplina!', size: 22),
      ],
    );
  }
}

class _BikeSlide extends StatelessWidget {
  final YearReview r;
  const _BikeSlide({required this.r});
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const _Kicker('E no pedal'),
        const SizedBox(height: 10),
        const Icon(Icons.directions_bike_rounded, color: _white, size: 56),
        const SizedBox(height: 10),
        _Big(value: r.rideKm, format: (v) => Fmt.km(v * 1000, decimals: v >= 100 ? 0 : 1), unit: 'km', size: 96),
        _Line('em ${r.rides} ${r.rides == 1 ? 'pedal' : 'pedais'}.', size: 22),
      ],
    );
  }
}

class _TitleSlide extends StatelessWidget {
  final YearReview r;
  const _TitleSlide({required this.r});
  @override
  Widget build(BuildContext context) {
    final t = r.title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(),
        const Center(child: Guara(pose: GuaraPose.celebrate, size: 180)),
        const SizedBox(height: 20),
        _Kicker('Seu título de ${r.year}'),
        const SizedBox(height: 8),
        Text(t.name, style: numStyle(46, color: _white, height: 1.05)),
        const SizedBox(height: 10),
        _Line(t.why, size: 19),
        const Spacer(),
      ],
    );
  }
}

/// Cartão final, em formato de story (9:16), para compartilhar.
/// "É como correr quase 2 maratonas." — arredonda de um jeito que soa natural.
String _marathonLine(double m) {
  final whole = m.floor();
  final frac = m - whole;
  if (frac >= 0.7) return 'É como correr quase ${whole + 1} maratonas.';
  if (frac >= 0.25) return 'É como correr mais de $whole ${whole == 1 ? 'maratona' : 'maratonas'}.';
  return whole == 1 ? 'É como correr uma maratona inteira.' : 'É como correr $whole maratonas inteiras.';
}

/// Barrinhas dos 12 meses para o cartão de compartilhar.
class _CardMonths extends StatelessWidget {
  final List<double> km;
  final int best;
  const _CardMonths({required this.km, required this.best});

  @override
  Widget build(BuildContext context) {
    final max = km.fold<double>(0, (m, v) => v > m ? v : m);
    const letters = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
    return SizedBox(
      height: 120,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 12; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      height: max <= 0 ? 4 : 4 + 92 * (km[i] / max),
                      decoration: BoxDecoration(
                        color: i == best ? _white : _white.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(letters[i], style: TextStyle(color: i == best ? _white : _soft, fontSize: 11, fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ShareCard extends StatelessWidget {
  final YearReview r;
  const _ShareCard({required this.r});

  @override
  Widget build(BuildContext context) {
    final t = r.title;
    Widget row(String v, String l) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: numStyle(30, color: _white, height: 1))),
              Text(l, style: const TextStyle(color: _soft, fontSize: 13, fontWeight: FontWeight.w700)),
            ],
          ),
        );
    return Container(
      width: 360,
      height: 640,
      padding: const EdgeInsets.fromLTRB(28, 30, 28, 26),
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(28)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF12B886), Color(0xFF0B4D3B), Color(0xFF0B0F17)],
          stops: [0, 0.55, 1],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('PACE', style: numStyle(20, color: _white).copyWith(letterSpacing: 4)),
              const Spacer(),
              Text('${r.year}', style: numStyle(20, color: _soft)),
            ],
          ),
          const Spacer(),
          _CardMonths(km: r.kmByMonth, best: r.bestMonth),
          const SizedBox(height: 22),
          const _Kicker('Meu ano em corridas'),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(Fmt.km(r.km * 1000, decimals: r.km >= 100 ? 0 : 1), style: numStyle(84, color: _white, height: 1)),
                const SizedBox(width: 6),
                const Text('km', style: TextStyle(color: _soft, fontSize: 26, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(children: [row('${r.runs}', 'corridas'), row(Fmt.integer(r.movingSec / 3600), 'horas'), row('${r.activeDays}', 'dias ativos')]),
          const SizedBox(height: 16),
          Row(children: [
            row(r.fastest == null ? '—' : Fmt.pace(r.fastest!.paceSecPerKm), 'melhor pace'),
            row(r.longest == null ? '—' : Fmt.km(r.longest!.distanceM, decimals: 1), 'maior (km)'),
            row(YearReview.months[r.bestMonth].substring(0, 3), 'melhor mês'),
          ]),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: _white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(18)),
            child: Row(
              children: [
                const Guara(pose: GuaraPose.celebrate, size: 64),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Meu título', style: TextStyle(color: _soft, fontSize: 12, fontWeight: FontWeight.w700)),
                      Text(t.name, style: const TextStyle(color: _white, fontSize: 18, fontWeight: FontWeight.w900)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ano padrão da retrospectiva: o atual a partir de novembro; antes disso, o anterior.
int defaultReviewYear(DateTime now, List<int> years) {
  final y = now.month >= 11 ? now.year : now.year - 1;
  if (years.contains(y)) return y;
  return years.isEmpty ? now.year : years.first;
}

/// Cartão de entrada da retrospectiva (Início e Evolução).
class YearReviewBanner extends StatelessWidget {
  final int year;
  final List<int> otherYears;
  const YearReviewBanner({super.key, required this.year, this.otherYears = const []});

  void _open(BuildContext context, int y) =>
      Navigator.push(context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => YearReviewScreen(year: y)));

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Abrir a retrospectiva $year',
      child: GestureDetector(
        onTap: () => _open(context, year),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF6D4AE0), Color(0xFFC2255C), Color(0xFFD9580D)],
            ),
            boxShadow: [BoxShadow(color: const Color(0xFFC2255C).withValues(alpha: 0.3), blurRadius: 18, offset: const Offset(0, 8))],
          ),
          child: Row(
            children: [
              const Guara(pose: GuaraPose.celebrate, size: 58),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Retrospectiva $year', style: numStyle(19, color: Colors.white)),
                    const Text('Seu ano em corridas, com título e cartão para compartilhar',
                        style: TextStyle(color: Color(0xE6FFFFFF), fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              if (otherYears.isNotEmpty)
                PopupMenuButton<int>(
                  tooltip: 'Outros anos',
                  icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                  onSelected: (y) => _open(context, y),
                  itemBuilder: (_) => [for (final y in otherYears) PopupMenuItem(value: y, child: Text('Retrospectiva $y'))],
                )
              else
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}
