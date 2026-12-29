import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../services/phone.dart';
import '../../services/recorder.dart';
import '../../services/run_notification.dart';
import '../../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/guara.dart';
import '../widgets/live_paint.dart';
import '../widgets/pace_ui.dart';
import '../widgets/route_widgets.dart';
import '../world/guara_rig.dart' show GuaraFace;
import '../world/scenery.dart';
import 'activity_detail_screen.dart';

/// Treino em andamento, feito para ler correndo: números de placar, a borda
/// da tela como a rua do quarteirão (1 km = 1 volta) e controles à prova de toque acidental.
class LiveRunScreen extends StatefulWidget {
  const LiveRunScreen({super.key});

  @override
  State<LiveRunScreen> createState() => _LiveRunScreenState();
}

class _LiveRunScreenState extends State<LiveRunScreen> {
  bool _locked = false;
  bool _showMap = false;
  bool _finishing = false;
  final _map = MapController();
  int _lastPointCount = 0;
  bool? _notifOk;

  /// Com esta tela na frente, a paisagem das outras só ocuparia memória.
  Timer? _free;

  @override
  void initState() {
    super.initState();
    _free = Timer(const Duration(milliseconds: 900), Scenery.instance.rest);
    _checkNotif();
  }

  @override
  void dispose() {
    _free?.cancel();
    super.dispose();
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

    final paused = rec.manuallyPaused || rec.autoPaused;
    final d = rec.ghostDelta;
    // O fundo esquenta quando você está atrás do fantasma ou do alvo.
    final glow = paused
        ? const Color(0xFF16241F)
        : (rec.ghost != null && d != null && d >= 3)
            ? const Color(0xFF3B2712)
            : const Color(0xFF0F3B2D);
    final mq = MediaQuery.of(context);
    // Com os três botões do Android no pé, o anel fica todo acima deles; com a
    // barrinha dos gestos, pode encostar nela.
    final foot = mq.padding.bottom >= 40 ? mq.padding.bottom : mq.padding.bottom * 0.6;
    final ring = EdgeInsets.fromLTRB(9, mq.padding.top + 9, 9, 9 + foot);

    return Theme(
      data: nightTheme(context),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBars(lightStatus: true, nav: PaceColors.bgDark),
        child: PopScope(
          canPop: !_locked,
          child: Scaffold(
            backgroundColor: PaceColors.bgDark,
            body: Stack(
              children: [
                Positioned.fill(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 900),
                    decoration: BoxDecoration(
                      gradient: RadialGradient(center: const Alignment(0, -0.5), radius: 1.25, colors: [glow, PaceColors.bgDark]),
                    ),
                  ),
                ),
                Positioned.fill(child: LapRing(km: rec.distance / 1000, paused: paused, inset: ring)),
                Padding(
                  padding: EdgeInsets.fromLTRB(ring.left + 21, ring.top + 20, ring.right + 21, ring.bottom + 24),
                  child: Column(
                    children: [
                      _TopBar(
                        rec: rec,
                        paused: paused,
                        locked: _locked,
                        showMap: _showMap,
                        onClose: () => Navigator.of(context).pop(),
                        onMap: () => setState(() => _showMap = !_showMap),
                      ),
                      Expanded(
                        child: _showMap
                            ? _MapView(rec: rec, route: route, current: current, controller: _map)
                            : _Numbers(rec: rec),
                      ),
                      _Slot(rec: rec, notifOff: _notifOk == false, onNotif: () async {
                        await RunNotification.openSettings();
                        await Future<void>.delayed(const Duration(seconds: 1));
                        _checkNotif();
                      }),
                      const SizedBox(height: 12),
                      _Controls(
                        locked: _locked,
                        paused: rec.manuallyPaused,
                        finishing: _finishing,
                        bike: rec.isBike,
                        onLock: () {
                          HapticFeedback.selectionClick();
                          setState(() => _locked = !_locked);
                        },
                        onPauseResume: () => rec.manuallyPaused ? rec.resume() : rec.pause(),
                        onLap: rec.markLap,
                        onFinish: _finish,
                        onDiscard: _discard,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final Recorder rec;
  final bool paused, locked, showMap;
  final VoidCallback onClose, onMap;
  const _TopBar({required this.rec, required this.paused, required this.locked, required this.showMap, required this.onClose, required this.onMap});

  @override
  Widget build(BuildContext context) {
    final gps = _gpsLine(rec);
    final title = rec.manuallyPaused
        ? 'Pausado'
        : rec.autoPaused
            ? 'Pausa automática'
            : rec.config.type;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          IconButton(
            tooltip: 'Minimizar',
            onPressed: locked ? null : onClose,
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(title, style: TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w700, color: paused ? PaceColors.youBright : Colors.white)),
                ),
                if (gps != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(gps, style: const TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w600, color: PaceColors.youBright)),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: showMap ? 'Ver números' : 'Ver mapa',
            onPressed: locked ? null : onMap,
            icon: Icon(showMap ? Icons.speed_rounded : Icons.map_outlined, size: 26),
          ),
        ],
      ),
    );
  }
}

/// Número de placar centralizado, com o nome embaixo.
class _Big extends StatelessWidget {
  final String value, label;
  final double size;
  final Color color;
  final String? note;
  const _Big({required this.value, required this.label, required this.size, this.color = Colors.white, this.note});

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$label $value',
        excludeSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, maxLines: 1, textScaler: TextScaler.noScaling, style: numStyle(size, color: color, height: 1.02)),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(note == null ? label : '$label, $note', maxLines: 1, style: const TextStyle(fontSize: 14, height: 1.25, fontWeight: FontWeight.w500, color: Color(0xFFB5CBC2))),
            ),
          ],
        ),
      );
}

