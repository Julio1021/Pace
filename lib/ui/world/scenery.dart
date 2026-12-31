import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../widgets/pace_ui.dart';
import 'alive.dart';
import 'ducks.dart';
import 'sky.dart';

/// Paisagens do app (assets/cenas), abertas quando uma tela precisa. Cada lugar
/// tem uma imagem por hora do dia; tool/cenarios conta como foram feitas.
class Scenery extends ChangeNotifier {
  Scenery._();
  static final Scenery instance = Scenery._();

  /// Memória para imagens abertas; as usadas há mais tempo saem primeiro.
  static const _budget = 176 * 1024 * 1024;
  final _open = <String, ui.Image>{};
  final _loading = <String, Future<void>>{};
  final _missing = <String>{};

  /// Ondas do lago (null = aparelho sem suporte: a água fica parada).
  ui.FragmentProgram? water;

  /// As ondas prontas do lago que segue atrás do vidro translúcido (ver agua.frag).
  ui.Image? waves;

  /// Cachoeira, mar e vento (vivo.frag), aberto quando um desses lugares aparece.
  ui.FragmentProgram? life;

  /// Os patos dos lagos.
  Ducks? ducks;

  /// Memória ocupada agora pelas imagens abertas.
  int get bytes => _open.values.fold(0, (a, i) => a + i.width * i.height * 4);

  /// Gravando um treino com a paisagem fora da tela: nada é aberto.
  bool get resting => _resting;
  bool _resting = false;

  /// Fecha as paisagens. Durante um treino elas não aparecem, e a memória livre
  /// ajuda o Android a deixar a gravação em paz.
  void rest() {
    _resting = true;
    for (final k in _open.keys.toList()) {
      if (!clouds.contains(k)) _open.remove(k)!.dispose();
    }
    notifyListeners();
  }

  /// O que toda tela usa: nuvens, lua e água.
  static const clouds = ['nuvem0', 'nuvem1', 'nuvem2', 'nuvem3', 'cirro0', 'cirro1', 'lua'];
  void warmUp() {
    want(clouds);
    if (water == null && !_missing.contains('agua') && !_loading.containsKey('agua')) _loading['agua'] = Zone.root.run(_loadWater);
  }

  Future<void> _loadWater() async {
    try {
      final program = await ui.FragmentProgram.fromAsset('shaders/agua.frag');
      waves = await _decode('ondas');
      water = program;
    } catch (_) {
      _missing.add('agua'); // sem ondas: o reflexo aparece parado
    } finally {
      _done('agua');
    }
  }

  /// Use e solte: a imagem pode ser fechada entre um quadro e outro.
  ui.Image? operator [](String name) {
    final i = _open.remove(name);
    if (i != null) _open[name] = i; // usada agora: volta para o fim da fila
    return i;
  }

  /// Já chegou (ou não existe)?
  bool settled(String name) =>
      _open.containsKey(name) || _missing.contains(name) || (name == 'vivo' && life != null) || (name == Ducks.asset && ducks != null);

  /// Pede imagens; os ouvintes são avisados quando a última chegar.
  void want(Iterable<String> names) {
    _resting = false;
    for (final n in names) {
      if (settled(n)) {
        this[n];
      } else if (!_loading.containsKey(n)) {
        // As imagens são de todas as telas: não dependem de quem pediu primeiro.
        _loading[n] = Zone.root.run(() => _load(n));
      }
    }
  }

  static Future<ui.Image> _decode(String n) async {
    final codec = await ui.instantiateImageCodecFromBuffer(await rootBundle.loadBuffer('assets/cenas/$n.webp'));
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    return image;
  }

  Future<void> _load(String n) async {
    try {
      if (n == 'vivo') {
        life = await ui.FragmentProgram.fromAsset('shaders/vivo.frag');
        return;
      }
      if (n == Ducks.asset) {
        ducks = await Ducks.load();
        return;
      }
      final image = await _decode(n);
      if (_resting && !clouds.contains(n)) return image.dispose(); // o treino começou enquanto ela abria
      _open[n] = image;
      _trim();
    } catch (_) {
      _missing.add(n);
    } finally {
      _done(n);
    }
  }

  void _done(String n) {
    unawaited(_loading.remove(n));
    if (_loading.isEmpty) notifyListeners();
  }

  void _trim() {
    var total = bytes;
    for (final k in _open.keys.toList()) {
      if (total <= _budget) return;
      if (clouds.contains(k)) continue;
      final i = _open.remove(k)!;
      total -= i.width * i.height * 4;
      i.dispose();
    }
  }

  /// Espera tudo o que foi pedido chegar.
  Future<void> settle() async {
    while (_loading.isNotEmpty) {
      await Future.wait(_loading.values.toList());
    }
  }
}

/// Imagens de [places] nas luzes de agora.
List<String> scenesFor(SkyInfo sky, Iterable<String> places) => [
      for (final p in places)
        for (final (h, _) in sky.lights) '${p}_$h',
    ];

