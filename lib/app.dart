import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'services/recorder.dart';
import 'state/app_state.dart';
import 'ui/intro_overlay.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/shell.dart';
import 'ui/widgets/guara.dart';
import 'ui/world/sky.dart';
import 'ui/world/world_paint.dart';
import 'ui/world/world_scene.dart';

class PaceApp extends StatelessWidget {
  const PaceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PACE',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.light,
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Voltou ao app depois de um tempo fora: o Guará aparece de novo (modo "sempre").
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (_leftAt == null) context.read<Recorder>().onBackground();
      _leftAt ??= DateTime.now();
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
    if (app.error != null) {
      return Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(app.error!))));
    }
    if (!app.profile.isComplete) return const OnboardingScreen();
    return Stack(
      children: [
        const HomeShell(),
        if (app.showIntroNow) IntroOverlay(onDone: app.introShown),
      ],
    );
  }
}

/// Abertura enquanto o app carrega: o céu de agora e o Guará já correndo.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sky = SkyInfo.at(DateTime.now());
    return Scaffold(
      backgroundColor: sky.look.top,
      body: LayoutBuilder(builder: (context, c) {
        final horizon = c.maxHeight * 0.60;
        const guara = 168.0;
        return Stack(
          children: [
            Positioned.fill(
              child: StillScene(
                sceneKey: (skyKey(sky), 'abertura'),
                paint: (g, s) {
                  paintSky(g, s, horizon, sky);
                  paintSerra(g, s, horizon, sky);
                  paintField(g, s, horizon, sky.look);
                  paintSideTrack(g, s, horizon + 34, sky.look);
                  g.drawRect(
                    Rect.fromLTWH(0, 0, s.width, horizon),
                    Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, horizon), [const Color(0x59041510), const Color(0x00041510)]),
                  );
                },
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
            Positioned(
              left: 0,
              right: 0,
              top: horizon + (c.maxHeight - horizon - 34) * 0.46 + 34 - guara * 170 / 160,
              child: const Center(child: Guara(pose: GuaraPose.run, size: guara, semanticLabel: 'Carregando')),
            ),
          ],
        );
      }),
    );
  }
}
