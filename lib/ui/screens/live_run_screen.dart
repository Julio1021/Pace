import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../services/recorder.dart';
import '../../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/guara.dart';
import '../../services/run_notification.dart';
import '../widgets/route_widgets.dart';
import 'activity_detail_screen.dart';

/// Tela da corrida em andamento: números grandes, mapa e controles à prova de toque acidental.
class LiveRunScreen extends StatefulWidget {
  const LiveRunScreen({super.key});

  @override
  State<LiveRunScreen> createState() => _LiveRunScreenState();
}

class _LiveRunScreenState extends State<LiveRunScreen> {
  bool _locked = false;
  bool _showMap = false;
  bool _finishing = false;
  double _holdProgress = 0;
  final _map = MapController();
  int _lastPointCount = 0;
  bool? _notifOk;

  @override
  void initState() {
    super.initState();
    _checkNotif();
  }

  Future<void> _checkNotif() async {
    final ok = await RunNotification.allowed();
    if (mounted) setState(() => _notifOk = ok);
  }

  Future<void> _finish() async {
    if (_finishing) return;
    final rec = context.read<Recorder>();
    final app = context.read<AppState>();
    if (rec.distance < 50) {
      // Explica o que aconteceu com o GPS (o diagnóstico fica em Perfil).
      final why = rec.diag.raw > 0 && rec.diag.accepted >= 3 ? '' : '\n\n${rec.diag.explain()}';
      final keep = await confirmDialog(
        context,
        title: rec.isBike ? 'Pedal muito curto' : 'Corrida muito curta',
        message: 'Foram registrados só ${Fmt.integer(rec.distance)} m em ${Fmt.duration(rec.moving)}. '
            'Deseja salvar mesmo assim?$why',
        confirm: 'Salvar',
      );
      if (!keep) return;
    }
    setState(() => _finishing = true);
    final id = await rec.finish();
    await app.reload();
    rec.clear();
    if (!mounted || id == null) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => ActivityDetailScreen(activityId: id, justFinished: true)),
    );
  }

  Future<void> _discard() async {
    final ok = await confirmDialog(
      context,
      title: context.read<Recorder>().isBike ? 'Descartar pedal?' : 'Descartar corrida?',
      message: 'Tudo o que foi gravado neste treino será apagado.',
      confirm: 'Descartar',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await context.read<Recorder>().discard();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final rec = context.watch<Recorder>();
    final cs = Theme.of(context).colorScheme;
    final paused = rec.manuallyPaused || rec.autoPaused;

    if (!rec.isActive && !_finishing) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Nenhum treino em andamento.')),
      );
    }

    final route = rec.points.where((p) => !p.paused).map((p) => LatLng(p.lat, p.lon)).toList();
    final current = rec.points.isEmpty ? null : LatLng(rec.points.last.lat, rec.points.last.lon);
    if (_showMap && current != null && rec.points.length != _lastPointCount) {
      _lastPointCount = rec.points.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          _map.move(current, _map.camera.zoom);
        } catch (_) {}
      });
    }

    return Theme(
      data: buildTheme(Brightness.dark),
      child: Builder(builder: (context) => PopScope(
      canPop: !_locked,
      child: Scaffold(
        backgroundColor: PaceColors.bgDark,
        body: SafeArea(
          child: Column(
            children: [
              // Cabeçalho
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Minimizar',
                      onPressed: _locked ? null : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.keyboard_arrow_down),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            rec.manuallyPaused
                                ? 'PAUSADA'
                                : rec.autoPaused
                                    ? 'PAUSA AUTOMÁTICA'
                                    : rec.config.type.toUpperCase(),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.5,
                              color: paused ? PaceColors.orange : cs.primary,
                            ),
                          ),
                          if (_gpsLine(rec) case final g?)
                            Text(g, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: PaceColors.orange)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: _showMap ? 'Ver números' : 'Ver mapa',
                      onPressed: _locked ? null : () => setState(() => _showMap = !_showMap),
                      icon: Icon(_showMap ? Icons.speed : Icons.map_outlined),
                    ),
                  ],
                ),
              ),
              if (_notifOk == false)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Material(
                    color: const Color(0xFF2A2F3A),
                    borderRadius: BorderRadius.circular(14),
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.notifications_off_outlined, color: PaceColors.orange),
                      title: const Text('Notificações desativadas',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      subtitle: const Text('Ative para ver a corrida na tela de bloqueio.',
                          style: TextStyle(color: Colors.white70)),
                      trailing: TextButton(
                        onPressed: () async {
                          await RunNotification.openSettings();
                          await Future<void>.delayed(const Duration(seconds: 1));
                          _checkNotif();
                        },
                        child: const Text('Ativar'),
                      ),
                    ),
                  ),
                ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                transitionBuilder: (c, anim) => FadeTransition(
                  opacity: anim,
                  child: SizeTransition(sizeFactor: anim, child: c),
                ),
                child: rec.visibleCoachMessage == null
                    ? const SizedBox(key: ValueKey('none'), width: double.infinity)
                    : Padding(
                        key: ValueKey(rec.coachMessage),
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF16302A),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: PaceColors.mintBright.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              Guara(
                                pose: (rec.goalProgress ?? 0) >= 1 ? GuaraPose.celebrate : GuaraPose.run,
                                size: 54,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  rec.coachMessage!,
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
              Expanded(
                child: _showMap
                    ? Padding(
                        padding: const EdgeInsets.all(12),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: RouteMap(
                            points: route,
                            current: current,
                            controller: _map,
                            ghost: rec.ghostPosition == null ? null : LatLng(rec.ghostPosition!.$1, rec.ghostPosition!.$2),
                          ),
                        ),
                      )
                    : _Numbers(rec: rec),
              ),
              if (_showMap && rec.ghost != null)
                Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: _GhostChip(rec: rec)),
              if (_showMap)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    children: [
                      Expanded(child: _Mini(label: 'Tempo', value: Fmt.duration(rec.moving))),
                      Expanded(child: _Mini(label: 'km', value: Fmt.km(rec.distance))),
                      Expanded(
                          child: rec.isBike
                              ? _Mini(label: 'km/h', value: Fmt.kmh(rec.currentKmh))
                              : _Mini(label: 'Pace', value: Fmt.pace(rec.currentPace))),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              _Controls(
                locked: _locked,
                paused: rec.manuallyPaused,
                finishing: _finishing,
                holdProgress: _holdProgress,
                onLock: () {
                  HapticFeedback.selectionClick();
                  setState(() => _locked = !_locked);
                },
                onPauseResume: () => rec.manuallyPaused ? rec.resume() : rec.pause(),
                onLap: rec.markLap,
                onHold: (v) => setState(() => _holdProgress = v),
                onFinish: _finish,
                onDiscard: _discard,
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    )),
    );
  }
}

