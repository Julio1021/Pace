import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../state/app_state.dart';
import 'pace_ui.dart';
import 'settings.dart';

/// Abre a escolha do vidro: as duas opções lado a lado, cada uma mostrando o Início
/// como ele fica.
Future<void> pickFinish(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _FinishSheet(),
    );

class _FinishSheet extends StatelessWidget {
  const _FinishSheet();

  static const _hints = {
    GlassFinish.clear: 'Você vê a paisagem através dele, com letra branca.',
    GlassFinish.frosted: 'Claro e leitoso, com letra escura. Lê melhor no sol forte.',
  };

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return SheetBody(
      title: 'Vidro das telas',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, f) in GlassFinish.values.indexed) ...[
            if (i > 0) const SizedBox(width: 14),
            Expanded(
              child: _Sample(
                finish: f,
                hint: _hints[f]!,
                on: app.finish == f,
                onTap: () {
                  if (app.finish == f) return;
                  HapticFeedback.mediumImpact();
                  app.setFinish(f);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Sample extends StatelessWidget {
  final GlassFinish finish;
  final String hint;
  final bool on;
  final VoidCallback onTap;
  const _Sample({required this.finish, required this.hint, required this.on, required this.onTap});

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
                    aspectRatio: 0.66,
                    child: AnimatedContainer(
                      duration: Duration(milliseconds: motionOn(context) ? 220 : 0),
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(Radii.panel + 3),
                        border: Border.all(color: on ? (p.clear ? PaceColors.vivid : PaceColors.mintDark) : p.border, width: on ? 2.5 : 1),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(Radii.panel - 1),
                            child: Image.asset('assets/vidro/${finish.key}.webp', fit: BoxFit.cover, alignment: Alignment.bottomCenter, excludeFromSemantics: true, filterQuality: FilterQuality.medium),
                          ),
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
                const SizedBox(height: 11),
                Text(finish.label, style: TextStyle(fontSize: 16.5, height: 1.2, fontWeight: FontWeight.w700, color: p.ink)),
                const SizedBox(height: 3),
                Text(hint, style: TextStyle(fontSize: 14, height: 1.35, color: p.muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Quando o vidro muda, a tela de antes se desfaz por cima da nova.
class FinishFade extends StatefulWidget {
  final GlassFinish finish;
  final Widget child;
  const FinishFade({super.key, required this.finish, required this.child});

  @override
  State<FinishFade> createState() => _FinishFadeState();
}

class _FinishFadeState extends State<FinishFade> with SingleTickerProviderStateMixin {
  final _key = GlobalKey();
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 620))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) setState(_drop);
    });
  ui.Image? _before;

  void _drop() {
    _before?.dispose();
    _before = null;
  }

  @override
  void didUpdateWidget(FinishFade old) {
    super.didUpdateWidget(old);
    if (old.finish == widget.finish || !motionOn(context)) return;
    final box = _key.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize) return;
    try {
      _drop();
      _before = box.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      _c.forward(from: 0);
    } catch (_) {
      _before = null; // sem a foto, a troca é direta
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _before?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
        textDirection: TextDirection.ltr,
        fit: StackFit.passthrough,
        children: [
          RepaintBoundary(key: _key, child: widget.child),
          if (_before != null)
            Positioned.fill(
              child: IgnorePointer(
                child: FadeTransition(
                  opacity: Tween(begin: 1.0, end: 0.0).animate(CurvedAnimation(parent: _c, curve: const Interval(0.12, 1, curve: Curves.easeInOutCubic))),
                  child: RawImage(image: _before, fit: BoxFit.fill),
                ),
              ),
            ),
        ],
      );
}
