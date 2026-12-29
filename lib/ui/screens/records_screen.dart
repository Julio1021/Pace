import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/bike_records.dart';
import '../../domain/record_history.dart';
import '../../domain/records.dart';
import '../../state/app_state.dart';
import '../widgets/achievement_widgets.dart';
import '../widgets/common.dart';
import '../widgets/flip_board.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import '../widgets/scene_scroll.dart';
import '../widgets/settings.dart';
import '../world/sky_now.dart';
import '../world/trail.dart';
import '../world/trail_scene.dart';
import 'activity_detail_screen.dart';

/// Recordes: o painel da praça com os melhores tempos; na folha, a história
/// da distância escolhida e os outros marcos.
class RecordsScreen extends StatefulWidget {
  const RecordsScreen({super.key});

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  int? _meters;

  static const _row = 60.0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final recs = app.records;
    final now = DateTime.now();
    final sky = skyNow(app, now).sky;
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    final row = _row * math.max(1, k * 0.94);
    // Começa na distância mais longa que já tem marca, até 10 km.
    final sel = _meters ??
        [for (final e in EffortDistance.all) if (e.meters <= 10000 && recs.byKey('effort_${e.meters}') != null) e.meters].lastOrNull ??
        5000;
    final fresh = recs.list.any((r) => r.kind == RecordKind.effort && now.toUtc().difference(r.date).inDays < 8);