class _Numbers extends StatelessWidget {
  final Recorder rec;
  const _Numbers({required this.rec});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final goal = rec.goalProgress;
    final bike = rec.isBike;
    return LayoutBuilder(builder: (context, c) {
      // Tamanhos pela altura disponível: o essencial lido de relance, correndo.
      final big = (c.maxHeight * 0.2).clamp(56.0, 110.0);
      final hero = (big * 0.5).clamp(34.0, 56.0);
      final label = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: cs.onSurfaceVariant);
      return Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // 1) Distância
          Semantics(
            label: 'Distância ${Fmt.km(rec.distance)} quilômetros',
            excludeSemantics: true,
            child: Column(
              children: [
                Text('DISTÂNCIA', style: label),
                // Margem lateral: números com 2 dígitos de km não encostam nas bordas.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: FittedBox(
                    child: Text(Fmt.km(rec.distance), style: numStyle(big * 1.15, color: Colors.white, height: 1.05)),
                  ),
                ),
                Text('quilômetros', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          // 2) Tempo e ritmo do momento, lado a lado e grandes
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Hero(
                      label: 'TEMPO',
                      value: Fmt.duration(rec.moving),
                      color: const Color(0xFFB9A6FF),
                      size: hero,
                      note: 'total ${Fmt.duration(rec.elapsed)}',
                    ),
                  ),
                  VerticalDivider(width: 24, thickness: 1, color: Colors.white.withValues(alpha: 0.1)),
                  Expanded(
                    child: bike
                        ? _Hero(label: 'VELOCIDADE', value: Fmt.kmh(rec.currentKmh), unit: 'km/h', color: const Color(0xFFFFB27A), size: hero)
                        : _Hero(label: 'PACE ATUAL', value: Fmt.pace(rec.currentPace), unit: '/km', color: const Color(0xFFFFB27A), size: hero),
                  ),
                ],
              ),
            ),
          ),
          if (rec.ghost != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _GhostChip(rec: rec)),
          if (goal != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: goal,
                      minHeight: 8,
                      color: goal >= 1 ? cs.secondary : cs.primary,
                      backgroundColor: cs.onSurface.withValues(alpha: 0.08),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(goal >= 1 ? 'Meta atingida!' : 'Meta: ${Fmt.percent(goal)}',
                      style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          // 3) Números de apoio, menores
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: bike
                  ? [
                      Expanded(child: _Mini(label: 'Média', value: Fmt.kmh(rec.avgKmh), unit: 'km/h', small: true)),
                      Expanded(child: _Mini(label: 'Máxima', value: Fmt.kmh(rec.maxKmh), unit: 'km/h', small: true)),
                      Expanded(child: _Mini(label: 'Calorias', value: Fmt.integer(rec.calories), unit: 'kcal', small: true)),
                    ]
                  : [
                      Expanded(child: _Mini(label: 'Pace médio', value: Fmt.pace(rec.avgPace), unit: '/km', small: true)),
                      Expanded(
                        child: _Mini(
                          label: rec.laps.isEmpty ? 'Km atual' : 'Volta ${rec.laps.length + 1}',
                          value: Fmt.km(rec.laps.isEmpty ? rec.distance % 1000 : rec.lapDistance),
                          unit: 'km',
                          small: true,
                        ),
                      ),
                      Expanded(child: _Mini(label: 'Calorias', value: Fmt.integer(rec.calories), unit: 'kcal', small: true)),
                    ],
            ),
          ),
        ],
      );
    });
  }
}

