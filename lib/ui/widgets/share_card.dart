import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/exporters.dart';
import '../../domain/models.dart';
import '../../domain/route_profile.dart';
import '../../state/app_state.dart';
import '../world/scenery.dart';
import '../world/sculpture.dart';
import '../world/sky.dart';
import '../world/trail.dart';
import '../world/trail_scene.dart';
import '../world/world_paint.dart';
import 'guara.dart';
import 'pace_ui.dart';
import 'settings.dart';

enum ShareStyle { night, sunset, mint, sticker }

extension ShareStyleX on ShareStyle {
  String get label => switch (this) {
        ShareStyle.night => 'Maquete',
        ShareStyle.sunset => 'Paisagem',
        ShareStyle.mint => 'Cartaz',
        ShareStyle.sticker => 'Adesivo',
      };

  /// Fundo transparente: para colar por cima de uma foto (Stories).
  bool get transparent => this == ShareStyle.sticker;
}

enum ShareFormat { post, story }

/// Imagem do treino para compartilhar. Quatro composições: a maquete do
/// percurso, a paisagem na hora do treino, um cartaz e um adesivo sem fundo.
class ShareCard extends StatelessWidget {
  final Activity activity;
  final ShareStyle style;
  final ShareFormat format;
  final bool showGuara;
  final String? highlight; // ex.: "Novo recorde: 5 km"

  /// Pontos com altitude e ritmo (para a maquete); nulo enquanto carrega ou
  /// quando o treino não tem trajeto.
  final RouteProfile? profile;

  const ShareCard({
    super.key,
    required this.activity,
    this.style = ShareStyle.night,
    this.format = ShareFormat.post,
    this.showGuara = true,
    this.highlight,
    this.profile,
  });

  static const width = 360.0;
  double get height => format == ShareFormat.post ? 450 : 640;
  bool get _story => format == ShareFormat.story;

