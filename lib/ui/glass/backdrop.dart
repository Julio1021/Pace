import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../world/scenery.dart';
import '../world/sky.dart';
import '../world/sky_now.dart';

/// A paisagem desfocada que fica atrás do vidro. Ela não rola com a lista: cada
/// peça de vidro pega a cor do ponto por onde está passando.
class Backdrop extends ChangeNotifier {
  /// Largura da imagem, em pontos. É um borrão: não precisa de mais que isso.
  static const cols = 64;

  /// A paisagem da hora, atrás das páginas que não têm cenário próprio.
  static final hour = HourBackdrop();

  /// A da tela que está na frente. Janelas e folhas que abrem por cima usam ela.
  static Backdrop get front => _front ?? hour;
  static Backdrop? _front;

  /// Cor da grossura do vidro, cor da luz e de que lado ela vem (-1 esquerda,
  /// 1 direita).
  Color edge = const Color(0xFF7FD1B3), sun = const Color(0xFFFFF6D6);
  double side = 0.5;

  /// Quanto da tela a imagem cobre, em dp, e onde o canto dela está agora em
  /// relação a [host] (null = à tela).
  Size area = const Size(360, 1200);
  Offset at(RenderObject? host) => Offset.zero;

  ui.Image get image => _image ?? _blank;
  ui.Image? _image;

  /// Enquanto nada chegou, vidro branco.
  static final ui.Image _blank = () {
    final rec = ui.PictureRecorder();
    Canvas(rec).drawColor(const Color(0xFFFFFFFF), BlendMode.src);
    return rec.endRecording().toImageSync(1, 1);
  }();

  Uint8List? _now, _goal;
  int _rows = 0;
  Timer? _walk;
  bool _gone = false;
  Future<void> _sent = Future.value();

  void _tone(SkyInfo sky) {
    edge = sky.look.glass;
    sun = sky.look.sun;
    side = ((sky.bodyAt.x - 0.5) * 2).clamp(-1.0, 1.0);
  }

  /// Troca a paisagem, passando de uma para a outra aos poucos.
  void _show(Uint8List rgba, int rows) {
    final old = _now;
    if (old != null && old.length == rgba.length && _image != null && hasListeners && !_testing) {
      _goal = rgba;
      _walk ??= Timer.periodic(const Duration(milliseconds: 50), (_) => _step());
      return;
    }
    _walk?.cancel();
    _walk = null;
    _now = rgba;
    _rows = rows;
    _send();
  }

  void _step() {
    final a = _now!, b = _goal!, next = Uint8List(a.length);
    var far = 0;
    for (var i = 0; i < a.length; i++) {
      final d = b[i] - a[i], m = d.abs();
      if (m > far) far = m;
      next[i] = m < 4 ? b[i] : a[i] + (d * 0.22).round();
    }
    if (far < 4) {
      _walk?.cancel();
      _walk = null;
    }
    _now = next;
    _send();
  }

  void _send() {
    final done = Completer<void>();
    _sent = done.future;
    ui.decodeImageFromPixels(_now!, cols, _rows, ui.PixelFormat.rgba8888, (im) {
      if (_gone) {
        im.dispose();
      } else {
        final old = _image;
        _image = im;
        // O quadro que está sendo montado ainda pode usar a antiga.
        if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
        notifyListeners();
      }
      done.complete();
    });
  }

  @override
  void dispose() {
    _gone = true;
    _walk?.cancel();
    if (identical(_front, this)) _front = null;
    _image?.dispose();
    super.dispose();
  }

  /// Nos testes as trocas são imediatas e as fotos, pedidas por [refresh].
  static final _testing = Platform.environment.containsKey('FLUTTER_TEST');

  /// Fotografa de novo os cenários que estão na tela e espera tudo chegar. Nos
  /// testes o tempo é de mentira: o que foi pedido durante um quadro não chega
  /// sozinho, então a imagem é mandada outra vez.
  @visibleForTesting
  static Future<void> refresh() async {
    for (final s in _SceneGlassState._live.toList()) {
      if (!s._shown) continue;
      await s._snap(force: true);
      await s._back._sent;
    }
    if (hour._now != null) {
      hour._send();
      await hour._sent;
    }
  }
}

/// Paisagem da hora, feita só com as cores dela: céu, serra, árvores floridas,
/// trilha e lago.
class HourBackdrop extends Backdrop {
  Object? _key;

  /// Acerta a paisagem com a hora de agora; só refaz quando algo muda.
  void sync(BuildContext context) {
    final sky = skyNow(context.read<AppState>(), DateTime.now()).sky;
    final screen = MediaQuery.sizeOf(context);
    final key = (sky.now.millisecondsSinceEpoch ~/ 300000, sky.moment, sky.weather?.kind, screen);
    if (key == _key || screen.isEmpty) return;
    _key = key;
    _tone(sky);
    area = screen;
    final rows = math.max(8, (Backdrop.cols * screen.height / screen.width).round());
    _show(hourScene(sky, rows), rows);
  }
}