/// Pinta [place] em [dst] misturando as horas vizinhas (e o tempo fechado). [part] é o
/// pedaço da imagem, em pontos dela (null = inteira).
void paintPlace(Canvas g, SkyInfo sky, String place, Rect dst, {Rect? part}) {
  final s = Scenery.instance;
  var first = true;
  for (final (h, w) in sky.lights) {
    final im = s['${place}_$h'];
    if (im == null) continue;
    final p = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Color.fromRGBO(0, 0, 0, first ? 1 : w);
    if (h == SkyInfo.cloudy) p.colorFilter = ColorFilter.mode(sky.dim, BlendMode.modulate);
    g.drawImageRect(im, part ?? Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()), dst, p);
    first = false;
  }
}

/// Pede as imagens de uma tela e a remonta quando chegarem; [ready] diz se já
/// estão todas aqui (a paisagem entra de uma vez, sem aparecer aos pedaços).
/// Uma aba escondida pede as dela um pouco depois da que está na frente.
class SceneryBuilder extends StatefulWidget {
  final List<String> names;
  final Widget Function(BuildContext context, bool ready) builder;
  const SceneryBuilder({super.key, required this.names, required this.builder});

  @override
  State<SceneryBuilder> createState() => _SceneryBuilderState();
}

class _SceneryBuilderState extends State<SceneryBuilder> with WidgetsBindingObserver {
  bool _ready = false, _shown = true;
  Timer? _later;

  void _check() {
    final r = widget.names.every(Scenery.instance.settled);
    if (r != _ready && mounted) setState(() => _ready = r);
  }

  void _ask() {
    final s = Scenery.instance;
    _later?.cancel();
    void now() => s
      ..warmUp()
      ..want(widget.names);
    _ready = widget.names.every(s.settled);
    if (_shown) {
      now();
    } else if (!_ready && !s.resting) {
      _later = Timer(const Duration(seconds: 4), () => s.resting ? null : now());
    }
  }

  @override
  void initState() {
    super.initState();
    Scenery.instance.addListener(_check);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _ask();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(_ask);
  }

  @override
  void didUpdateWidget(SceneryBuilder old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.names, widget.names)) _ask();
  }

  @override
  void dispose() {
    _later?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    Scenery.instance.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _ready);
}

/// Mostra [child] surgindo de leve quando [on] (sem animação, aparece direto).
/// Antes disso ele nem existe, para não ocupar memória.
class Rise extends StatelessWidget {
  final bool on;
  final Widget child;
  const Rise({super.key, required this.on, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: on ? 1 : 0,
        duration: Duration(milliseconds: on && motionOn(context) ? 320 : 0),
        curve: Curves.easeOut,
        child: on ? child : const SizedBox.expand(),
      );
}

// ---------------------------------------------------------------------------
// Água
// ---------------------------------------------------------------------------

/// Reflexo vivo: [image] guarda o que está acima da água, com a linha d'água no
/// pé, e é desenhada de cabeça para baixo em [area], tremendo com as ondas. [deep]:
/// o lago continua por trás de uma folha de vidro translúcido, e só os primeiros
/// [deep] pontos são a parte que aparece sem ela.
void paintMirror(Canvas g, Rect area, ui.Image image, SkyInfo sky, double sec, {required double unit, double? deep}) {
  final l = sky.look;
  final program = Scenery.instance.water;
  final scale = area.width / image.width; // pontos da tela por ponto do espelho
  if (program == null) {
    g.save();
    g.clipRect(area);
    g.translate(0, area.top);
    g.scale(1, -1);
    g.drawImageRect(
      image,
      Rect.fromLTWH(0, image.height - math.min(image.height.toDouble(), area.height / scale), image.width.toDouble(), math.min(image.height.toDouble(), area.height / scale)),
      Rect.fromLTWH(area.left, -0.0, area.width, -math.min(image.height * scale, area.height)).normalized,
      Paint()..filterQuality = FilterQuality.low,
    );
    g.restore();
    g.drawRect(
      area,
      Paint()..shader = ui.Gradient.linear(area.topCenter, area.bottomCenter, [l.water.withValues(alpha: 0.22), l.water.withValues(alpha: 0.90)]),
    );
    return;
  }
  final s = program.fragmentShader();
  _uniforms(s, [
    area.left, area.top, area.width, area.height, //
    sec, unit, deep == null ? 0 : -deep,
    l.water.r, l.water.g, l.water.b, 0.86 - 0.30 * sky.overcast,
    l.glint.r, l.glint.g, l.glint.b, l.glint.a * (1 - 0.8 * sky.overcast),
    image.width * scale, image.height * scale, sky.wind, math.min(area.height, 540),
  ]);
  if (deep == null) {
    s
      ..setImageSampler(0, image)
      ..setImageSampler(1, image);
  } else {
    s
      ..setImageSampler(0, image, filterQuality: FilterQuality.low)
      ..setImageSampler(1, Scenery.instance.waves ?? image, filterQuality: FilterQuality.low);
  }
  g.drawRect(area, Paint()..shader = s);
}

/// O lago que continua por trás de uma folha de vidro translúcido ([paintMirror] com
/// `deep`). É água de ponta a ponta da tela: a parte de baixo, de ondas largas e mansas,
/// fica guardada numa imagem um pouco menor, refeita umas 16 vezes por segundo. Assim
/// rolar a página não custa refazer a conta de cada ponto a cada quadro.
class DeepWater {
  /// Pontos da imagem por ponto da tela.
  static const _fine = 1.2;
  ui.Image? _low;
  Object? _key;
  double _at = 0;