/// Número de destaque da corrida (tempo e pace), sem caixa em volta.
class _Hero extends StatelessWidget {
  final String label;
  final String value;
  final String? unit;
  final String? note;
  final Color color;
  final double size;
  const _Hero({required this.label, required this.value, required this.color, required this.size, this.unit, this.note});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: '$label $value ${unit ?? ''}',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: cs.onSurfaceVariant)),
          const SizedBox(height: 2),
          FittedBox(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(value, style: numStyle(size, color: color, height: 1.1)),
                if (unit != null) ...[
                  const SizedBox(width: 3),
                  Text(unit!, style: TextStyle(fontSize: size * 0.3, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
                ],
              ],
            ),
          ),
          if (note != null) Text(note!, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  final String label;
  final String value;
  final String? unit;
  final bool small;
  const _Mini({required this.label, required this.value, this.unit, this.small = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        FittedBox(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(value,
                  style: TextStyle(
                      fontSize: small ? 22 : 28, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()])),
              if (unit != null) ...[
                const SizedBox(width: 2),
                Text(unit!, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ],
            ],
          ),
        ),
        Text(label, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant), maxLines: 1),
      ],
    );
  }
}

class _Controls extends StatelessWidget {
  final bool locked;
  final bool paused;
  final bool finishing;
  final double holdProgress;
  final VoidCallback onLock;
  final VoidCallback onPauseResume;
  final VoidCallback onLap;
  final ValueChanged<double> onHold;
  final VoidCallback onFinish;
  final VoidCallback onDiscard;

  const _Controls({
    required this.locked,
    required this.paused,
    required this.finishing,
    required this.holdProgress,
    required this.onLock,
    required this.onPauseResume,
    required this.onLap,
    required this.onHold,
    required this.onFinish,
    required this.onDiscard,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (finishing) return const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator());
    if (locked) {
      return Column(
        children: [
          _HoldButton(
            size: 84,
            color: cs.onSurface.withValues(alpha: 0.12),
            icon: Icons.lock,
            iconColor: cs.onSurface,
            label: 'Segure para desbloquear',
            action: 'Desbloquear',
            onDone: onLock,
          ),
        ],
      );
    }
    final main = Semantics(
      button: true,
      label: paused ? 'Retomar' : 'Pausar',
      child: GestureDetector(
        onTap: () {
          HapticFeedback.mediumImpact();
          onPauseResume();
        },
        child: Container(
          width: 92,
          height: 92,
          decoration: BoxDecoration(
            color: paused ? PaceColors.mintBright : const Color(0xFFFF9D5C),
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 12, offset: const Offset(0, 4))],
          ),
          child: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 48, color: PaceColors.bgDark),
        ),
      ),
    );
    // Correndo: Bloquear · Pausar · Volta. Pausado: Descartar · Retomar · Encerrar.
    return Column(
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: Row(
            key: ValueKey(paused),
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: paused
                ? [
                    SizedBox(width: 84, child: Center(child: _Round(icon: Icons.delete_outline, label: 'Descartar', onTap: onDiscard))),
                    main,
                    SizedBox(
                      width: 84,
                      child: Center(
                        child: _HoldButton(
                          size: 64,
                          color: PaceColors.red,
                          icon: Icons.stop,
                          iconColor: Colors.white,
                          label: 'Encerrar',
                          onDone: onFinish,
                        ),
                      ),
                    ),
                  ]
                : [
                    SizedBox(width: 84, child: Center(child: _Round(icon: Icons.lock_open, label: 'Bloquear', onTap: onLock))),
                    main,
                    SizedBox(width: 84, child: Center(child: _Round(icon: Icons.flag, label: 'Volta', onTap: onLap))),
                  ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            paused ? 'Segure o botão vermelho para encerrar e salvar' : 'Pause para encerrar ou descartar',
            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _Round extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _Round({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton.filledTonal(
            onPressed: onTap,
            tooltip: label,
            iconSize: 26,
            style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
            icon: Icon(icon),
          ),
          ExcludeSemantics(child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant))),
        ],
      ),
    );
  }
}

