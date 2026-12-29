import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'services/recorder.dart';
import 'state/app_state.dart';
import 'ui/glass/backdrop.dart';
import 'ui/glass/glass.dart';
import 'ui/glass/tilt.dart';
import 'ui/intro_overlay.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/shell.dart';
import 'ui/widgets/guara.dart';
import 'ui/widgets/look_change.dart';
import 'ui/world/scenery.dart';
import 'ui/world/sky.dart';
import 'ui/world/trail.dart';
import 'ui/world/trail_scene.dart';

class PaceApp extends StatelessWidget {
  const PaceApp({super.key});

  static final _themes = <(GlassFinish, Accent), ThemeData>{};

  @override
  Widget build(BuildContext context) {
    final (finish, accent) = context.select<AppState, (GlassFinish, Accent)>((a) => (a.finish, a.accent));
    Backdrop.clear = finish == GlassFinish.clear;
    return MaterialApp(
      title: 'PACE',
      debugShowCheckedModeBanner: false,
      theme: _themes[(finish, accent)] ??= buildTheme(finish == GlassFinish.clear ? GlassTone.clear : GlassTone.day, Greens.of(accent)),
      // Quem faz a passagem de um visual para o outro é o [LookChange].
      themeAnimationDuration: Duration.zero,
      builder: (context, child) => LookChange(finish: finish, accent: accent, child: child!),
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const RootGate(),
    );
  }
}

/// Abertura → perfil (primeiro uso) → app.
class RootGate extends StatefulWidget {
  const RootGate({super.key});

  @override
  State<RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<RootGate> with WidgetsBindingObserver {
  DateTime? _leftAt;

  /// O app está na frente: só então o sensor da luz do vidro fica ligado.
  bool _front = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Num app que voltou sozinho, as telas nascem depois do aviso de "app na frente".
    final rec = context.read<Recorder>();
    WidgetsBinding.instance.addPostFrameCallback((_) => rec.onForeground());
  }

  @override
  void dispose() {
    MovingLight.follow(false);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _light() => MovingLight.follow(_front && context.read<AppState>().movingLight && !context.read<Recorder>().isActive && !MediaQuery.disableAnimationsOf(context));

  /// Voltou ao app depois de um tempo fora: o Guará aparece de novo (modo "sempre").
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _front = state == AppLifecycleState.resumed;
    _light();
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      final rec = context.read<Recorder>();
      if (_leftAt == null) rec.onBackground();
      _leftAt ??= DateTime.now();
      if (rec.isActive) Scenery.instance.rest();
    } else if (state == AppLifecycleState.resumed) {
      if (_leftAt != null) context.read<Recorder>().onForeground();
      final left = _leftAt;
      _leftAt = null;
      if (left == null) return;
      context.read<AppState>().appResumed(DateTime.now().difference(left), recording: context.read<Recorder>().isActive);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (!app.ready) return const SplashScreen();
    context.select<Recorder, bool>((r) => r.isActive);
    _light();
    // A paisagem da hora já fica pronta para a primeira página que abrir.
    Backdrop.hour.sync(context);
    if (app.error != null) {
      return Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(app.error!))));
    }
    if (!app.profile.isComplete) return const OnboardingScreen();
    return Stack(
      children: [
        // O Início espera o recado terminar: aí o Guará sai correndo.
        TickerMode(enabled: !app.showIntroNow, child: const HomeShell()),
        if (app.showIntroNow) IntroOverlay(onDone: app.introShown),
      ],
    );
  }
}

/// Abertura enquanto o app carrega: a trilha do lago sob o céu de agora e o
/// Guará já correndo.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sky = SkyInfo.at(DateTime.now());
    return Scaffold(
      backgroundColor: sky.look.top,
      body: LayoutBuilder(builder: (context, c) {
        const guara = 168.0, unit = guara / 99;
        final ground = c.maxHeight * 0.74 - 20;
        return Stack(
          children: [
            Positioned.fill(
              child: TrailScene(
                sky: sky,
                horizon: ground - 40 * unit,
                ground: ground,
                scale: unit,
                cam: () => Trail.flowers,
                body: const Offset(0.84, 0.17),
                weight: 0.46,
                clear: c.maxHeight * 0.24 + 96,
                runner: Positioned(
                  left: 0,
                  right: 0,
                  top: ground + Trail.feet * unit + guara * 0.045 - guara * 170 / 160,
                  child: Center(child: SceneLight(look: sky.look, child: const Guara(pose: GuaraPose.run, size: guara, semanticLabel: 'Carregando'))),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: c.maxHeight * 0.24,
              child: Column(
                children: [
                  Text('PACE', style: wideStyle(56, color: Colors.white, height: 1)),
                  const SizedBox(height: 6),
                  const Text('Bora correr?', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }
}