  void paint(Canvas g, Rect area, ui.Image image, SkyInfo sky, double sec, {required double unit, required double deep}) {
    // Dali para baixo as ondas já são só as largas.
    final cut = (area.top + deep * 1.5).roundToDouble();
    if (area.bottom - cut < 60) return paintMirror(g, area, image, sky, sec, unit: unit, deep: deep);
    g.save();
    g.clipRect(Rect.fromLTRB(area.left, area.top, area.right, cut + 1));
    paintMirror(g, area, image, sky, sec, unit: unit, deep: deep);
    g.restore();

    final low = Rect.fromLTRB(area.left, cut, area.right, area.bottom);
    final key = (identityHashCode(image), Scenery.instance.water == null, sky.look, sky.wind, area, unit, deep);
    if (_low == null || key != _key || (sec - _at).abs() >= 0.06) {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec)
        ..scale(_fine)
        ..translate(-low.left, -low.top);
      paintMirror(c, area, image, sky, sec, unit: unit, deep: deep);
      final pic = rec.endRecording(), old = _low;
      _low = pic.toImageSync((low.width * _fine).ceil(), (low.height * _fine).ceil());
      pic.dispose();
      old?.dispose();
      _key = key;
      _at = sec;
    }
    g.drawImageRect(_low!, Rect.fromLTWH(0, 0, low.width * _fine, low.height * _fine), low, Paint()..filterQuality = FilterQuality.low);
  }

  void dispose() {
    _low?.dispose();
    _low = null;
  }
}

/// Ondas sobre a água (ou névoa) que já está na imagem [scene]: [mask] diz onde.
/// Só faz efeito com o programa de água; sem ele a imagem fica parada.
void paintRipples(Canvas g, Rect area, ui.Image scene, ui.Image mask, SkyInfo sky, double sec, {required double horizon, bool mist = false}) {
  final program = Scenery.instance.water;
  if (program == null) return;
  final l = sky.look;
  final s = program.fragmentShader();
  _uniforms(s, [
    area.left, area.top, area.width, area.height, //
    sec, area.width / 360, mist ? 2 : 1,
    l.water.r, l.water.g, l.water.b, horizon,
    l.glint.r, l.glint.g, l.glint.b, l.glint.a * (1 - 0.8 * sky.overcast),
    area.width, area.height, sky.wind, 0,
  ]);
  s
    ..setImageSampler(0, scene)
    ..setImageSampler(1, mask);
  g.drawRect(area, Paint()..shader = s);
}

/// A água que cai ([kind] 1), o mar (2) ou o vento no campo (3), sobre a imagem [scene]
/// do lugar. [map] diz onde e para que lado (ver vivo.frag); [foot], de que ponto da
/// imagem a névoa tira a cor; [breath], em quantos segundos cada fio da queda se renova
/// (menos nas quedas baixas) e [rush], a pressa deles. Só pinta em [parts] (alive.dart).
void paintLife(Canvas g, Rect area, ui.Image scene, ui.Image map, SkyInfo sky, double sec,
    {required double horizon, required int kind, required List<int> parts, Offset foot = Offset.zero, double breath = 0.7, double rush = 60}) {
  final program = Scenery.instance.life;
  if (program == null) return;
  final l = sky.look;
  final s = program.fragmentShader();
  _uniforms(s, [
    area.left, area.top, area.width, area.height, //
    sec, area.width / 360, kind.toDouble(), horizon,
    l.glint.r, l.glint.g, l.glint.b, l.glint.a * (1 - 0.8 * sky.overcast),
    foot.dx, foot.dy, breath, rush, //
    sky.wind,
  ]);
  s
    ..setImageSampler(0, scene, filterQuality: FilterQuality.low)
    ..setImageSampler(1, map, filterQuality: FilterQuality.low);
  // Sem suavizar as bordas: os trechos se encostam, e uma emenda apareceria.
  final p = Paint()
    ..shader = s
    ..isAntiAlias = false;
  final u = area.width / aliveGrid;
  for (var i = 0; i + 3 < parts.length; i += 4) {
    g.drawRect(Rect.fromLTRB(area.left + parts[i] * u, area.top + parts[i + 1] * u, area.left + parts[i + 2] * u, math.min(area.top + parts[i + 3] * u, area.bottom)), p);
  }
}

void _uniforms(ui.FragmentShader s, List<double> v) {
  for (var i = 0; i < v.length; i++) {
    s.setFloat(i, v[i]);
  }
}

extension on Rect {
  Rect get normalized => Rect.fromLTRB(math.min(left, right), math.min(top, bottom), math.max(left, right), math.max(top, bottom));
}
