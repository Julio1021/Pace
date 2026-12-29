import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/route_profile.dart';
import '../../domain/year_review.dart';
import '../../domain/year_story.dart';
import '../../state/app_state.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import '../widgets/settings.dart';
import '../world/place_scene.dart';
import '../world/scenery.dart';
import '../world/sculpture.dart';
import '../world/sky_now.dart';
import '../world/trail.dart';
import '../world/world_paint.dart';
import '../world/world_scene.dart';
import '../world/year_stage.dart';

/// Retrospectiva: o ano contado num dia só, do amanhecer à noite. Cada parte
/// tem um desenho feito com os seus dados. Toque à direita avança, à esquerda
/// volta, segurar pausa; a última vira uma imagem para compartilhar.
class YearReviewScreen extends StatefulWidget {
  final int year;
  const YearReviewScreen({super.key, required this.year});

  @override
  State<YearReviewScreen> createState() => _YearReviewScreenState();
}

/// Uma parte: o texto no céu e o desenho embaixo.
class _Part {
  final Widget text;
  final YearArt Function(Animation<double> anim, Greens greens)? art;
  final Widget? widget;
  final bool road;
  final int seconds;
  const _Part({required this.text, this.art, this.widget, this.road = false, this.seconds = 7});
}

class _YearReviewScreenState extends State<YearReviewScreen> with TickerProviderStateMixin {
  late final YearStory _s;
  late final List<_Part> _parts;
  int _i = 0;
  late final AnimationController _t = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
  late final AnimationController _art = AnimationController(vsync: this, duration: const Duration(milliseconds: 2100));
  late final AnimationController _day = AnimationController.unbounded(vsync: this, value: 0);
  final _shareKey = GlobalKey();
  final _still = ValueNotifier<bool>(false);
  final _end = ValueNotifier<double>(1);
  RouteProfile? _longest;
  bool _sharing = false;
  bool _started = false;

