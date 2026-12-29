import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../domain/models.dart';
import '../services/home_widget.dart';
import '../services/recorder.dart';
import '../state/app_state.dart';
import 'screens/activity_detail_screen.dart';
import 'screens/dark_screen.dart';
import 'screens/evolution_screen.dart';
import 'screens/history_screen.dart';
import 'screens/home_screen.dart';
import 'screens/live_run_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/run_setup_screen.dart';
import 'widgets/glyphs.dart';
import 'widgets/pace_ui.dart';

/// Barra inferior com cinco seções; "Correr" fica em destaque no centro.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => HomeShellState();

  /// Funciona também a partir de telas abertas por cima (busca a barra ativa).
  static HomeShellState? of(BuildContext context) =>
      context.findAncestorStateOfType<HomeShellState>() ?? HomeShellState._current;
}

class HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  static HomeShellState? _current;
  int index = 0;

  @override
  void initState() {
    super.initState();
    _current = this;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (identical(_current, this)) _current = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkLaunchAction();
  }

  /// Aberto por fora: o botão "Correr" do widget vai direto para a tela de treino,
  /// e o aviso de fim do teste, para o resultado dele.
  Future<void> _checkLaunchAction() async {
    final a = await HomeWidget.takeLaunchAction();
    if (a == null || !mounted) return;
    final nav = Navigator.of(context);
    nav.popUntil((r) => r.isFirst);
    if (a == 'run') go(2);
    if (a == 'test') {
      go(4);
      nav.push(MaterialPageRoute(builder: (_) => const DarkScreen()));
    }
  }

  bool _checkedRecovery = false;

  void go(int i) => setState(() => index = i);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_checkedRecovery) {
      _checkedRecovery = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _checkLaunchAction();
        if (mounted) await _checkInterrupted();
      });
    }
  }

  /// O app fechou no meio de um treino. Se ele ainda valia, já continuou sozinho:
  /// é só mostrá-lo. Se ficou parado tempo demais, pergunta o que fazer.
  Future<void> _checkInterrupted() async {
    final app = context.read<AppState>();
    final rec = context.read<Recorder>();
    if (rec.isActive) {
      if (rec.woke) await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LiveRunScreen()));
      return;
    }
    final open = await app.db.listActivities(status: ActivityStatus.inProgress);
    if (open.isEmpty || !mounted) return;
    final a = open.first;
    final pts = await app.db.getPoints(a.id!);
    if (!mounted) return;
    final dist = pts.isEmpty ? 0.0 : pts.last.dist;
    final choice = await showGlass<String>(
      context: context,
      barrierDismissible: false,
      builder: (c) => GlassDialog(
        title: Text(a.isBike ? 'Pedal interrompido' : 'Corrida interrompida'),
        content: Text(
          '${a.isBike ? 'O pedal iniciado' : 'A corrida iniciada'} em ${Fmt.dateTime(a.start)} ficou sem gravação. '
          'O que foi feito até ali está salvo: ${Fmt.kmUnit(dist)}.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'discard'), child: const Text('Descartar')),
          TextButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Salvar como está')),
          GemButton(onPressed: () => Navigator.pop(c, 'resume'), child: const Text('Retomar')),
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'resume':
        await rec.resumeInterrupted(a);
        if (!mounted) return;
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LiveRunScreen()));
      case 'save':
        await rec.saveInterrupted(a);
        await app.reload();
        if (!mounted) return;
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ActivityDetailScreen(activityId: a.id!)));
      case 'discard':
        await rec.discardInterrupted(a);
        await app.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rec = context.watch<Recorder>();
    final pages = [
      const HomeScreen(),
      const HistoryScreen(),
      RunSetupScreen(active: index == 2),
      const EvolutionScreen(),
      const ProfileScreen(),
    ];
    return Scaffold(
      // A barra de baixo flutua: as telas passam por trás dela.
      extendBody: true,
      body: IndexedStack(
        index: index,
        // Abas escondidas não animam (nuvens, Guará, chuva).
        children: [for (final (i, w) in pages.indexed) TickerMode(enabled: i == index, child: w)],
      ),
      floatingActionButton: rec.isActive && index != 2 ? _LivePill(rec: rec) : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      bottomNavigationBar: PaceNavBar(index: index, onSelect: go),
    );
  }
}

/// Treino em andamento, visível em qualquer aba.
class _LivePill extends StatelessWidget {
  final Recorder rec;
  const _LivePill({required this.rec});

