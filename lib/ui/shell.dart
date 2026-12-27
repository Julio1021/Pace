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

  /// Aberto pelo botão "Correr" do widget: vai direto para a tela de treino.
  Future<void> _checkLaunchAction() async {
    final a = await HomeWidget.takeLaunchAction();
    if (a != 'run' || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    go(2);
  }

  bool _checkedRecovery = false;

  void go(int i) => setState(() => index = i);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_checkedRecovery) {
      _checkedRecovery = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkLaunchAction();
        _checkInterrupted();
      });
    }
  }

  /// Se o app fechou no meio de uma corrida, oferece retomar ou salvar.
  Future<void> _checkInterrupted() async {
    final app = context.read<AppState>();
    final rec = context.read<Recorder>();
    if (rec.isActive) return;
    final open = await app.db.listActivities(status: ActivityStatus.inProgress);
    if (open.isEmpty || !mounted) return;
    final a = open.first;
    final pts = await app.db.getPoints(a.id!);
    if (!mounted) return;
    final dist = pts.isEmpty ? 0.0 : pts.last.dist;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: const Text('Corrida interrompida'),
        content: Text(
          'Uma corrida iniciada em ${Fmt.dateTime(a.start)} não foi encerrada '
          '(${Fmt.kmUnit(dist)} gravados). O que deseja fazer?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'discard'), child: const Text('Descartar')),
          TextButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Salvar como está')),
          FilledButton(onPressed: () => Navigator.pop(c, 'resume'), child: const Text('Retomar')),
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
        await Recorder.finalizeActivity(app.db, a.id!, weightKg: app.profile.weightForCalc);
        await app.reload();
        if (!mounted) return;
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ActivityDetailScreen(activityId: a.id!)));
      case 'discard':
        await app.db.deleteActivity(a.id!);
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
    return Material(
      color: PaceColors.bgDark,
      shape: const StadiumBorder(),
      elevation: 6,
      child: InkWell(
        customBorder: const StadiumBorder(),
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
      ),
    );
  }
}

/// Barra de baixo: quatro lugares e, no meio, a cápsula de correr.
class PaceNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const PaceNavBar({super.key, required this.index, required this.onSelect});

  static const _items = [(Glyph.track, 'Início'), (Glyph.route, 'Histórico'), null, (Glyph.ridge, 'Evolução'), (Glyph.person, 'Perfil')];

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final motion = motionOn(context);
    final sport = context.watch<AppState>().sport;
    return Material(
      color: p.card,
      child: SafeArea(
        top: false,
        child: LayoutBuilder(builder: (context, c) {
          const mid = 96.0;
          final side = (c.maxWidth - 16 - mid) / 4;
          double center(int i) => 8 + switch (i) { 0 => side * 0.5, 1 => side * 1.5, 3 => side * 2.5 + mid, _ => side * 3.5 + mid };
          return SizedBox(
            height: 70,
            child: Stack(
              children: [
                // Marca da aba: corre pela borda de cima, como numa raia.
                AnimatedPositioned(
                  duration: motion ? const Duration(milliseconds: 280) : Duration.zero,
                  curve: Curves.easeOutCubic,
                  left: index == 2 ? c.maxWidth / 2 - 11 : center(index) - 11,
                  top: 0,
                  child: AnimatedOpacity(
                    opacity: index == 2 ? 0 : 1,
                    duration: motion ? const Duration(milliseconds: 160) : Duration.zero,
                    child: Container(
                      width: 22,
                      height: 4,
                      decoration: const BoxDecoration(color: PaceColors.mint, borderRadius: BorderRadius.vertical(bottom: Radius.circular(4))),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      for (final (i, it) in _items.indexed)
                        if (it == null)
                          SizedBox(
                            width: mid,
                            child: Center(
                              child: Semantics(
                                button: true,
                                label: sport.verb,
                                selected: index == 2,
                                onTap: () => onSelect(2),
                                excludeSemantics: true,
                                child: _PressScale(
                                  key: const ValueKey('nav-2'),
                                  onTap: () => onSelect(2),
                                  child: Container(
                                    width: 84,
                                    height: 50,
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    decoration: BoxDecoration(
                                      color: PaceColors.mintInk,
                                      borderRadius: BorderRadius.circular(25),
                                      border: Border.all(color: index == 2 ? PaceColors.mint : PaceColors.mintInk, width: 3),
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(sport.verb, maxLines: 1, style: wideStyle(14.5, color: Colors.white, height: 1)),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: index == i,
                              label: it.$2,
                              onTap: () => onSelect(i),
                              excludeSemantics: true,
                              child: InkResponse(
                                key: ValueKey('nav-$i'),
                                radius: 40,
                                onTap: () {
                                  if (index != i) HapticFeedback.selectionClick();
                                  onSelect(i);
                                },
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const SizedBox(height: 3),
                                    PaceGlyph(it.$1, color: index == i ? p.mintText : p.muted, solid: index == i),
                                    const SizedBox(height: 4),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        it.$2,
                                        maxLines: 1,
                                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                                        style: TextStyle(fontSize: 12, height: 1.15, fontWeight: index == i ? FontWeight.w700 : FontWeight.w600, color: index == i ? p.mintText : p.muted),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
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
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: motion ? const Duration(milliseconds: 110) : Duration.zero,
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