  static const _horizon = 0.62;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    _s = YearStory.of(widget.year, app.allActivities);
    _parts = _build(_s);
    _loadLongest(app);
  }

  /// A corrida mais longa do ano, para virar maquete.
  Future<void> _loadLongest(AppState app) async {
    final id = _s.review.longest?.id;
    if (id == null) return;
    final b = await app.db.getBundle(id);
    if (mounted && b != null) setState(() => _longest = RouteProfile.of(b.points));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _restart();
  }

  @override
  void dispose() {
    _t.dispose();
    _art.dispose();
    _day.dispose();
    _still.dispose();
    _end.dispose();
    super.dispose();
  }

  bool get _last => _i == _parts.length;
  int get _count => _parts.length + 1;

  /// O gramado no dia inteiro, a estrada nas horas em que ela aparece e a serra
  /// do cartão final.
  late final List<String> _scenery = [
    ...DayPainter.hours('gramado', 0, 1),
    ...DayPainter.hours('fundo', _CardPainter.moment, _CardPainter.moment),
    for (final (i, p) in _parts.indexed)
      if (p.road) ...DayPainter.hours(Place.road.image, (i - 1) / (_count - 1), (i + 1) / (_count - 1)),
  ];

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
    if (_i > 0) setState(() => _i--);
    _restart();
  }

  void _restart() {
    final motion = motionOn(context);
    final to = _i / (_count - 1);
    if (motion) {
      _day.animateTo(to, duration: Duration(milliseconds: (_day.value - to).abs() < 1.5 / _count ? 1300 : 2200), curve: Curves.easeInOutCubic);
      _art.forward(from: 0);
    } else {
      _day.value = to;
      _art.value = 1;
    }
    _t.reset();
    if (!_last) _t.duration = Duration(seconds: _parts[_i].seconds);
    if (!_last && motion) _t.forward();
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
      final r = _s.review;
      final f = File('${dir.path}/pace_retrospectiva_${r.year}.png');
      await f.writeAsBytes(data.buffer.asUint8List());
      await SharePlus.instance.share(ShareParams(
        files: [XFile(f.path, mimeType: 'image/png')],
        text: 'Meu ${r.year} no PACE: ${Fmt.kmUnit(r.km * 1000, decimals: 0)} em ${r.runs} corridas!',
      ));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  // ---------------- Partes ----------------

  List<_Part> _build(YearStory s) {
    final r = s.review;
    final hours = r.movingSec / 3600;
    final vs = r.vsPrev;
    final m = YearReview.months[r.bestMonth];
    final wd = r.favoriteWeekday;
    final day = YearReview.weekdays[wd];
    final f = r.fastest;
    return [
      _Part(
        seconds: 6,
        text: const _Say(before: null, title: 'Retrospectiva', after: 'O seu ano, corrida a corrida, contado num dia só.'),
        art: (a, k) => CoverArt(s, a, k),
      ),
      if (r.runs > 0) ...[
        _Part(
          text: _Say(
            before: 'Você correu',
            value: r.km,
            format: (v) => Fmt.km(v * 1000, decimals: r.km >= 100 ? 0 : 1),
            unit: 'km',
            after: [
              if (r.marathons >= 1) _marathonLine(r.marathons),
              if (vs != null) vs >= 0 ? 'Foram ${(vs * 100).round()}% a mais que em ${r.year - 1}.' : 'Em ${r.year - 1} tinham sido ${Fmt.integer(r.prevYearKm!)} km.',
            ].join(' '),
          ),
          art: r.marathons >= 1 ? (a, k) => FlagsArt(s, a, k) : null,
          widget: r.marathons >= 1 ? null : const _Runner(),
        ),
        _Part(
          text: _Say(
            before: 'Saiu para correr em',
            value: r.activeDays.toDouble(),
            format: Fmt.integer,
            unit: r.activeDays == 1 ? 'dia' : 'dias',
            after: '${Fmt.integer(r.runs)} ${r.runs == 1 ? 'corrida' : 'corridas'} e ${Fmt.integer(hours)} ${hours.round() == 1 ? 'hora' : 'horas'} na rua. Cada ponto aceso é um dia.',
          ),
          art: (a, k) => DaysArt(s, a, k),
        ),
        _Part(
          text: _Say(
            before: 'O seu pico foi em',
            title: m,
            after: '${Fmt.km(r.kmByMonth[r.bestMonth] * 1000, decimals: 0)} km só nesse mês.',
          ),
          art: (a, k) => MonthArt(s, a, k),
        ),
        _Part(
          text: _Say(
            before: 'O dia que mais correu foi',
            title: day,
            after: 'Quase sempre de ${YearReview.dayParts[r.favoriteDayPart]}.',
          ),
          art: (a, k) => AvenueArt(s, a, k),
        ),
        if (r.longest != null)
          _Part(
            seconds: 9,
            text: _Say(
              before: 'A mais longa teve',
              value: r.longest!.distanceM / 1000,
              format: (v) => Fmt.km(v * 1000, decimals: 1),
              unit: 'km',
              after: [
                'Foi em ${_dayOf(r.longest!.start)}.',
                if (f != null) 'E a mais rápida saiu a ${Fmt.pace(f.paceSecPerKm)} por km, em ${_dayOf(f.start)}.',
              ].join(' '),
            ),
            widget: const _Longest(),
          ),
        if (r.bestStreakWeeks >= 2)
          _Part(
            text: _Say(
              before: 'Sem falhar nenhuma, foram',
              value: r.bestStreakWeeks.toDouble(),
              format: Fmt.integer,
              unit: 'semanas',
              after: 'seguidas correndo pelo menos uma vez.',
            ),
            art: (a, k) => StreakArt(s, a, k),
          ),
      ],
      if (r.rides > 0)
        _Part(
          road: true,
          text: _Say(
            before: 'E no pedal',
            value: r.rideKm,
            format: (v) => Fmt.km(v * 1000, decimals: r.rideKm >= 100 ? 0 : 1),
            unit: 'km',
            after: 'em ${Fmt.integer(r.rides)} ${r.rides == 1 ? 'pedal' : 'pedais'}.',
          ),
        ),
      _Part(
        seconds: 8,
        text: _Say(before: 'O seu título de ${r.year}', title: r.title.name, after: r.title.why),
        art: (a, k) => PodiumArt(s, a, k),
      ),
    ];
  }

  static String _dayOf(DateTime utc) {
    final d = utc.toLocal();
    return '${d.day} de ${Fmt.month(d)}';
  }

  // ---------------- Tela ----------------

  Widget _sky(SkyPart part) => Positioned.fill(
        child: AnimatedBuilder(
          animation: _day,
          builder: (context, _) => LayoutBuilder(
            builder: (context, c) => LivingSky(info: DayPainter.skyAt(_day.value), horizon: c.maxHeight * _horizon, top: c.maxHeight * 0.40, part: part),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final part = _last ? null : _parts[_i];
    final fade = motionOn(context) ? const Duration(milliseconds: 380) : Duration.zero;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBars(lightStatus: true, nav: PaceColors.bgDark),
      child: Scaffold(
        backgroundColor: PaceColors.bgDark,
        body: Stack(
          children: [
            Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: DayPainter(_day, _horizon)))),
            // Nuvens e aves passam abaixo do texto, atrás da serra.
            _sky(SkyPart.back),
            Positioned.fill(
              child: SceneryBuilder(
                names: _scenery,
                builder: (context, ready) => Rise(
                  on: ready,
                  child: RepaintBoundary(child: CustomPaint(painter: DayPainter(_day, _horizon, land: true, road: part?.road ?? false), isComplex: true)),
                ),
              ),
            ),
            _sky(SkyPart.front),
            if (part != null)
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: fade,
                  child: KeyedSubtree(
                    key: ValueKey(_i),
                    child: part.widget == null
                        ? CustomPaint(size: Size.infinite, painter: part.art?.call(_art, Pal.of(context).greens))
                        : (part.widget is _Longest ? _sculpture() : part.widget!),
                  ),
                ),
              ),
            // Toques: esquerda volta, direita avança; segurar pausa.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapUp: _last ? null : (d) => d.localPosition.dx < MediaQuery.sizeOf(context).width * 0.3 ? _prev() : _next(),
                onLongPressStart: (_) => _t.stop(),
                onLongPressEnd: (_) {
                  if (!_last && motionOn(context)) _t.forward();
                },
              ),
            ),
            if (part != null)
              Positioned(
                left: 22,
                right: 22,
                top: pad.top + 66,
                child: IgnorePointer(
                  child: AnimatedSwitcher(
                    duration: fade,
                    layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topLeft, children: [...prev, if (cur != null) cur]),
                    child: KeyedSubtree(key: ValueKey(_i), child: part.text),
                  ),
                ),
              )
            else
              Positioned.fill(child: _final(pad)),
            _progress(pad),
          ],
        ),
      ),
    );
  }

  Widget _progress(EdgeInsets pad) => Positioned(
        top: pad.top + 10,
        left: 16,
        right: 6,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                label: 'Parte ${_i + 1} de $_count',
                child: AnimatedBuilder(
                  animation: _t,
                  builder: (context, _) => Row(
                    children: [
                      for (var k = 0; k < _count; k++) ...[
                        if (k > 0) const SizedBox(width: 5),
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: const Color(0x4DFFFFFF), borderRadius: BorderRadius.circular(3)),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: k < _i ? 1 : (k == _i ? (_last ? 1 : _t.value) : 0),
                                child: Container(height: 5, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(3))),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            IconButton(tooltip: 'Fechar', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: Colors.white)),
          ],
        ),
      );

  Widget _sculpture() {
    final p = _longest;
    return LayoutBuilder(builder: (context, c) {
      return Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: c.maxHeight * 0.03,
            height: c.maxWidth * 0.98,
            child: p == null
                ? const Align(alignment: Alignment(0, 0.6), child: Guara(pose: GuaraPose.celebrate, size: 200))
                : RouteSculpture(profile: p, cursor: _end, running: _still, celebrate: true),
          ),
        ],
      );
    });
  }

  Widget _final(EdgeInsets pad) => Padding(
        padding: EdgeInsets.fromLTRB(20, pad.top + 60, 20, pad.bottom + 14),
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: FittedBox(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.sheet),
                    child: RepaintBoundary(key: _shareKey, child: _ShareCard(s: _s)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: GemButton(
                onPressed: _sharing ? null : _share,
                style: gemStyle(Pal.of(context).greens.bright),
                child: Text(_sharing ? 'Preparando a imagem' : 'Compartilhar o meu ano'),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: () {
                setState(() => _i = 0);
                _restart();
              },
              child: const Text('Ver de novo'),
            ),
          ],
        ),
      );
}