class _Numbers extends StatelessWidget {
  final Recorder rec;
  const _Numbers({required this.rec});

  @override
  Widget build(BuildContext context) {
    final bike = rec.isBike;
    final goal = rec.goalProgress;
    final cfg = rec.config;
    final ghost = rec.ghost;
    final ref = ghost != null && ghost.isPace ? ghost.paceSecPerKm : rec.avgPace;
    final cur = rec.currentPace;
    // Cor só quando há contra o que comparar.
    final green = Pal.of(context).greens.bright;
    Color paceColor = Colors.white;
    if (ghost != null && ghost.isPace && cur != null && ref != null) {
      if (cur <= ref - 3) paceColor = green;
      if (cur >= ref + 6) paceColor = PaceColors.youBright;
    }
    final away = rec.elapsed - rec.moving;
    final km = Fmt.km(rec.distance);
    return LayoutBuilder(builder: (context, c) {
      // Tamanhos pela altura disponível: o essencial lido de relance.
      final k = (c.maxHeight / 470).clamp(0.62, 1.2);
      return Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Semantics(
            label: 'Distância $km quilômetros',
            excludeSemantics: true,
            child: Column(
              children: [
                SizedBox(
                  height: 160 * k,
                  width: double.infinity,
                  child: FittedBox(
                    child: Text(km, maxLines: 1, textScaler: TextScaler.noScaling, style: numStyle(180, color: Colors.white, height: 0.94)),
                  ),
                ),
                // A perna da vírgula passa da linha: a folga evita que ela encoste no nome.
                SizedBox(height: 9 * k),
                Text(
                  switch (cfg.goalType) {
                    GoalType.distance => goal != null && goal >= 1 ? 'quilômetros, meta batida' : 'de ${Fmt.kmShort(cfg.goalValue)} km',
                    _ => 'quilômetros',
                  },
                  style: const TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w600, color: Color(0xFFB5CBC2)),
                ),
                if (goal != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 9, 18, 0),
                    child: LaneBar(progress: goal, height: 8, color: goal >= 1 ? PaceColors.gold : green),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: _Big(
                  value: Fmt.duration(rec.moving),
                  label: 'Tempo',
                  size: 62 * k,
                  note: cfg.goalType == GoalType.time
                      ? 'de ${Fmt.durationLong(cfg.goalValue)}'
                      : away > 30
                          ? 'total ${Fmt.duration(rec.elapsed)}'
                          : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: bike
                    ? _Big(value: Fmt.kmh(rec.currentKmh), label: 'km/h agora', size: 62 * k)
                    : _Big(value: Fmt.pace(cur), label: 'por km, agora', size: 62 * k, color: paceColor),
              ),
            ],
          ),
          bike ? EffortRuler(value: rec.currentKmh, reference: rec.avgKmh, speed: true) : EffortRuler(value: cur, reference: ref),
          Row(
            children: bike
                ? [
                    Expanded(child: _Big(value: Fmt.kmh(rec.avgKmh), label: 'Média', size: 34 * k)),
                    Expanded(child: _Big(value: Fmt.kmh(rec.maxKmh), label: 'Máxima', size: 34 * k)),
                    Expanded(child: _Big(value: Fmt.integer(rec.calories), label: 'Calorias', size: 34 * k)),
                  ]
                : [
                    Expanded(child: _Big(value: Fmt.pace(rec.avgPace), label: 'Ritmo médio', size: 34 * k)),
                    Expanded(
                      child: rec.laps.isNotEmpty
                          ? _Big(value: Fmt.duration(rec.lapTime), label: 'Volta ${rec.laps.length + 1}', size: 34 * k)
                          : _Big(value: rec.splits.isEmpty ? '–' : Fmt.pace(rec.splits.last.sec), label: 'Último km', size: 34 * k),
                    ),
                    Expanded(child: _Big(value: Fmt.integer(rec.calories), label: 'Calorias', size: 34 * k)),
                  ],
          ),
        ],
      );
    });
  }
}