    return Scaffold(
      body: LayoutBuilder(builder: (context, c) {
        final top = MediaQuery.paddingOf(context).top;
        final boardTop = top + 58;
        final boardH = row * EffortDistance.all.length + 18;
        // O painel fica de pé na beira da trilha, com o lago à frente.
        const guara = 58.0, unit = guara / 99;
        final ground = boardTop + boardH + 66;
        final sheetTop = ground + Trail.walk * unit + 14;
        final base = sheetTop + 46, depth = SceneScroll.depth(context, base);
        return SceneScroll(
          sky: sky,
          sceneHeight: base,
          sheetTop: sheetTop,
          bar: (context, paper) => Row(
            children: [
              IconButton(tooltip: 'Voltar', onPressed: () => Navigator.maybePop(context), icon: Icon(Icons.arrow_back_rounded, color: paper ? Pal.of(context).ink : Colors.white)),
              const SizedBox(width: 2),
              Expanded(child: Text('Recordes', style: wideStyle(paper ? 18 : 25, color: paper ? Pal.of(context).ink : Colors.white))),
            ],
          ),
          scene: SizedBox(
            height: depth ?? base,
            child: Stack(
              children: [
                Positioned.fill(
                  child: TrailScene(
                    shallow: depth == null ? null : base,
                    sky: sky,
                    horizon: ground - 26,
                    ground: ground,
                    scale: unit,
                    cam: () => Trail.bench - 60,
                    body: Offset(0.80, (top + 34) / (ground - 26)),
                    birds: false,
                  ),
                ),
                Positioned.fill(child: CustomPaint(painter: _PostsPainter(boardTop + boardH - 6, ground + 12 * unit))),
                Positioned(
                  left: c.maxWidth * 0.46,
                  top: ground + Trail.feet * unit + guara * 0.045 - guara * 170 / 160,
                  child: Guara(pose: fresh ? GuaraPose.celebrate : GuaraPose.idle, size: guara),
                ),
              ],
            ),
          ),
          header: Padding(
            padding: EdgeInsets.fromLTRB(16, boardTop, 16, 0),
            child: _Board(records: recs, selected: sel, row: row, onSelect: (m) => setState(() => _meters = m)),
          ),
          sheet: _sheet(app, sel),
        );
      }),
    );
  }

  void _open(int id) => Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityDetailScreen(activityId: id)));

  Widget _sheet(AppState app, int meters) {
    final p = Pal.of(context);
    final e = EffortDistance.all.firstWhere((x) => x.meters == meters);
    final others = app.records.list.where((r) => r.kind != RecordKind.effort).toList();
    final h = RecordHistory.of(meters, app.activities, app.efforts);
    final best = h.best;
    final first = h.records.firstOrNull;
    final longest = app.lifetime.longestM;
    final recent = h.records.reversed.take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (app.effortsBusy) ...[
          const LaneBusy(),
          const SizedBox(height: 10),
          Text('Procurando seus melhores trechos no histórico…', style: TextStyle(fontSize: 14.5, color: p.muted)),
          const SizedBox(height: 18),
        ],
        Text(e.label, style: wideStyle(23, color: p.ink)),
        const SizedBox(height: 4),
        Text(
          best == null
              ? 'Ainda não há um trecho completo dessa distância numa corrida só. A mais longa até hoje tem ${Fmt.km(longest)} km.'
              : h.records.length == 1
                  ? 'Primeira marca em ${Fmt.date(best.when)}. A próxima mais rápida já vira recorde.'
                  : 'O recorde caiu ${h.records.length == 2 ? 'uma vez' : '${h.records.length - 1} vezes'} desde ${Fmt.month(first!.when.toLocal())} de ${first.when.toLocal().year}: de ${Fmt.duration(first.sec)} para ${Fmt.duration(best.sec)}.',
          style: TextStyle(fontSize: 15.5, height: 1.42, color: p.muted),
        ),
        if (best != null) ...[
          if (h.all.length >= 3) ...[
            const SizedBox(height: 14),
            _HistoryChart(h: h),
            const SizedBox(height: 2),
            Text('Cada ponto é uma corrida; a linha é o recorde da época', style: TextStyle(fontSize: 13.5, color: p.muted)),
          ],
          const SizedBox(height: 16),
          SettingGroup(
            children: [
              for (final (i, r) in recent.indexed)
                SettingRow(
                  title: i == 0 ? 'Recorde atual' : Fmt.cap(Fmt.date(r.when)),
                  subtitle: () {
                    final k = h.records.length - 1 - i;
                    final gain = k == 0 ? null : h.records[k - 1].sec - r.sec;
                    final cut = gain == null ? 'primeira marca' : '${gain < 60 ? '$gain s' : Fmt.duration(gain)} a menos';
                    return i == 0 ? '${Fmt.date(r.when)}, $cut' : Fmt.cap(cut);
                  }(),
                  trailing: Text(Fmt.duration(r.sec), style: numStyle(i == 0 ? 28 : 23, color: i == 0 ? p.ink : p.muted, height: 1)),
                  opens: true,
                  onTap: () => _open(r.id),
                ),
            ],
          ),
        ],
        const SectionTitle('Outras marcas'),
        if (others.isEmpty)
          Text('Corra para começar a sua coleção.', style: TextStyle(fontSize: 15.5, color: p.muted))
        else
          SettingGroup(
            children: [
              for (final r in others)
                SettingRow(
                  title: Fmt.tie(r.label),
                  subtitle: recordWhen(r),
                  trailing: Text.rich(numSpan(recordValue(r), 25, color: p.ink, unit: 0.54)),
                  opens: r.activityId != null,
                  onTap: r.activityId == null ? null : () => _open(r.activityId!),
                ),
            ],
          ),
        if (app.rides.isNotEmpty) ...[
          const SectionTitle('No pedal'),
          SettingGroup(
            children: [
              for (final r in BikeRecords.compute(app.rides))
                SettingRow(
                  title: Fmt.tie(r.label),
                  subtitle: r.activity == null ? 'Ainda sem um pedal que conte' : '${Fmt.date(r.activity!.start)}, ${Fmt.kmUnit(r.activity!.distanceM, decimals: 1)}',
                  trailing: Text.rich(
                    numSpan(
                      r.activity == null
                          ? '–'
                          : switch (r.hint) {
                              'km' => Fmt.kmUnit(r.value, decimals: 1),
                              'tempo' => Fmt.duration(r.value),
                              'km/h' => '${Fmt.kmh(r.value)} km/h',
                              _ => '${Fmt.integer(r.value)} m',
                            },
                      25,
                      color: r.activity == null ? p.muted : p.ink,
                      unit: 0.54,
                    ),
                  ),
                  opens: r.activity?.id != null,
                  onTap: r.activity?.id == null ? null : () => _open(r.activity!.id!),
                ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        Text(
          'O melhor tempo vale para qualquer trecho dentro de uma corrida, inclusive das importadas.',
          style: TextStyle(fontSize: 14, height: 1.4, color: p.muted),
        ),
      ],
    );
  }
}

/// Pés do painel, da base dele até a trilha.
class _PostsPainter extends CustomPainter {
  final double top, foot;
  _PostsPainter(this.top, this.foot);

  @override
  void paint(Canvas g, Size s) {
    for (final x in const [0.17, 0.83]) {
      g.drawOval(Rect.fromCenter(center: Offset(s.width * x, foot), width: 30, height: 7), Paint()..color = const Color(0x4006201A));
      g.drawRect(Rect.fromLTRB(s.width * x - 5, top, s.width * x + 5, foot), Paint()..color = const Color(0xFF0B2019));
    }
  }

  @override
  bool shouldRepaint(_PostsPainter o) => o.top != top || o.foot != foot;
}

/// O placar: uma linha por distância, com o tempo em placas.
class _Board extends StatelessWidget {
  final Records records;
  final int selected;
  final double row;
  final ValueChanged<int> onSelect;
  const _Board({required this.records, required this.selected, required this.row, required this.onSelect});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: const Color(0xFF0B2019),
          borderRadius: BorderRadius.circular(Radii.panel),
          border: Border.all(color: const Color(0xFF2B5143), width: 1.5),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, e) in EffortDistance.all.indexed) _line(context, i, e, records.byKey('effort_${e.meters}')),
            ],
          ),
        ),
      );

  Widget _line(BuildContext context, int i, EffortDistance e, PersonalRecord? r) {
    final on = e.meters == selected;
    final pace = r == null ? null : Fmt.pace(r.value / (e.meters / 1000));
    return Semantics(
      button: true,
      selected: on,
      label: '${e.label}: ${r == null ? 'sem marca' : '${Fmt.duration(r.value)}, $pace por km'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.tile),
        onTap: () {
          HapticFeedback.selectionClick();
          onSelect(e.meters);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: row - (i == EffortDistance.all.length - 1 ? 1.5 : 0),
          padding: const EdgeInsets.symmetric(horizontal: 11),
          decoration: BoxDecoration(
            color: on ? const Color(0xFF14382D) : const Color(0x00143A2E),
            borderRadius: BorderRadius.circular(Radii.tile),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(e.label, style: TextStyle(fontSize: 17, height: 1.2, fontWeight: FontWeight.w700, color: r == null ? const Color(0xFF9DB8AD) : Colors.white)),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(pace == null ? 'ainda sem marca' : '$pace por km', style: const TextStyle(fontSize: 13.5, height: 1.3, color: Color(0xFF9DB8AD))),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FlipText(r == null ? (e.meters > 10000 ? '0:00:00' : '00:00') : Fmt.duration(r.value), height: 41, blank: r == null, delayMs: 260 + i * 130),
            ],
          ),
        ),
      ),
    );
  }
}

