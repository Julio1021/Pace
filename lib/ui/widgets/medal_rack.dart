import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/achievements.dart';
import '../world/noise.dart';
import 'achievement_widgets.dart';
import 'pace_ui.dart';

/// Porta-medalhas: uma barra na parede com as medalhas de um grupo. Ao
/// deslizar a barra, elas balançam nas fitas como se tivessem peso.
class MedalRail extends StatefulWidget {
  final String title;
  final List<Achievement> items;
  final ValueChanged<Achievement> onTap;
  const MedalRail({super.key, required this.title, required this.items, required this.onTap});

  @override
  State<MedalRail> createState() => _MedalRailState();
}

class _MedalRailState extends State<MedalRail> with SingleTickerProviderStateMixin {
  static const _item = 112.0, _medal = 84.0, _bar = 8.0;

  final _scroll = ScrollController();
  late final Ticker _ticker = createTicker(_step);
  final _tick = ValueNotifier<int>(0);
  late final List<double> _angle = List.filled(widget.items.length, 0);
  late final List<double> _speed = List.filled(widget.items.length, 0);
  Duration _last = Duration.zero;
  double _offset = 0, _pull = 0;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      // Velocidade da barra vira empurrão nas medalhas (elas ficam para trás).
      _pull += _scroll.offset - _offset;
      _offset = _scroll.offset;
      _wake();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || !motionOn(context)) return;
    _started = true;
    for (var i = 0; i < _speed.length; i++) {
      _speed[i] = 1.5 * (hash01(i * 7 + widget.title.length) - 0.35);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _wake());
  }

  void _wake() {
    if (!mounted || !motionOn(context) || _ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  double _barSpeed = 0;

  void _step(Duration now) {
    final dt = _last == Duration.zero ? 1 / 60 : ((now - _last).inMicroseconds / 1e6).clamp(0.001, 0.033);
    _last = now;
    final v = _pull / dt;
    _pull = 0;
    final kick = -(v - _barSpeed) * 0.0019;
    _barSpeed = v;
    var energy = 0.0;
    for (var i = 0; i < _angle.length; i++) {
      final w = 5.4 + 1.1 * hash01(i * 13 + 3);
      _speed[i] += kick - (w * w * math.sin(_angle[i]) + 1.35 * _speed[i]) * dt;
      _angle[i] += _speed[i] * dt;
      if (_angle[i].abs() > 0.62) {
        _angle[i] = _angle[i].clamp(-0.62, 0.62);
        _speed[i] *= -0.25;
      }
      energy += _speed[i].abs() + _angle[i].abs() * 4;
    }
    _tick.value++;
    if (energy < 0.02 * _angle.length && v == 0) {
      for (var i = 0; i < _angle.length; i++) {
        _angle[i] = 0;
        _speed[i] = 0;
      }
      _tick.value++;
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scroll.dispose();
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    final got = widget.items.where((b) => b.unlocked).length;
    final medalH = BadgeMedal.heightFor(_medal, hang: true);
    final line = 28.0 * k;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Nome e contagem na mesma linha de base, com folga para as pernas do
        // "p" e do "g" não encostarem na barra.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SizedBox(
            height: line,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Baseline(
                    baseline: line - 8 * k,
                    baselineType: TextBaseline.alphabetic,
                    child: Text(widget.title, maxLines: 1, overflow: TextOverflow.visible, softWrap: false, style: wideStyle(21, color: p.ink, height: 1)),
                  ),
                ),
                Baseline(
                  baseline: line - 8 * k,
                  baselineType: TextBaseline.alphabetic,
                  child: Text('$got de ${widget.items.length}', style: numStyle(18, color: p.muted, weight: FontWeight.w500, height: 1)),
                ),
              ],
            ),
          ),
        ),
        Container(
          height: _bar,
          decoration: p.clear
              // Um tubo de vidro claro, com a luz no alto.
              ? const BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF2F4FFFC), Color(0xA68FB9B4)]),
                  border: Border(bottom: BorderSide(color: Color(0x73001216), width: 1.2)),
                )
              : BoxDecoration(
                  color: p.ink,
                  border: Border(top: BorderSide(color: p.ink, width: 1.5), bottom: const BorderSide(color: Color(0xFF3E5A50), width: 1.2)),
                ),
        ),
        SizedBox(
          height: medalH + 8 + 36 * k + 19 * k,
          child: ListView.builder(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemExtent: _item,
            itemCount: widget.items.length,
            itemBuilder: (context, i) {
              final b = widget.items[i];
              final medal = RepaintBoundary(child: BadgeMedal(badge: b, size: _medal, hang: true));
              return Semantics(
                button: true,
                label: '${b.title}, ${b.unlocked ? 'conquistada em ${Fmt.date(b.unlockedAt!)}' : b.progressText ?? 'ainda não conquistada'}',
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(Radii.tile),
                  onTap: () => widget.onTap(b),
                  child: Column(
                    children: [
                      SizedBox(
                        height: medalH,
                        child: b.unlocked
                            ? ValueListenableBuilder<int>(
                                valueListenable: _tick,
                                child: medal,
                                builder: (context, _, child) => Transform.rotate(angle: _angle[i], alignment: Alignment.topCenter, child: child),
                              )
                            : medal,
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          b.title,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, height: 1.24, fontWeight: FontWeight.w600, color: b.unlocked ? p.ink : p.muted),
                        ),
                      ),
                      if (b.unlocked || b.progressText != null)
                        Text(
                          b.unlocked ? '${Fmt.monthShort(b.unlockedAt!.toLocal()).toLowerCase()} ${b.unlockedAt!.toLocal().year}' : b.progressText!.replaceFirst('Seu melhor: ', 'melhor '),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, height: 1.3, color: p.muted),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
