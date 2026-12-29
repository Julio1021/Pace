import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../core/theme.dart';
import 'guara.dart';
import 'pace_ui.dart';

/// Permite desligar o carregamento de mapas (usado nos testes e prints).
class MapConfig {
  static bool tilesEnabled = true;
  static const userAgent = 'br.com.julio.pace';
}

/// Miniatura do percurso: só o traço, sem caixa em volta.
class RouteThumbnail extends StatelessWidget {
  final List<List<double>> points;
  final double size;
  final Color? color;
  final double strokeWidth;

  const RouteThumbnail({super.key, required this.points, this.size = 56, this.color, this.strokeWidth = 2.5});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    if (points.length < 2) {
      // Sem GPS: um traço reto, como quem correu na esteira.
      return SizedBox.square(dimension: size, child: CustomPaint(painter: _NoRoutePainter(p.border, strokeWidth)));
    }
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: RoutePainter(points, color ?? p.greenBar, strokeWidth, pad: size * 0.08)),
    );
  }
}

class _NoRoutePainter extends CustomPainter {
  final Color color;
  final double w;
  _NoRoutePainter(this.color, this.w);

  @override
  void paint(Canvas g, Size s) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 1.2
      ..strokeCap = StrokeCap.round;
    for (final k in const [0.36, 0.5, 0.64]) {
      g.drawLine(Offset(s.width * 0.18, s.height * k), Offset(s.width * 0.82, s.height * k), paint);
    }
  }

  @override
  bool shouldRepaint(_NoRoutePainter o) => o.color != color || o.w != w;
}

/// Traço do percurso com a largada (anel) e a chegada (ponto cheio).
class RoutePainter extends CustomPainter {
  final List<List<double>> pts;
  final Color color;
  final double strokeWidth;
  final double? pad;

  /// Marca a largada e a chegada.
  final bool ends;
  final Color endColor;
  final Color startFill;

  /// Sombra embaixo do traço, para ele flutuar sobre o vidro.
  final bool lifted;

  RoutePainter(this.pts, this.color, this.strokeWidth, {this.pad, this.ends = false, this.endColor = PaceColors.you, this.startFill = Colors.white, this.lifted = false});

  @override
  void paint(Canvas canvas, Size size) {
    final path = fitRoutePath(pts, size, pad: pad ?? size.shortestSide * 0.12);
    if (path == null) return;
    if (lifted) {
      canvas.drawPath(
        path.shift(Offset(0, strokeWidth * 1.1)),
        Paint()
          ..color = Color.lerp(color, Colors.black, 0.35)!.withValues(alpha: 0.30)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, strokeWidth * 0.6),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (!ends) return;
    for (final m in path.computeMetrics()) {
      final a = m.getTangentForOffset(0)?.position, b = m.getTangentForOffset(m.length)?.position;
      if (b != null) canvas.drawCircle(b, strokeWidth * 1.75, Paint()..color = endColor);
      if (a != null) {
        canvas.drawCircle(a, strokeWidth * 1.45, Paint()..color = color);
        canvas.drawCircle(a, strokeWidth * 0.75, Paint()..color = startFill);
      }
      break;
    }
  }

  @override
  bool shouldRepaint(RoutePainter old) => old.pts != pts || old.color != color || old.strokeWidth != strokeWidth || old.ends != ends || old.lifted != lifted;
}

/// Mapa interativo (OpenStreetMap) com o percurso, início e fim.
class RouteMap extends StatelessWidget {
  final List<LatLng> points;
  final bool interactive;
  final LatLng? current;
  final MapController? controller;

  /// Onde está o fantasma (treino anterior), desenhado como um Guará translúcido.
  final LatLng? ghost;

  /// Ponto escolhido no gráfico (não mexe no enquadramento).
  final LatLng? cursor;

  const RouteMap({super.key, required this.points, this.interactive = true, this.current, this.controller, this.ghost, this.cursor});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark, greens = Pal.of(context).greens;
    final center = current ?? (points.isNotEmpty ? points.last : const LatLng(-15.78, -47.93));
    final fit = points.length >= 2 && current == null
        ? CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.all(28), maxZoom: 17)
        : null;
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center,
        initialZoom: points.isEmpty && current == null ? 4 : 16,
        initialCameraFit: fit,
        backgroundColor: dark ? const Color(0xFF10281F) : const Color(0xFFE3EBE7),
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none,
        ),
      ),
      children: [
        if (MapConfig.tilesEnabled)
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: MapConfig.userAgent,
            maxNativeZoom: 19,
          ),
        if (points.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: points,
                strokeWidth: 5.5,
                color: greens.deep,
                borderStrokeWidth: 2.5,
                borderColor: Colors.white,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (points.isNotEmpty && current == null)
              Marker(point: points.first, width: 18, height: 18, child: _dot(greens.dark)),
            if (points.length >= 2 && current == null)
              Marker(point: points.last, width: 18, height: 18, child: _dot(PaceColors.you)),
            if (ghost != null)
              Marker(
                point: ghost!,
                width: 40,
                height: 40,
                child: const Opacity(opacity: 0.55, child: Guara(pose: GuaraPose.run, size: 40, semanticLabel: 'Fantasma')),
              ),
            if (cursor != null) Marker(point: cursor!, width: 26, height: 26, child: _dot(PaceColors.you, big: true)),
            if (current != null) Marker(point: current!, width: 24, height: 24, child: _dot(PaceColors.you, big: true)),
          ],
        ),
        if (MapConfig.tilesEnabled)
          const Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: EdgeInsets.all(4),
              child: Text('© OpenStreetMap', style: TextStyle(fontSize: 10, color: Colors.black87, backgroundColor: Color(0xB3FFFFFF))),
            ),
          ),
      ],
    );
  }

  Widget _dot(Color c, {bool big = false}) => Container(
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: big ? 3 : 2.5),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
        ),
      );
}