class _MapView extends StatelessWidget {
  final Recorder rec;
  final List<LatLng> route;
  final LatLng? current;
  final MapController controller;
  const _MapView({required this.rec, required this.route, required this.current, required this.controller});

  @override
  Widget build(BuildContext context) => Column(
        children: [
          const SizedBox(height: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.sheet),
              child: RouteMap(
                points: route,
                current: current,
                controller: controller,
                ghost: rec.ghostPosition == null ? null : LatLng(rec.ghostPosition!.$1, rec.ghostPosition!.$2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _Big(value: Fmt.km(rec.distance), label: 'km', size: 44)),
              Expanded(child: _Big(value: Fmt.duration(rec.moving), label: 'Tempo', size: 44)),
              Expanded(
                child: rec.isBike
                    ? _Big(value: Fmt.kmh(rec.currentKmh), label: 'km/h', size: 44)
                    : _Big(value: Fmt.pace(rec.currentPace), label: 'por km', size: 44),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      );
}

const _slotText = TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w500, color: Colors.white);

/// Um lugar só para o que muda: a fala do Guará, o placar do fantasma ou um aviso
/// que pede ajuste no celular. Assim os números nunca pulam de lugar.
class _Slot extends StatelessWidget {
  final Recorder rec;
  final bool notifOff;
  final VoidCallback onNotif;
  const _Slot({required this.rec, required this.notifOff, required this.onNotif});

  @override
  Widget build(BuildContext context) {
    final msg = rec.visibleCoachMessage;
    final Widget child;
    if (msg != null) {
      child = _Capsule(
        key: ValueKey(msg),
        leading: GuaraHead(size: 46, face: (rec.goalProgress ?? 0) >= 1 ? GuaraFace.happy : GuaraFace.calm),
        child: Text(msg, maxLines: 3, style: const TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w600, color: Colors.white)),
      );
    } else if (rec.locationOff) {
      child = _Capsule(
        key: const ValueKey('localizacao'),
        color: const Color(0xFF4A2A10),
        leading: const Icon(Icons.location_off_rounded, color: PaceColors.youBright),
        trailing: TextButton(onPressed: () => PhoneStatus.open('location'), child: const Text('Ligar')),
        child: const Text('A localização do celular está desligada. Sem ela a distância não conta.', style: _slotText),
      );
    } else if (rec.saverCuts && (rec.gpsSilentSec ?? 0) >= 8) {
      child = _Capsule(
        key: const ValueKey('economia'),
        color: const Color(0xFF4A2A10),
        leading: const Icon(Icons.battery_alert_rounded, color: PaceColors.youBright),
        trailing: TextButton(onPressed: () => PhoneStatus.open('saver'), child: const Text('Desligar')),
        child: const Text('A economia de bateria está desligando o GPS.', style: _slotText),
      );
    } else if (rec.ghost != null) {
      child = _GhostBoard(key: const ValueKey('fantasma'), rec: rec);
    } else if (notifOff) {
      child = _Capsule(
        key: const ValueKey('aviso'),
        leading: const Icon(Icons.notifications_off_rounded, color: PaceColors.youBright),
        trailing: TextButton(onPressed: onNotif, child: const Text('Ativar')),
        child: const Text('Ative as notificações para ver o treino com a tela bloqueada.', style: _slotText),
      );
    } else if (rec.litForGps) {
      child = _Capsule(
        key: const ValueKey('bolso'),
        leading: Icon(Icons.brightness_low_rounded, color: Pal.of(context).greens.bright),
        child: const Text('O celular corta o GPS com a tela apagada. Ela fica acesa, bem fraca.', style: _slotText),
      );
    } else {
      child = const SizedBox(key: ValueKey('vazio'), width: double.infinity);
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: AnimatedSwitcher(duration: Duration(milliseconds: motionOn(context) ? 260 : 0), child: child),
    );
  }
}

class _Capsule extends StatelessWidget {
  final Widget leading, child;
  final Widget? trailing;
  final Color color;
  const _Capsule({super.key, required this.leading, required this.child, this.trailing, this.color = const Color(0xFF14382C)});

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: EdgeInsets.fromLTRB(14, 7, trailing == null ? 20 : 8, 7),
        decoration: GlassDeco(GlassSpec.blade(radius: 30, tone: GlassTone.night, tint: color.withValues(alpha: 0.86))),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(child: child),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

class _Controls extends StatelessWidget {
  final bool locked, paused, finishing, bike;
  final VoidCallback onLock, onPauseResume, onLap, onFinish, onDiscard;