/// As cores da hora de cima a baixo, em [Backdrop.cols] × [rows] pontos (RGBA).
Uint8List hourScene(SkyInfo sky, int rows) {
  const w = Backdrop.cols;
  final l = sky.look;
  Color lit(int c) {
    final v = Color(c);
    return Color.from(alpha: 1, red: v.r * l.light.r, green: v.g * l.light.g, blue: v.b * l.light.b);
  }

  final bands = <(double, Color)>[
    (0.00, l.top),
    (0.20, l.mid),
    (0.36, l.low),
    (0.46, Color.lerp(l.ridge, l.low, 0.4)!),
    (0.56, l.grass),
    (0.66, lit(0xFFB98A5E)), // a trilha
    (0.76, l.grass),
    (0.90, Color.lerp(l.water, l.mid, 0.35)!),
    (1.00, Color.lerp(l.water, l.top, 0.4)!),
  ];
  // Sol, ipês, hortênsias e o céu no lago: onde, tamanho, cor e força.
  final spots = <(double, double, double, Color, double)>[
    (sky.bodyAt.x, 0.08 + 0.26 * sky.bodyAt.y, 0.22, l.sun, 0.5 * l.glow),
    (0.88, 0.50, 0.17, lit(0xFFF4C21F), 0.80),
    (0.08, 0.53, 0.16, lit(0xFFE77DB4), 0.70),
    (0.60, 0.61, 0.10, lit(0xFF6D7BE8), 0.55),
    (0.30, 0.87, 0.24, l.mid, 0.35),
  ];
  final out = Uint8List(w * rows * 4);
  var i = 0;
  for (var y = 0; y < rows; y++) {
    final v = y / (rows - 1);
    var k = 0;
    while (k < bands.length - 2 && v > bands[k + 1].$1) {
      k++;
    }
    final (a, ca) = bands[k];
    final (b, cb) = bands[k + 1];
    var t = ((v - a) / (b - a)).clamp(0.0, 1.0);
    t = t * t * (3 - 2 * t);
    for (var x = 0; x < w; x++) {
      var r = ca.r + (cb.r - ca.r) * t, g = ca.g + (cb.g - ca.g) * t, u = ca.b + (cb.b - ca.b) * t;
      for (final (sx, sy, size, c, force) in spots) {
        final dx = (x / w - sx) / size, dy = (y - sy * rows) / (w * size);
        final f = force * math.exp(-(dx * dx + dy * dy) / 2);
        r += (c.r - r) * f;
        g += (c.g - g) * f;
        u += (c.b - u) * f;
      }
      out[i++] = (r * 255).round().clamp(0, 255);
      out[i++] = (g * 255).round().clamp(0, 255);
      out[i++] = (u * 255).round().clamp(0, 255);
      out[i++] = 255;
    }
  }
  return out;
}

/// Desfoca de leve e por igual: três médias seguidas em cada direção.
Uint8List soften(Uint8List src, int w, int h, int radius) {
  var a = Float32List(w * h * 3), b = Float32List(w * h * 3);
  for (var i = 0, j = 0; i < src.length; i += 4) {
    a[j++] = src[i].toDouble();
    a[j++] = src[i + 1].toDouble();
    a[j++] = src[i + 2].toDouble();
  }
  final n = 2 * radius + 1;
  void pass(int count, int length, int step, int jump) {
    for (var line = 0; line < count; line++) {
      for (var c = 0; c < 3; c++) {
        final base = line * jump + c;
        double at(int i) => a[base + i.clamp(0, length - 1) * step];
        var sum = 0.0;
        for (var i = -radius; i <= radius; i++) {
          sum += at(i);
        }
        for (var i = 0; i < length; i++) {
          b[base + i * step] = sum / n;
          sum += at(i + radius + 1) - at(i - radius);
        }
      }
    }
    final t = a;
    a = b;
    b = t;
  }

  for (var k = 0; k < 3; k++) {
    pass(h, w, 3, w * 3);
    pass(w, h, w * 3, 3);
  }
  final out = Uint8List(w * h * 4);
  for (var i = 0, j = 0; i < out.length; i += 4) {
    out[i] = a[j++].round().clamp(0, 255);
    out[i + 1] = a[j++].round().clamp(0, 255);
    out[i + 2] = a[j++].round().clamp(0, 255);
    out[i + 3] = 255;
  }
  return out;
}

/// Qual paisagem está atrás do vidro daqui para baixo.
class BackdropScope extends InheritedWidget {
  final Backdrop backdrop;

  /// Onde este pedaço descansa na tela: páginas no alto, folhas no pé, janelas no
  /// meio. Assim a cor não muda enquanto ele entra em cena.
  final Alignment rest;

  /// A paisagem é da tela de trás (folhas e janelas).
  final bool over;
  const BackdropScope({super.key, required this.backdrop, required super.child, this.rest = Alignment.topLeft, this.over = false});

  static (BackdropScope, RenderObject? Function())? of(BuildContext context) {
    final e = context.getElementForInheritedWidgetOfExactType<BackdropScope>();
    if (e == null) return null;
    final scope = context.dependOnInheritedWidgetOfExactType<BackdropScope>()!;
    return (scope, () => e.mounted ? e.renderObject : null);
  }