/// Todos os tempos na distância e, por cima, a escada do recorde.
class _HistoryChart extends StatelessWidget {
  final RecordHistory h;
  const _HistoryChart({required this.h});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    Widget chart(double t) => CustomPaint(size: Size.fromHeight(168 + 22 * k), painter: _HistoryPainter(h, p, k, t));
    return Semantics(
      label: 'Tempos ao longo dos anos, do primeiro, ${Fmt.duration(h.records.first.sec)}, ao recorde, ${Fmt.duration(h.best!.sec)}',
      child: motionOn(context)
          ? TweenAnimationBuilder<double>(
              key: ValueKey(h.best!.id * 31 + h.all.length),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 1100),
              curve: Curves.easeInOutCubic,
              builder: (context, t, _) => chart(t),
            )
          : chart(1),
    );
  }
}

class _HistoryPainter extends CustomPainter {
  final RecordHistory h;
  final Pal p;
  final double k, t;
  _HistoryPainter(this.h, this.p, this.k, this.t);

  TextPainter _text(String s, TextStyle style) => TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout();

  @override
  void paint(Canvas g, Size s) {
    final now = DateTime.now();
    final from = h.all.first.when, best = h.best!.sec.toDouble();
    final span = math.max(1, now.difference(from).inHours);
    final secs = [for (final e in h.all) e.sec.toDouble()]..sort();
    // Corridas leves ficam de fora da escala; o que importa está perto do recorde.
    final slow = math.max(best * 1.06, math.max(h.records.first.sec.toDouble(), secs[(secs.length * 0.9).floor().clamp(0, secs.length - 1)]));
    final bestText = _text(Fmt.duration(best), numStyle(21 * k, color: p.ink, height: 1));
    final bottom = s.height - 22 * k, top = bestText.height + 10.0;
    final right = s.width - 4;
    double x(DateTime d) => 5 + (right - 5) * (d.difference(from).inHours / span);
    double y(double sec) => top + (bottom - 8 - top) * ((sec - best) / (slow - best)).clamp(0.0, 1.0);

    g.drawLine(Offset(0, bottom), Offset(s.width, bottom), Paint()
      ..color = p.border
      ..strokeWidth = 1.2);
    // Anos no eixo.
    final y0 = from.toLocal().year, y1 = now.year;
    final step = math.max(1, ((y1 - y0) / 5).ceil());
    var lastRight = -10.0;
    for (var yy = y1; yy > y0; yy -= step) {
      final gx = x(DateTime(yy));
      final l = _text('$yy', numStyle(15 * k, color: p.muted, weight: FontWeight.w500, height: 1));
      final lx = (gx - l.width / 2).clamp(0.0, s.width - l.width);
      if (lastRight < 0 || lx + l.width < lastRight - 8) {
        l.paint(g, Offset(lx, bottom + 7 * k));
        g.drawLine(Offset(gx, bottom), Offset(gx, bottom + 4), Paint()..color = p.border);
        lastRight = lx;
      }
    }

    g.save();
    g.clipRect(Rect.fromLTWH(0, 0, s.width * t + 8, s.height));
    for (final e in h.all) {
      if (e.sec > slow) continue;
      g.drawCircle(Offset(x(e.when), y(e.sec.toDouble())), 2.5, Paint()..color = p.greenMid);
    }
    final line = Path();
    for (final (i, r) in h.records.indexed) {
      final o = Offset(x(r.when), y(r.sec.toDouble()));
      if (i == 0) {
        line.moveTo(o.dx, o.dy);
      } else {
        line
          ..lineTo(o.dx, y(h.records[i - 1].sec.toDouble()))
          ..lineTo(o.dx, o.dy);
      }
    }
    line.lineTo(right, y(best));
    g.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = p.greenText,
    );
    for (final (i, r) in h.records.indexed) {
      final o = Offset(x(r.when), y(r.sec.toDouble()));
      final last = i == h.records.length - 1;
      g.drawCircle(o, last ? 7 : 4.4, Paint()..color = last ? PaceColors.gold : p.greenText);
      if (last) {
        g.drawCircle(o, 7, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = const Color(0xFF8A5A00));
      }
    }
    g.restore();
    final bx = x(h.best!.when);
    bestText.paint(g, Offset((bx - bestText.width / 2).clamp(0.0, s.width - bestText.width), 0));
  }

  @override
  bool shouldRepaint(_HistoryPainter o) => o.h != h || o.t != t || o.k != k;
}