/// Lugar da maquete da corrida mais longa (montada na tela, que tem os pontos).
class _Longest extends StatelessWidget {
  const _Longest();

  @override
  Widget build(BuildContext context) => const SizedBox();
}

/// O Guará correndo no gramado (ano com menos de uma maratona).
class _Runner extends StatelessWidget {
  const _Runner();

  @override
  Widget build(BuildContext context) => const Align(alignment: Alignment(0, 0.78), child: Guara(pose: GuaraPose.run, size: 210));
}

/// O que é dito em cada parte: uma linha, o número (ou um nome) e o resto.
class _Say extends StatelessWidget {
  final String? before, title, unit, after;
  final double? value;
  final String Function(double)? format;
  const _Say({required this.before, this.title, this.value, this.format, this.unit, this.after});

  @override
  Widget build(BuildContext context) {
    final v = value, t = title;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (before != null) Text(before!, style: const TextStyle(fontSize: 21, height: 1.25, fontWeight: FontWeight.w600, color: Colors.white)),
          if (v != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  CountUp(value: v, format: format!, style: numStyle(136, color: Colors.white, height: 1), ms: 1500),
                  if (unit != null) ...[
                    const SizedBox(width: 10),
                    Text(unit!, style: wideStyle(28, color: Colors.white)),
                  ],
                ],
              ),
            ),
          if (t != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 6),
              child: t.length <= 14
                  ? FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(Fmt.cap(t), style: wideStyle(58, color: Colors.white, height: 1.1)))
                  : Text(Fmt.cap(t), style: wideStyle(43, color: Colors.white, height: 1.06)),
            ),
          if (after != null && after!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(after!, style: const TextStyle(fontSize: 19, height: 1.42, fontWeight: FontWeight.w600, color: Colors.white)),
          ],
        ],
      ),
    );
  }
}