  @override
  Widget build(BuildContext context) {
    final paused = rec.state == RecState.paused;
    return GlassTap(
      spec: GlassSpec.gem(const Color(0xFF12281F), thick: 3.5, power: 0.6, tone: Pal.of(context).tone),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LiveRunScreen())),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 20, 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(shape: BoxShape.circle, color: paused ? const Color(0xFFA9C0B7) : PaceColors.youBright),
            ),
            const SizedBox(width: 10),
            Text(Fmt.km(rec.distance), style: numStyle(26, color: Colors.white, height: 1)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                paused ? 'km, pausado' : 'km, ${rec.isBike ? 'pedal' : 'corrida'} em andamento',
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: const TextStyle(color: Color(0xFFCFE3DA), fontWeight: FontWeight.w600, fontSize: 14.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Barra de baixo: uma lâmina de vidro que flutua sobre a tela, com quatro lugares
/// e, no meio, a pedra laranja de correr. Uma bolha corre até o lugar escolhido.
class PaceNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const PaceNavBar({super.key, required this.index, required this.onSelect});

  static const _items = [(Glyph.home, 'Início'), (Glyph.route, 'Histórico'), null, (Glyph.ridge, 'Evolução'), (Glyph.person, 'Perfil')];

  static const height = FootMist.bar - 8;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final motion = motionOn(context);
    final sport = context.watch<AppState>().sport;
    final below = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 8, 10, below + (below > 0 ? 8 : 14)),
      child: GlassFloat(
        radius: height / 2,
        child: SizedBox(
          height: height,
          child: LayoutBuilder(builder: (context, c) {
            const mid = 88.0, edge = 5.0;
            final side = (c.maxWidth - edge * 2 - mid) / 4;
            // A bolha é um pouco mais larga que o lugar, para o nome não encostar
            // na curva dela, e fica a meio dedo da pedra laranja. Nas pontas ela
            // acompanha a curva da barra; no meio, tem cantos menos redondos.
            final (left, wide, round) = switch (index) {
              0 => (edge - 1, side + 3, 29.0),
              1 => (edge + side - 2, side + 2, 25.0),
              2 => (edge + side * 2, mid, 29.0),
              3 => (edge + side * 2 + mid, side + 2, 25.0),
              _ => (edge + side * 3 + mid - 2, side + 3, 29.0),
            };
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: motion ? const Duration(milliseconds: 380) : Duration.zero,
                  curve: Curves.easeOutBack,
                  left: left,
                  width: wide,
                  top: 4,
                  bottom: 6,
                  child: AnimatedContainer(
                    duration: motion ? const Duration(milliseconds: 300) : Duration.zero,
                    decoration: GlassDeco(GlassSpec.blade(radius: round, tone: p.tone)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: edge),
                  child: Row(
                    children: [
                      for (final (i, it) in _items.indexed)
                        if (it == null) SizedBox(width: mid, child: Center(child: _go(sport.verb, p.tone))) else Expanded(child: _place(context, p, i, it.$1, it.$2)),
                    ],
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _go(String verb, GlassTone tone) => Semantics(
        button: true,
        label: verb,
        selected: index == 2,
        onTap: () => onSelect(2),
        excludeSemantics: true,
        child: SizedBox(
          key: const ValueKey('nav-2'),
          width: 78,
          height: 48,
          child: GlassTap(
            spec: GlassSpec.gem(PaceColors.go, thick: 3.5, tone: tone),
            onTap: () {
              HapticFeedback.selectionClick();
              onSelect(2);
            },
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(verb, maxLines: 1, style: wideStyle(14.5, color: PaceColors.onVivid, height: 1)),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _place(BuildContext context, Pal p, int i, Glyph glyph, String name) {
    final on = index == i;
    return Semantics(
      button: true,
      selected: on,
      label: name,
      onTap: () => onSelect(i),
      excludeSemantics: true,
      child: _PressScale(
        key: ValueKey('nav-$i'),
        onTap: () {
          if (!on) HapticFeedback.selectionClick();
          onSelect(i);
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PaceGlyph(glyph, size: 25, color: on ? (p.clear ? p.greenText : p.greenBar) : p.onFloat, solid: on),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  name,
                  maxLines: 1,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                  style: TextStyle(fontSize: 11.5, height: 1.15, letterSpacing: -0.1, fontWeight: on ? FontWeight.w700 : FontWeight.w600, color: on ? p.greenText : p.onFloat),
                ),
              ),
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }
}

/// Botão que "afunda" levemente ao toque (resposta imediata, sem mexer no layout).
class _PressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  const _PressScale({super.key, required this.child, required this.onTap});

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final motion = !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: motion ? const Duration(milliseconds: 110) : Duration.zero,
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