/// Botão que só dispara depois de segurado por 1,2 s (evita toques acidentais).
class _HoldButton extends StatefulWidget {
  final double size;
  final Color color;
  final IconData icon;
  final Color iconColor;
  final String label;

  /// Nome da ação (para o aviso e a confirmação); por padrão, o rótulo.
  final String? action;
  final VoidCallback onDone;

  const _HoldButton({
    this.action,
    required this.size,
    required this.color,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onDone,
  });

  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        HapticFeedback.heavyImpact();
        widget.onDone();
        _c.reset();
      }
    });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Toque rápido (sem segurar): explica o gesto.
  void _hint() {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Segure o botão para ${(widget.action ?? widget.label).toLowerCase()}'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ));
  }

  /// Alternativa ao "segurar" para leitores de tela: confirma num diálogo.
  Future<void> _confirm() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${widget.action ?? widget.label}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(widget.action ?? widget.label)),
        ],
      ),
    );
    if (ok == true && mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: widget.action ?? widget.label,
          hint: 'segure para confirmar',
          onTap: _confirm,
          excludeSemantics: true,
          child: GestureDetector(
          onTapDown: (_) => _c.forward(),
          onTapUp: (_) {
            if (_c.value < 0.35) _hint();
            _c.reverse();
          },
          onTapCancel: () => _c.reverse(),
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => SizedBox(
              width: widget.size,
              height: widget.size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle)),
                  SizedBox(
                    width: widget.size,
                    height: widget.size,
                    child: CircularProgressIndicator(
                      value: _c.value,
                      strokeWidth: 4,
                      color: cs.primary,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                  Icon(widget.icon, color: widget.iconColor, size: widget.size * 0.45),
                ],
              ),
            ),
          ),
        ),
        ),
        const SizedBox(height: 2),
        ExcludeSemantics(child: Text(widget.label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant))),
      ],
    );
  }
}

/// Linha de aviso do GPS na tela da corrida.
String? _gpsLine(Recorder rec) {
  final silent = rec.gpsSilentSec;
  if (silent != null && silent >= 8) return 'Sem sinal do GPS há $silent s · reconectando…';
  final noFix = rec.gpsNoFixSec;
  if (noFix != null && noFix >= 15) {
    return rec.rescueMode ? 'Sinal fraco · modo resgate ligado' : 'Sinal de GPS fraco há $noFix s';
  }
  return rec.gpsWarning;
}

/// Placar contra o fantasma: quem está na frente, por quanto, e a distância entre vocês.
class _GhostChip extends StatelessWidget {
  final Recorder rec;
  const _GhostChip({required this.rec});

  @override
  Widget build(BuildContext context) {
    final g = rec.ghost!;
    final d = rec.ghostDelta;
    final done = rec.ghostDone;
    final ahead = d != null && d < 0;
    final even = d == null || d.abs() < 3;
    final color = even ? const Color(0xFFB4C0D0) : (ahead ? PaceColors.mintBright : const Color(0xFFFF8A80));
    final gap = (rec.distance - (rec.ghostDistance ?? rec.distance)).round();
    final String title;
    if (d == null) {
      title = 'Fantasma aquecendo…';
    } else if (done) {
      title = d <= 0 ? 'Venceu por ${Fmt.duration(d.abs())}' : 'Fantasma chegou ${Fmt.duration(d.abs())} antes';
    } else if (even) {
      title = 'Lado a lado com o fantasma';
    } else {
      title = ahead ? '${Fmt.duration(d.abs())} à frente' : '${Fmt.duration(d.abs())} atrás';
    }
    final sub = g.isPace
        ? 'Alvo ${Fmt.pace(g.paceSecPerKm)} /km'
        : done
            ? '${g.label} · ${Fmt.kmUnit(g.totalDist)}'
            : '${g.label} · ${gap == 0 ? 'mesma distância' : '${gap > 0 ? '+' : '−'}${gap.abs()} m'}';
    return Semantics(
      liveRegion: true,
      label: 'Fantasma: $title. $sub',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            const Opacity(opacity: 0.6, child: Guara(pose: GuaraPose.run, size: 40)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: color)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Color(0xFFB4C0D0))),
                ],
              ),
            ),
            Icon(
              done ? Icons.flag_rounded : (even ? Icons.drag_handle_rounded : (ahead ? Icons.trending_up_rounded : Icons.trending_down_rounded)),
              color: color,
            ),
          ],
        ),
      ),
    );
  }
}