/// "É como correr quase 2 maratonas." Arredonda de um jeito que soa natural.
String _marathonLine(double m) {
  final whole = m.floor();
  final frac = m - whole;
  if (frac >= 0.7) return 'É como correr quase ${whole + 1} maratonas.';
  if (frac >= 0.25) return 'É como correr mais de $whole ${whole == 1 ? 'maratona' : 'maratonas'}.';
  return whole == 1 ? 'É como correr uma maratona inteira.' : 'É como correr $whole maratonas inteiras.';
}

/// Cartão final, em formato de story (9:16), para compartilhar.
class _ShareCard extends StatelessWidget {
  final YearStory s;
  const _ShareCard({required this.s});

  @override
  Widget build(BuildContext context) {
    final r = s.review;
    Widget fig(String v, String l) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v, style: numStyle(34, color: Colors.white, height: 1.05))),
              Text(l, style: const TextStyle(color: Color(0xFFD5EDE3), fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w600)),
            ],
          ),
        );
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: 360,
        height: 640,
        child: Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _CardPainter(s, Pal.of(context).greens))),
            Positioned(
              left: 24,
              right: 24,
              top: 24,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [Text('PACE', style: wideStyle(17, color: Colors.white)), const Spacer(), Text('${r.year}', style: numStyle(22, color: Colors.white, height: 1))]),
                  const SizedBox(height: 16),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(Fmt.km(r.km * 1000, decimals: r.km >= 100 ? 0 : 1), style: numStyle(122, color: Colors.white, height: 0.94)),
                        const SizedBox(width: 8),
                        Text('km', style: wideStyle(25, color: Colors.white)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('Meu título: ${r.title.name.toLowerCase()}', style: const TextStyle(color: Colors.white, fontSize: 17, height: 1.3, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            Positioned(
              left: 24,
              right: 14,
              bottom: 26,
              child: Column(
                children: [
                  Row(
                    children: [
                      fig(Fmt.integer(r.runs), r.runs == 1 ? 'corrida' : 'corridas'),
                      fig(Fmt.integer(r.movingSec / 3600), 'horas'),
                      fig(Fmt.integer(r.activeDays), r.activeDays == 1 ? 'dia' : 'dias'),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      fig(r.fastest == null ? '–' : Fmt.pace(r.fastest!.paceSecPerKm), 'por km, na melhor'),
                      fig(r.longest == null ? '–' : Fmt.km(r.longest!.distanceM, decimals: 1), 'km na mais longa'),
                      fig(Fmt.cap(YearReview.months[r.bestMonth].substring(0, 3)), 'melhor mês'),
                    ],
                  ),
                ],
              ),
            ),
            Positioned(right: 18, top: 334, child: Guara(pose: GuaraPose.celebrate, size: 112, shadow: false)),
          ],
        ),
      ),
    );
  }
}