  const _Controls({
    required this.locked,
    required this.paused,
    required this.finishing,
    required this.bike,
    required this.onLock,
    required this.onPauseResume,
    required this.onLap,
    required this.onFinish,
    required this.onDiscard,
  });

  /// Toque rápido (sem segurar): explica o gesto.
  void _hint(BuildContext context, String msg) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (finishing) {
      child = const SizedBox(key: ValueKey('fim'), height: 100, child: Center(child: CircularProgressIndicator()));
    } else if (locked) {
      child = SizedBox(
        key: const ValueKey('travado'),
        height: 100,
        child: Center(
          child: HoldPill(
            label: 'Segure para desbloquear',
            action: 'Desbloquear',
            icon: Icons.lock_rounded,
            color: const Color(0xFF1C4435),
            fill: Pal.of(context).greens.fill,
            ink: Colors.white,
            onDone: onLock,
            onHint: (m) => _hint(context, m),
          ),
        ),
      );
    } else if (paused) {
      child = Column(
        key: const ValueKey('pausado'),
        children: [
          Row(
            children: [
              Expanded(
                child: HoldPill(
                  label: 'Encerrar',
                  action: 'Encerrar',
                  color: Colors.white,
                  fill: const Color(0xFFFFD2B4),
                  ink: PaceColors.ink,
                  onDone: () {
                    HapticFeedback.heavyImpact();
                    onFinish();
                  },
                  onHint: (m) => _hint(context, m),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 72,
                  child: GemButton(
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      onPauseResume();
                    },
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text('Continuar', style: wideStyle(17, color: PaceColors.bgDark, height: 1.1))),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(
            height: 40,
            child: TextButton(
              onPressed: onDiscard,
              style: TextButton.styleFrom(minimumSize: const Size(48, 40), foregroundColor: const Color(0xFFB5CBC2)),
              child: Text(bike ? 'Descartar pedal' : 'Descartar corrida'),
            ),
          ),
        ],
      );
    } else {
      child = SizedBox(
        key: const ValueKey('correndo'),
        height: 100,
        child: Row(
          children: [
            Expanded(child: Center(child: _Side(icon: Icons.lock_open_rounded, label: 'Bloquear', onTap: onLock))),
            Semantics(
              button: true,
              label: 'Pausar',
              child: GlassTap(
                spec: const GlassSpec.gem(PaceColors.go, thick: 4, tone: GlassTone.night),
                onTap: () {
                  HapticFeedback.mediumImpact();
                  onPauseResume();
                },
                child: const SizedBox(width: 96, height: 96, child: Icon(Icons.pause_rounded, size: 54, color: PaceColors.onVivid)),
              ),
            ),
            Expanded(child: Center(child: _Side(icon: Icons.flag_rounded, label: 'Volta', onTap: onLap))),
          ],
        ),
      );
    }
    return AnimatedSwitcher(duration: Duration(milliseconds: motionOn(context) ? 200 : 0), child: child);
  }
}

/// Ação ao lado do botão de pausa.
class _Side extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Side({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: InkResponse(
          onTap: onTap,
          radius: 46,
          child: SizedBox(
            width: 78,
            height: 78,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 30, color: Colors.white),
                const SizedBox(height: 4),
                FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: const TextStyle(fontSize: 14, height: 1.15, fontWeight: FontWeight.w600, color: Color(0xFFCFE3DA)))),
              ],
            ),
          ),
        ),
      );
}

