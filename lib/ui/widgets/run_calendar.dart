import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/home_widget_data.dart';
import '../../domain/models.dart';
import '../../domain/stats.dart';
import '../screens/activity_detail_screen.dart';
import 'activity_tile.dart';
import 'pace_ui.dart';

/// Calendário do mês: cada dia com treino ganha um disco do tamanho da
/// distância; hoje tem um anel laranja.
class RunCalendar extends StatefulWidget {
  final List<Activity> activities;
  const RunCalendar({super.key, required this.activities});

  @override
  State<RunCalendar> createState() => _RunCalendarState();
}

class _RunCalendarState extends State<RunCalendar> {
  late DateTime _month = Periods.monthStart(DateTime.now());
  DateTime? _day;

  /// Os treinos do dia tocado, que ficam abaixo do calendário.
  final _list = GlobalKey();

  static const _wd = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];

  void _go(DateTime m) {
    HapticFeedback.selectionClick();
    setState(() {
      _month = m;
      _day = null;
    });
  }

  void _pick(DateTime? day) {
    HapticFeedback.selectionClick();
    setState(() => _day = day);
    if (day != null) WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  /// Sobe a tela só o bastante para os treinos do dia saírem de trás da barra.
  void _reveal() {
    if (!mounted) return;
    final box = _list.currentContext?.findRenderObject(), scroll = Scrollable.maybeOf(context)?.position;
    if (box is! RenderBox || !box.hasSize || scroll == null) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final hidden = top + box.size.height + 14 - (MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).bottom);
    final to = math.min(scroll.pixels + math.min(hidden, top - 160), scroll.maxScrollExtent);
    if (to <= scroll.pixels) return;
    if (motionOn(context)) {
      scroll.animateTo(to, duration: const Duration(milliseconds: 360), curve: Curves.easeOutCubic);
    } else {
      scroll.jumpTo(to);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final now = DateTime.now();
    final next = DateTime(_month.year, _month.month + 1);
    final acts = Periods.between(widget.activities, _month, next).toList();
    final byDay = <int, List<Activity>>{};
    for (final a in acts) {
      byDay.putIfAbsent(a.start.toLocal().day, () => []).add(a);
    }
    double kmOf(int d) => (byDay[d] ?? const []).fold(0.0, (s, a) => s + a.km);
    final first = widget.activities.isEmpty ? now : widget.activities.last.start.toLocal();
    final canBack = _month.isAfter(Periods.monthStart(first));
    final canFwd = _month.isBefore(Periods.monthStart(now));
    final st = PeriodStats.of(acts);
    final maxKm = math.max(5.0, byDay.keys.fold<double>(0, (v, d) => math.max(v, kmOf(d))));
    final lead = _month.weekday - 1; // segunda = 0
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final rows = ((lead + days) / 7).ceil();
    final sel = _day?.day;
    final picked = sel == null ? const <Activity>[] : (byDay[sel] ?? const <Activity>[]);
    final streak = HomeWidgetData.streakWeeks([for (final a in widget.activities) if (!a.isBike) a], now);

    final rowsOf = picked.isEmpty ? acts : picked;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Panel(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 6, 6),
                  child: Row(
                    children: [
                      Expanded(child: Text(Fmt.monthYear(_month), style: wideStyle(20, color: p.ink, weight: FontWeight.w600))),
                      IconButton(tooltip: 'Mês anterior', onPressed: canBack ? () => _go(DateTime(_month.year, _month.month - 1)) : null, icon: const Icon(Icons.chevron_left_rounded, size: 30)),
                      IconButton(tooltip: 'Próximo mês', onPressed: canFwd ? () => _go(next) : null, icon: const Icon(Icons.chevron_right_rounded, size: 30)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          for (final w in _wd)
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(w, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: p.muted)),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (var r = 0; r < rows; r++)
                        Row(
                          children: [
                            for (var c = 0; c < 7; c++)
                              Expanded(
                                child: AspectRatio(
                                  aspectRatio: 0.98,
                                  child: Builder(builder: (context) {
                                    final d = r * 7 + c - lead + 1;
                                    if (d < 1 || d > days) return const SizedBox();
                                    final km = kmOf(d);
                                    final date = DateTime(_month.year, _month.month, d);
                                    final today = date == DateTime(now.year, now.month, now.day);
                                    final on = sel == d;
                                    final frac = km <= 0 ? 0.0 : (0.50 + 0.50 * math.sqrt(km / maxKm)).clamp(0.5, 1.0);
                                    return Semantics(
                                      button: km > 0,
                                      selected: on,
                                      label: '$d${km > 0 ? ', ${Fmt.kmShort(km * 1000)} km' : ''}${today ? ', hoje' : ''}',
                                      excludeSemantics: true,
                                      child: InkWell(
                                        customBorder: const CircleBorder(),
                                        onTap: km <= 0 ? null : () => _pick(on ? null : date),
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            if (km > 0)
                                              FractionallySizedBox(
                                                widthFactor: frac * 0.94,
                                                heightFactor: frac * 0.94,
                                                child: Gel(radius: 99, color: on ? PaceColors.mintInk : Color.lerp(const Color(0xFFA9DEC9), PaceColors.mint, ((frac - 0.5) * 2).clamp(0.0, 1.0))),
                                              ),
                                            if (today)
                                              FractionallySizedBox(
                                                widthFactor: math.max(0.72, frac * 0.94),
                                                heightFactor: math.max(0.72, frac * 0.94),
                                                child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: PaceColors.you, width: 2.4))),
                                              ),
                                            Text(
                                              '$d',
                                              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                                              style: numStyle(18, color: on ? Colors.white : (km > 0 ? p.ink : p.muted), weight: km > 0 || today ? FontWeight.w700 : FontWeight.w500, height: 1),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                const Groove(height: 28, indent: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: FigureRow(
                    children: [
                      Figure(value: Fmt.kmShort(st.distanceM), label: 'km no mês'),
                      Figure(value: '${st.activeDays}', label: st.activeDays == 1 ? 'dia de treino' : 'dias de treino'),
                      Figure(value: '$streak', label: streak == 1 ? 'semana correndo' : 'semanas seguidas'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 28, 6, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    st.count == 0
                        ? 'Nenhum treino neste mês'
                        : picked.isEmpty
                            ? 'Treinos de ${Fmt.month(_month)}'
                            : 'Dia $sel de ${Fmt.month(_month)}',
                    style: wideStyle(19, color: p.ink, weight: FontWeight.w600),
                  ),
                ),
                if (picked.isNotEmpty) TextButton(onPressed: () => setState(() => _day = null), child: const Text('Ver o mês')),
              ],
            ),
          ),
          if (rowsOf.isNotEmpty)
            Panel(
              key: _list,
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                children: [
                  for (final (i, a) in rowsOf.indexed) ...[
                    if (i > 0) const Groove(indent: 18),
                    RunRow(a: a, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityDetailScreen(activityId: a.id!)))),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