  @override
  bool updateShouldNotify(BackdropScope old) => old.backdrop != backdrop || old.rest != rest || old.over != over;
}

class _SceneBackdrop extends Backdrop {
  final GlobalKey scene;
  _SceneBackdrop(this.scene);

  RenderRepaintBoundary? get box {
    final o = scene.currentContext?.findRenderObject();
    return o is RenderRepaintBoundary && o.attached && o.hasSize && !o.size.isEmpty ? o : null;
  }

  @override
  Offset at(RenderObject? host) => box?.localToGlobal(Offset.zero, ancestor: host) ?? Offset.zero;
}

/// Um cenário com vidro por cima. De tempos em tempos ele é fotografado bem
/// pequeno, e a foto desfocada aparece por trás de todo vidro de [builder], até
/// onde o cenário já acabou: ali a paisagem continua espelhada, como no lago.
class SceneGlass extends StatefulWidget {
  final SkyInfo sky;

  /// [scene] embrulha o cenário, que tem a largura da tela.
  final Widget Function(BuildContext context, Widget Function(Widget child) scene) builder;
  const SceneGlass({super.key, required this.sky, required this.builder});

  @override
  State<SceneGlass> createState() => _SceneGlassState();
}

class _SceneGlassState extends State<SceneGlass> with WidgetsBindingObserver {
  static final _live = <_SceneGlassState>{};

  final _key = GlobalKey();
  late final _back = _SceneBackdrop(_key);
  Timer? _next;
  bool _shown = false, _busy = false, _awake = true;
  int _turn = 0;

  /// As primeiras fotos vêm logo (a paisagem está chegando e a câmera anda);
  /// depois, só para acompanhar a hora e as nuvens.
  static const _waits = [60, 480, 900, 1500, 2600];

  @override
  void initState() {
    super.initState();
    _live.add(this);
    _back._tone(widget.sky);
    WidgetsBinding.instance.addObserver(this);
    Scenery.instance.addListener(_soon);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = TickerMode.valuesOf(context).enabled;
    if (on == _shown) return;
    _shown = on;
    if (on) {
      Backdrop._front = _back;
      _soon();
    } else {
      if (identical(Backdrop._front, _back)) Backdrop._front = null;
      _next?.cancel();
    }
  }

  @override
  void didUpdateWidget(SceneGlass old) {
    super.didUpdateWidget(old);
    if (old.sky.look != widget.sky.look) _back._tone(widget.sky);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _awake = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    _awake ? _soon() : _next?.cancel();
  }

  void _soon() {
    if (!mounted) return;
    _turn = 0;
    _plan();
  }

  void _plan() {
    _next?.cancel();
    if (!_shown || !_awake || Backdrop._testing) return;
    _next = Timer(Duration(milliseconds: _turn < _waits.length ? _waits[_turn] : 20000), () {
      _turn++;
      // A foto é tirada logo depois de um quadro, com tudo já desenhado.
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_snap()));
      WidgetsBinding.instance.ensureVisualUpdate();
      _plan();
    });
  }

  Future<void> _snap({bool force = false}) async {
    if (!mounted || (_busy && !force)) return;
    final scene = _back.box;
    if (scene == null) return;
    _busy = true;
    try {
      const w = Backdrop.cols;
      final size = scene.size, screen = MediaQuery.sizeOf(context), sky = widget.sky;
      final shot = await scene.toImage(pixelRatio: w / size.width);
      final sw = shot.width, sh = shot.height;
      final data = await shot.toByteData();
      shot.dispose();
      if (data == null || !mounted) return;
      final src = data.buffer.asUint8List();
      // Do alto do cenário até o pé da tela com tudo rolado.
      final tall = math.max(size.height * 1.02, screen.height * 1.45);
      final rows = math.max(8, (tall * w / size.width).round());
      final base = hourScene(sky, rows), rgba = Uint8List(w * rows * 4);
      for (var y = 0; y < rows; y++) {
        final m = y % (2 * sh), from = m < sh ? m : 2 * sh - 1 - m;
        final t = 0.5 * ((y - sh) / (sh * 0.9)).clamp(0.0, 1.0);
        for (var x = 0; x < w; x++) {
          final s = (from * sw + math.min<int>(x, sw - 1)) * 4, d = (y * w + x) * 4, a = src[s + 3] / 255 * (1 - t);
          for (var c = 0; c < 3; c++) {
            // A foto já vem multiplicada pelo alfa.
            rgba[d + c] = (src[s + c] * (1 - t) + base[d + c] * (1 - a)).round().clamp(0, 255);
          }
        }
      }
      _back
        ..area = Size(size.width, rows * size.width / w)
        .._show(soften(rgba, w, rows, 3), rows);
    } catch (e) {
      if (kDebugMode) debugPrint('vidro: $e'); // sem foto: fica a anterior
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _live.remove(this);
    _next?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    Scenery.instance.removeListener(_soon);
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BackdropScope(
        backdrop: _back,
        child: widget.builder(context, (child) => RepaintBoundary(key: _key, child: child)),
      );
}