/// Linha de aviso do GPS na tela da corrida.
String? _gpsLine(Recorder rec) {
  final silent = rec.gpsSilentSec;
  if (rec.locationOff) return 'Localização desligada';
  if (silent != null && silent >= 8) return 'Sem GPS há $silent s, procurando';
  final noFix = rec.gpsNoFixSec;
  if (noFix != null && noFix >= 15) {
    return rec.rescueMode ? 'Sinal fraco, modo resgate ligado' : 'Sinal de GPS fraco há $noFix s';
  }
  return rec.gpsWarning;
}

/// Placar contra o fantasma: quem está na frente e por quanto.
class _GhostBoard extends StatelessWidget {
  final Recorder rec;
  const _GhostBoard({super.key, required this.rec});

  @override
  Widget build(BuildContext context) {
    final g = rec.ghost!;
    final d = rec.ghostDelta;
    final done = rec.ghostDone;
    final ahead = d != null && d < 0;
    final even = d == null || d.abs() < 3;
    final color = even ? Colors.white : (ahead ? Pal.of(context).greens.bright : PaceColors.youBright);
    final gap = (rec.distance - (rec.ghostDistance ?? rec.distance)).round();
    final String big, state;
    if (d == null) {
      big = '';
      state = 'Fantasma aquecendo';
    } else if (even && !done) {
      big = '';
      state = 'Lado a lado';
    } else {
      big = Fmt.duration(d.abs());
      state = done ? (d <= 0 ? 'e você venceu' : 'atrás do fantasma') : (ahead ? 'à frente' : 'atrás');
    }
    final sub = g.isPace
        ? 'Alvo ${Fmt.pace(g.paceSecPerKm)} por km'
        : done || gap == 0
            ? g.label
            : '${g.label}, ${gap > 0 ? '+' : '−'}${gap.abs()} m';
    return Semantics(
      liveRegion: true,
      label: '$big $state. $sub',
      excludeSemantics: true,
      child: _Capsule(
        color: even || ahead ? const Color(0xFF14382C) : const Color(0xFF3A2413),
        leading: const Opacity(opacity: 0.62, child: Guara(pose: GuaraPose.run, size: 42, shadow: false)),
        child: Row(
          children: [
            Expanded(child: Text(sub, maxLines: 2, style: const TextStyle(fontSize: 14, height: 1.25, fontWeight: FontWeight.w500, color: Color(0xFFCFE3DA)))),
            const SizedBox(width: 10),
            if (big.isNotEmpty) Text(big, textScaler: TextScaler.noScaling, style: numStyle(34, color: color, height: 1)),
            if (big.isNotEmpty) const SizedBox(width: 5),
            Text(state, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      ),
    );
  }
}
