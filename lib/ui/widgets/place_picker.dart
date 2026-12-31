import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../domain/models.dart';
import '../../state/app_state.dart';
import '../world/place_scene.dart';
import '../world/sky.dart';
import '../world/world_paint.dart';
import 'pace_ui.dart';
import 'settings.dart';

/// Abre a escolha da paisagem de quem vai sair: todos os lugares, na luz de agora.
/// Devolve true quando a pessoa escolheu um.
Future<bool> pickPlace(BuildContext context, {required SkyInfo sky, required DateTime now}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PlaceSheet(sky: sky, now: now),
    ) ??
    false;

class _PlaceSheet extends StatelessWidget {
  final SkyInfo sky;
  final DateTime now;
  const _PlaceSheet({required this.sky, required this.now});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>(), today = Place.of(app.sport, now), shown = Place.of(app.sport, now, app.place);
    final daily = app.place == null, places = Place.forSport(app.sport);
    return SheetBody(
      title: 'Paisagem',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingGroup(children: [
            SettingSwitch(
              title: 'Uma por dia',
              subtitle: daily ? 'Hoje: ${today.title}' : 'Desligada: fica sempre ${shown.title}',
              value: daily,
              onChanged: (v) {
                HapticFeedback.selectionClick();
                app.setPlace(v ? null : shown.image);
              },
            ),
          ]),
          const SizedBox(height: 18),
          LayoutBuilder(builder: (context, c) {
            // Duas por linha no celular, mais em telas largas.
            final n = (c.maxWidth / 172).floor().clamp(2, 5), w = (c.maxWidth - 14 * (n - 1)) / n;
            return Wrap(
              spacing: 14,
              runSpacing: 16,
              children: [
                for (final p in places)
                  SizedBox(
                    width: w,
                    child: _PlaceCard(
                      place: p,
                      sky: sky,
                      on: p == shown,
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        // Tocar no lugar de hoje, no rodízio, só fecha a folha.
                        if (p != shown || !daily) app.setPlace(p.image);
                        Navigator.pop(context, true);
                      },
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }
}

class _PlaceCard extends StatelessWidget {
  final Place place;
  final SkyInfo sky;
  final bool on;
  final VoidCallback onTap;
  const _PlaceCard({required this.place, required this.sky, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: on,
        child: Press(
          builder: (context, v, touch) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => touch(true),
            onTapUp: (_) => touch(false),
            onTapCancel: () => touch(false),
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Transform.scale(
                  scale: 1 - 0.025 * v,
                  child: AspectRatio(
                    aspectRatio: 0.80,
                    child: AnimatedContainer(
                      duration: Duration(milliseconds: motionOn(context) ? 220 : 0),
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(Radii.panel + 3),
                        border: Border.all(color: on ? (p.clear ? p.greens.vivid : p.greens.dark) : p.border, width: on ? 2.5 : 1),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(borderRadius: BorderRadius.circular(Radii.panel - 1), child: PlaceThumb(place: place, sky: sky)),
                          Positioned(
                            top: 8,
                            right: 8,
                            child: AnimatedScale(
                              scale: on ? 1 : 0,
                              duration: Duration(milliseconds: motionOn(context) ? 240 : 0),
                              curve: Curves.easeOutBack,
                              child: const CheckGem(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 9),
                Text(place.title, style: TextStyle(fontSize: 15.5, height: 1.25, fontWeight: FontWeight.w700, color: p.ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Um lugar em miniatura, na luz que mais pesa agora.
class PlaceThumb extends StatelessWidget {
  final Place place;
  final SkyInfo sky;
  const PlaceThumb({super.key, required this.place, required this.sky});

  /// A luz de agora, sem mistura: a última camada que passa da metade.
  static String lightOf(SkyInfo sky) => sky.lights.lastWhere((l) => l.$2 >= 0.5, orElse: () => sky.lights.first).$1;

  @override
  Widget build(BuildContext context) {
    final hour = lightOf(sky);
    return LayoutBuilder(builder: (context, c) {
      // A imagem ocupa a largura; do alto dela, some a parte que é só céu.
      final w = c.maxWidth, k = w / 1080, top = c.maxHeight * 0.47 - 760 * k;
      return Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _SkyPainter(sky, top + 760 * k)),
          Positioned(
            left: 0,
            top: top,
            width: w,
            height: 2100 * k,
            child: Image.asset(
              'assets/cenas/${place.image}_$hour.webp',
              fit: BoxFit.fill,
              cacheWidth: (w * MediaQuery.devicePixelRatioOf(context)).round(),
              excludeFromSemantics: true,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              color: hour == SkyInfo.cloudy ? sky.dim : null,
              colorBlendMode: BlendMode.modulate,
            ),
          ),
        ],
      );
    });
  }
}

class _SkyPainter extends CustomPainter {
  final SkyInfo sky;
  final double horizon;
  _SkyPainter(this.sky, this.horizon);

  @override
  void paint(Canvas g, Size s) {
    g.save();
    g.clipRect(Offset.zero & s);
    // O sol e a lua ficam fora da miniatura: aqui o assunto é o lugar.
    paintSky(g, s, horizon, sky, body: Offset(-s.width, -s.height));
    g.restore();
  }

  @override
  bool shouldRepaint(_SkyPainter o) => o.sky != sky || o.horizon != horizon;
}
