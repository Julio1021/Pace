import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Como a cena está subindo com a rolagem, para quem é desenhado nela: [rise] são os
/// pontos que ela já subiu, e [gone] avisa que a parte de cima saiu da tela. No vidro
/// fosco nada disso muda.
class SceneRise extends InheritedWidget {
  final ValueListenable<double> rise;
  final ValueListenable<bool> gone;
  const SceneRise({super.key, required this.rise, required this.gone, required super.child});

  static SceneRise? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SceneRise>();

  @override
  bool updateShouldNotify(SceneRise old) => old.rise != rise || old.gone != gone;
}

/// O que está longe sobe mais devagar que o resto da cena: ao rolar, o céu e a serra
/// vão descendo por trás das árvores. [by] é quanto fica para trás, de 0 a 1.
class Lag extends StatelessWidget {
  final double by;
  final Widget child;
  const Lag({super.key, required this.by, required this.child});

  @override
  Widget build(BuildContext context) {
    final scene = SceneRise.of(context);
    if (scene == null) return child;
    return ValueListenableBuilder<double>(
      valueListenable: scene.rise,
      child: child,
      builder: (context, v, child) => Transform.translate(offset: Offset(0, v * by), child: child),
    );
  }
}

/// A parte de cima da cena: para de se mexer quando sai da tela.
class UpperScene extends StatelessWidget {
  final Widget child;
  const UpperScene({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final scene = SceneRise.of(context);
    if (scene == null) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: scene.gone,
      child: child,
      builder: (context, off, child) => TickerMode(enabled: !off, child: child!),
    );
  }
}