  static final _end = ValueNotifier<double>(1);
  static final _still = ValueNotifier<bool>(false);

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
        child: SizedBox(
          width: width,
          height: height,
          child: ClipRect(
            child: switch (style) {
              ShareStyle.night => _model(),
              ShareStyle.sunset => _landscape(Pal.of(context).greens),
              ShareStyle.mint => _poster(Pal.of(context).greens),
              ShareStyle.sticker => _sticker(Pal.of(context).greens),
            },
          ),
        ),
      );

  // ---------------- Peças ----------------

  Widget _brand(Color ink, Color soft, {List<Shadow>? shadows}) => Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text('PACE', style: wideStyle(17, color: ink).copyWith(shadows: shadows)),
          const Spacer(),
          Text('${Fmt.date(activity.start)}, ${Fmt.time(activity.start)}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: soft, shadows: shadows)),
        ],
      );

  Widget _km(double size, Color ink, Color soft, {List<Shadow>? shadows}) => Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(Fmt.km(activity.distanceM), style: numStyle(size, color: ink, height: 0.95).copyWith(shadows: shadows)),
          const SizedBox(width: 6),
          Text('km', style: TextStyle(fontSize: size * 0.22, fontWeight: FontWeight.w600, color: soft, shadows: shadows)),
        ],
      );

  Widget _side(Color ink, Color soft, {List<Shadow>? shadows, double size = 29}) {
    final a = activity;
    Widget line(String v, String l) => Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(v, style: numStyle(size, color: ink, height: 1.12).copyWith(shadows: shadows)),
            const SizedBox(width: 5),
            Text(l, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: soft, shadows: shadows)),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        line(Fmt.duration(a.movingSec), 'tempo'),
        a.isBike ? line(Fmt.kmh(a.kmh), 'km/h') : line(Fmt.pace(a.paceSecPerKm), 'por km'),
      ],
    );
  }

  Widget _record() => Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
        decoration: BoxDecoration(color: PaceColors.gold, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.emoji_events_rounded, size: 17, color: Color(0xFF4A2F00)),
            const SizedBox(width: 6),
            Text(highlight!, style: const TextStyle(fontSize: 13.5, height: 1.1, fontWeight: FontWeight.w700, color: Color(0xFF4A2F00))),
          ],
        ),
      );

  // ---------------- Maquete ----------------

  Widget _model() {
    const soft = Color(0xFFB5CBC2);
    final p = profile;
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment(0, -0.1), radius: 0.95, colors: [Color(0xFF1A5142), PaceColors.bgDark])),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            // Com a etiqueta de recorde, a maquete desce para as placas não encostarem nela.
            top: _story ? 104 : (highlight == null ? 30 : 43),
            height: _story ? 356 : (highlight == null ? 296 : 290),
            child: p == null
                ? Center(child: showGuara ? Guara(pose: GuaraPose.run, size: _story ? 230 : 190) : const SizedBox())
                : RouteSculpture(profile: p, cursor: _end, running: _still, celebrate: showGuara, guara: showGuara),
          ),
          Positioned(left: 24, right: 24, top: _story ? 44 : 20, child: _brand(Colors.white, soft)),
          if (highlight != null) Positioned(left: 24, top: _story ? 78 : 50, child: _record()),
          Positioned(
            left: 24,
            right: 24,
            bottom: _story ? 58 : 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _km(_story ? 104 : 90, Colors.white, soft),
                      const SizedBox(width: 18),
                      Padding(padding: const EdgeInsets.only(bottom: 8), child: _side(Colors.white, soft)),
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

  // ---------------- Paisagem ----------------

  Widget _landscape(Greens greens) {
    final pts = activity.previewPoints;
    final at = pts.isEmpty ? null : pts.first;
    final sky = SkyInfo.at(activity.start.toLocal(), lat: at?[0] ?? SkyInfo.defaultLat, lon: at?[1] ?? SkyInfo.defaultLon);
    final horizon = height * 0.70, ground = horizon + 46;
    final top = _story ? 214.0 : 148.0;
    const soft = Color(0xF2FFFFFF);
    return Stack(
      children: [
        Positioned.fill(
          child: SceneryBuilder(
            names: [...scenesFor(sky, Trail.places(1950, 420)), ...Scenery.clouds],
            builder: (context, ready) => CustomPaint(painter: _LandscapePainter(sky, horizon, ground, cam: _story ? 1962 : 1996, clear: _story ? 214 : 148, ready: ready)),
          ),
        ),
        if (pts.length >= 2)
          Positioned(
            // Acima do ipê e da cabeça do Guará: nada cobre o trajeto.
            left: _story ? 24 : 56,
            right: 24,
            top: top,
            height: horizon - top - (_story ? 66 : 37),
            child: CustomPaint(painter: _RoutePainter(pts, Colors.white, 5, halo: const Color(0x2606201A), start: greens.fill)),
          ),
        if (showGuara) Positioned(right: 26, bottom: height - ground - Trail.feet - (_story ? 8 : 5), child: Guara(pose: GuaraPose.run, size: _story ? 124 : 100)),
        Positioned(left: 24, right: 24, top: _story ? 44 : 20, child: _brand(Colors.white, soft)),
        Positioned(
          left: 24,
          right: 24,
          top: _story ? 84 : 50,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _km(_story ? 104 : 90, Colors.white, soft),
                    const SizedBox(width: 18),
                    Padding(padding: const EdgeInsets.only(bottom: 8), child: _side(Colors.white, soft)),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (highlight != null) Positioned(left: 24, bottom: _story ? 36 : 9, child: _record()),
      ],
    );
  }

  // ---------------- Cartaz ----------------

  /// Fundo chapado no verde do app. No limão, que é claro, o trajeto vai em tinta escura.
  Widget _poster(Greens greens) {
    final a = activity;
    final pts = a.previewPoints;
    const ink = PaceColors.ink;
    final strip = _story ? 118.0 : 92.0;
    Widget fig(String v, String l) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v, style: numStyle(30, color: Colors.white, height: 1.05))),
              Text(l, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: Color(0xFFB5CBC2))),
            ],
          ),
        );
    return ColoredBox(
      color: greens.solid,
      child: Stack(
        children: [
          Positioned(
            left: 22,
            right: 22,
            top: _story ? 34 : 9,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: _story ? 186 : 146,
                  width: double.infinity,
                  child: FittedBox(alignment: Alignment.bottomLeft, child: Text(Fmt.km(a.distanceM), style: numStyle(170, color: ink, height: 0.90))),
                ),
                // Folga para a perna da vírgula do número.
                SizedBox(height: _story ? 13 : 11),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('quilômetros', style: wideStyle(23, color: ink)),
                    const Spacer(),
                    Text(Fmt.date(a.start), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: ink)),
                  ],
                ),
              ],
            ),
          ),
          if (pts.length >= 2)
            Positioned(
              left: 24,
              // O trajeto fica fora do espaço do Guará: a chegada nunca some atrás dele.
              right: showGuara ? (_story ? 126 : 112) : 24,
              top: _story ? 272 : 206,
              bottom: strip + (_story ? (showGuara ? 100 : 34) : (highlight == null ? 14 : 24)),
              child: CustomPaint(
                painter: greens.onSolid == Colors.white
                    ? _RoutePainter(pts, Colors.white, _story ? 9 : 7.5, start: greens.fill, end: ink)
                    : _RoutePainter(pts, ink, _story ? 9 : 7.5, start: greens.solid, end: Colors.white),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: strip,
            child: ColoredBox(
              color: ink,
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, highlight == null ? 0 : 14, 14, _story ? 16 : 0),
                child: Row(
                  children: [
                    fig(Fmt.duration(a.movingSec), 'tempo'),
                    const SizedBox(width: 10),
                    a.isBike ? fig(Fmt.kmh(a.kmh), 'km/h') : fig(Fmt.pace(a.paceSecPerKm), 'por km'),
                    const SizedBox(width: 10),
                    a.elevGain >= 1 ? fig(Fmt.integer(a.elevGain), 'm de subida') : fig(a.calories == null ? '–' : Fmt.integer(a.calories!), 'kcal'),
                  ],
                ),
              ),
            ),
          ),
          if (showGuara) Positioned(right: 14, bottom: strip - 7, child: Guara(pose: GuaraPose.run, size: _story ? 150 : 122, shadow: false)),
          if (highlight != null) Positioned(left: 24, bottom: strip - 15, child: _record()),
        ],
      ),
    );
  }

  // ---------------- Adesivo ----------------

  Widget _sticker(Greens greens) {
    final pts = activity.previewPoints;
    const shadow = [Shadow(color: Color(0xB3000000), blurRadius: 10), Shadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1))];
    return Stack(
      children: [
        if (pts.length >= 2)
          Positioned(
            left: 24,
            right: showGuara ? 88 : 24,
            top: 24,
            bottom: _story ? 210 : 172,
            child: CustomPaint(painter: _RoutePainter(pts, greens.bright, 6, outline: Colors.white, halo: const Color(0x73000000), start: greens.fill)),
          ),
        if (showGuara) Positioned(right: 10, bottom: _story ? 168 : 130, child: Guara(pose: GuaraPose.run, size: 108, shadow: false)),
        Positioned(
          left: 26,
          right: 26,
          bottom: _story ? 60 : 22,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (highlight != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: _record()),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _km(96, Colors.white, Colors.white, shadows: shadow),
                    const SizedBox(width: 18),
                    Padding(padding: const EdgeInsets.only(bottom: 8), child: _side(Colors.white, Colors.white, shadows: shadow)),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text('PACE', style: wideStyle(17, color: Colors.white).copyWith(shadows: shadow)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Céu, serra e o mirante da trilha na hora em que o treino começou.
class _LandscapePainter extends CustomPainter {
  final SkyInfo sky;
  final double horizon, ground, cam, clear;
  final bool ready;
  _LandscapePainter(this.sky, this.horizon, this.ground, {required this.cam, required this.clear, required this.ready});

  @override
  void paint(Canvas g, Size s) {
    paintSky(g, s, horizon, sky, body: Offset(s.width * 0.86, horizon * 0.58), weight: 0.30);
    paintClouds(g, s, horizon, sky, 6.5, top: clear);
    if (ready) paintTrail(g, s, sky, ground: ground, scale: s.width / 360, cam: cam, still: 6.5);
  }

  @override
  bool shouldRepaint(_LandscapePainter o) => o.horizon != horizon || o.sky.now != sky.now || o.cam != cam || o.ready != ready;
}

/// Trajeto com contorno e halo opcionais, largada e chegada marcadas.
class _RoutePainter extends CustomPainter {
  final List<List<double>> pts;
  final Color color;
  final double stroke;
  final Color? halo, outline;
  final Color start, end;
  _RoutePainter(this.pts, this.color, this.stroke, {this.halo, this.outline, required this.start, this.end = PaceColors.you});

  @override
  void paint(Canvas g, Size s) {
    final path = fitRoutePath(pts, s, pad: 12);
    if (path == null) return;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (halo != null) {
      g.drawPath(path, Paint.from(line)
        ..strokeWidth = stroke * 2.4
        ..color = halo!
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, stroke * 0.8));
    }
    if (outline != null) {
      g.drawPath(path, Paint.from(line)
        ..strokeWidth = stroke * 1.9
        ..color = outline!);
    }
    g.drawPath(path, Paint.from(line)
      ..strokeWidth = stroke
      ..color = color);
    for (final m in path.computeMetrics()) {
      final a = m.getTangentForOffset(0)?.position, b = m.getTangentForOffset(m.length)?.position;
      if (a != null) {
        g.drawCircle(a, stroke * 1.35, Paint()..color = outline ?? color);
        g.drawCircle(a, stroke * 0.72, Paint()..color = start);
      }
      if (b != null) {
        g.drawCircle(b, stroke * 1.6, Paint()..color = outline ?? color);
        g.drawCircle(b, stroke * 1.05, Paint()..color = end);
      }
      break;
    }
  }

  @override
  bool shouldRepaint(_RoutePainter o) => o.pts != pts || o.color != color || o.stroke != stroke || o.start != start || o.end != end;
}

/// Xadrez discreto: mostra que o adesivo não tem fundo.
class _CheckerPainter extends CustomPainter {
  const _CheckerPainter();

  @override
  void paint(Canvas g, Size s) {
    g.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF5E746B));
    const q = 14.0;
    final p = Paint()..color = const Color(0xFF546A61);
    for (var y = 0; y * q < s.height; y++) {
      for (var x = y.isEven ? 0 : 1; x * q < s.width; x += 2) {
        g.drawRect(Rect.fromLTWH(x * q, y * q, q, q), p);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerPainter o) => false;
}

/// Tela para escolher o estilo e compartilhar a imagem do treino.
class ShareRunScreen extends StatefulWidget {
  final Activity activity;
  final String? highlight;
  const ShareRunScreen({super.key, required this.activity, this.highlight});

  @override
  State<ShareRunScreen> createState() => _ShareRunScreenState();
}

class _ShareRunScreenState extends State<ShareRunScreen> {
  final _key = GlobalKey();
  ShareStyle _style = ShareStyle.night;
  ShareFormat _format = ShareFormat.post;
  RouteProfile? _profile;
  bool _guara = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.activity.id;
    if (id == null) return;
    final b = await context.read<AppState>().db.getBundle(id);
    if (!mounted || b == null) return;
    setState(() => _profile = RouteProfile.of(b.points, minPace: widget.activity.isBike ? 40 : 120));
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final boundary = _key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final img = await boundary.toImage(pixelRatio: 1080 / ShareCard.width);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/${exportFileName(widget.activity, 'png')}');
      await f.writeAsBytes(data.buffer.asUint8List());
      await SharePlus.instance.share(ShareParams(
        files: [XFile(f.path, mimeType: 'image/png')],
        text: '${widget.activity.isBike ? 'Pedalei' : 'Corri'} ${Fmt.kmUnit(widget.activity.distanceM)} com o PACE!',
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final card = ShareCard(
      activity: widget.activity,
      style: _style,
      format: _format,
      showGuara: _guara,
      highlight: widget.highlight,
      profile: _profile,
    );
    final spin = _style == ShareStyle.night && _profile != null;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Compartilhar'), backgroundColor: Colors.transparent),
      body: GlassPage(
        child: Column(
          children: [
            // A barra do alto fica por cima da página.
            SizedBox(height: MediaQuery.paddingOf(context).top + kToolbarHeight),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Center(
                  child: FittedBox(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(Radii.panel),
                      child: CustomPaint(
                        painter: _style.transparent ? const _CheckerPainter() : null,
                        child: RepaintBoundary(key: _key, child: card),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      spin ? 'Gire a maquete com o dedo para escolher o ângulo' : (_style.transparent ? 'Sem fundo, para colar por cima de uma foto' : ''),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, height: 1.3, color: p.muted),
                    ),
                    const SizedBox(height: 12),
                    PillRow(items: [for (final s in ShareStyle.values) (text: s.label, selected: _style == s, onTap: () => setState(() => _style = s))]),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: LaneSwitch<ShareFormat>(
                            options: const [(value: ShareFormat.post, label: 'Post', icon: null), (value: ShareFormat.story, label: 'Stories', icon: null)],
                            value: _format,
                            onChanged: (v) => setState(() => _format = v),
                          ),
                        ),
                        const SizedBox(width: 16),
                        MergeSemantics(
                          child: GestureDetector(
                            onTap: () => setState(() => _guara = !_guara),
                            child: Row(
                              children: [
                                Text('Guará', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink)),
                                const SizedBox(width: 6),
                                GlassSwitch(value: _guara, onChanged: (v) => setState(() => _guara = v)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    GemButton(onPressed: _busy ? null : _share, child: Text(_busy ? 'Preparando a imagem' : 'Compartilhar imagem')),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