/// Fundo do cartão: céu do fim de tarde e a montanha do ano.
class _CardPainter extends CustomPainter {
  /// Hora do dia do cartão: o sol acabou de se pôr.
  static const moment = 0.89;
  final YearStory s;
  final Greens greens;
  _CardPainter(this.s, this.greens);

  @override
  void paint(Canvas g, Size z) {
    final sky = DayPainter.skyAt(moment);
    paintSky(g, z, z.height * 0.70, sky);
    paintClouds(g, z, z.height * 0.70, sky, 6.5, top: z.height * 0.33);
    paintRange(g, z, z.height * 0.70, sky);
    final base = z.height * 0.735;
    YearPeak(s, width: z.width, base: base, bottom: z.height, amp: 158).paint(g, base, 158, greens);
    g.drawRect(Rect.fromLTWH(0, base, z.width, z.height - base), Paint()..color = greens.ground);
  }

  @override
  bool shouldRepaint(_CardPainter o) => o.s != s || o.greens != greens;
}

/// Ano padrão da retrospectiva: o atual a partir de novembro; antes disso, o anterior.
int defaultReviewYear(DateTime now, List<int> years) {
  final y = now.month >= 11 ? now.year : now.year - 1;
  if (years.contains(y)) return y;
  return years.isEmpty ? now.year : years.first;
}

/// Entrada da retrospectiva (Início e Evolução): o ano nascendo atrás da
/// montanha que ele formou.
class YearReviewBanner extends StatelessWidget {
  final int year;
  final List<int> otherYears;
  const YearReviewBanner({super.key, required this.year, this.otherYears = const []});

  void _open(BuildContext context, int y) =>
      Navigator.push(context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => YearReviewScreen(year: y)));

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final sky = skyNow(app, DateTime.now()).sky;
    final story = YearStory.of(year, app.allActivities);
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    final p = Pal.of(context);
    return Semantics(
      button: true,
      label: 'Abrir a retrospectiva $year',
      // A imagem emoldurada por uma lâmina de vidro.
      child: GlassPiece(
        spec: GlassSpec(GlassKind.pane, tone: p.tone),
        padding: const EdgeInsets.all(4),
        onTap: () => _open(context, year),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.panel - 4),
          child: SizedBox(
            height: 116 + 36 * k,
            child: Stack(
              children: [
                Positioned.fill(
                  child: StillScene(
                    sceneKey: (skyKey(sky), year, app.allActivities.length, p.greens),
                    paint: (g, s) {
                      final base = s.height * 0.90, amp = s.height * 0.46;
                      paintSky(g, s, s.height * 0.95, sky, body: Offset(s.width * 0.50, s.height * 0.64), weight: 0.44);
                      // O ano cabe no que sobra ao lado do título.
                      final tp = TextPainter(text: TextSpan(text: '$year', style: numStyle(100, color: Colors.white, height: 0.8)), textDirection: TextDirection.ltr)..layout();
                      final q = math.min(s.height * 0.0068, (s.width - 216) / tp.width);
                      g.save();
                      g.translate(s.width - tp.width * q - 16, base - amp * 0.46 - tp.height * q);
                      g.scale(q);
                      tp.paint(g, Offset.zero);
                      g.restore();
                      tp.dispose();
                      YearPeak(story, width: s.width, base: base, bottom: s.height, amp: amp).paint(g, base, amp, p.greens);
                    },
                  ),
                ),
                Positioned(
                  left: 18,
                  top: 15,
                  width: 172,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(fit: BoxFit.scaleDown, child: Text('Retrospectiva', style: wideStyle(21, color: Colors.white))),
                      const SizedBox(height: 2),
                      const Text('Seu ano num minuto', style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: Colors.white)),
                    ],
                  ),
                ),
                if (otherYears.isNotEmpty)
                  Positioned(
                    right: 6,
                    bottom: 4,
                    child: TextButton(
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                      onPressed: () async {
                        final v = await pickChoice<int>(
                          context,
                          title: 'Retrospectiva de qual ano?',
                          value: year,
                          options: [for (final y in [year, ...otherYears]..sort((a, b) => b - a)) (value: y, label: '$y', hint: null)],
                        );
                        if (v != null && context.mounted) _open(context, v.value);
                      },
                      child: const Text('Outros anos'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
