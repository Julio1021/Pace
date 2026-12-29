import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import 'pace_ui.dart';
import 'settings.dart';

/// Escolhe um horário girando duas rodas.
Future<TimeOfDay?> pickTime(BuildContext context, {required String title, required TimeOfDay start}) {
  var h = start.hour, m = start.minute;
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SheetBody(
      title: title,
      footer: GemButton(onPressed: () => Navigator.pop(ctx, TimeOfDay(hour: h, minute: m)), child: const Text('Pronto')),
      child: _Drum(
        children: [
          Expanded(child: _Wheel(name: 'Hora', count: 24, start: h, loop: true, text: _two, side: Alignment.centerRight, onChanged: (v) => h = v)),
          SizedBox(width: 22, child: Center(child: Text(':', textScaler: TextScaler.noScaling, style: numStyle(36, color: Pal.of(ctx).ink, height: 1.1)))),
          Expanded(child: _Wheel(name: 'Minuto', count: 60, start: m, loop: true, text: _two, side: Alignment.centerLeft, onChanged: (v) => m = v)),
        ],
      ),
    ),
  );
}

String _two(int i) => i.toString().padLeft(2, '0');

/// Escolhe uma data girando o dia, o mês e o ano.
Future<DateTime?> pickDate(BuildContext context, {required String title, required DateTime start, required int firstYear, required DateTime last}) {
  var day = start;
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SheetBody(
      title: title,
      footer: GemButton(onPressed: () => Navigator.pop(ctx, day.isAfter(last) ? DateTime(last.year, last.month, last.day) : day), child: const Text('Pronto')),
      child: _DateDrum(start: start, firstYear: firstYear, lastYear: last.year, onChanged: (v) => day = v),
    ),
  );
}

class _DateDrum extends StatefulWidget {
  final DateTime start;
  final int firstYear, lastYear;
  final ValueChanged<DateTime> onChanged;
  const _DateDrum({required this.start, required this.firstYear, required this.lastYear, required this.onChanged});

  @override
  State<_DateDrum> createState() => _DateDrumState();
}

class _DateDrumState extends State<_DateDrum> {
  late int _y = widget.start.year.clamp(widget.firstYear, widget.lastYear), _m = widget.start.month, _d = widget.start.day;

  int get _days => DateUtils.getDaysInMonth(_y, _m);

  void _set({int? y, int? m, int? d}) {
    setState(() {
      _y = y ?? _y;
      _m = m ?? _m;
      // 31 vira 30 (ou 28) quando o mês é mais curto.
      _d = math.min(d ?? _d, _days);
    });
    widget.onChanged(DateTime(_y, _m, _d));
  }

  @override
  Widget build(BuildContext context) => _Drum(
        children: [
          Expanded(flex: 4, child: _Wheel(key: ValueKey(_days), name: 'Dia', count: _days, start: _d - 1, loop: true, text: (i) => '${i + 1}', onChanged: (i) => _set(d: i + 1))),
          Expanded(flex: 7, child: _Wheel(name: 'Mês', count: 12, start: _m - 1, loop: true, words: true, text: (i) => Fmt.month(DateTime(2000, i + 1)), onChanged: (i) => _set(m: i + 1))),
          Expanded(
            flex: 5,
            child: _Wheel(name: 'Ano', count: widget.lastYear - widget.firstYear + 1, start: _y - widget.firstYear, text: (i) => '${widget.firstYear + i}', onChanged: (i) => _set(y: widget.firstYear + i)),
          ),
        ],
      );
}

/// As rodas ficam cavadas no vidro; no meio, uma lâmina segura o que está escolhido.
class _Drum extends StatelessWidget {
  final List<Widget> children;
  const _Drum({required this.children});

  static const row = 54.0;

  @override
  Widget build(BuildContext context) => Container(
        height: row * 3.7,
        margin: const EdgeInsets.only(top: 6, bottom: 6),
        clipBehavior: Clip.antiAlias,
        decoration: GlassDeco(GlassSpec.well(radius: Radii.panel, tone: Pal.of(context).tone)),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(left: 8, right: 8, height: row, child: DecoratedBox(decoration: GlassDeco(GlassSpec.blade(radius: 18, tone: Pal.of(context).tone)))),
            Positioned.fill(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Row(children: children))),
          ],
        ),
      );
}

class _Wheel extends StatefulWidget {
  /// Nome lido em voz alta.
  final String name;
  final int count, start;

  /// Depois do último volta ao primeiro.
  final bool loop;

  /// Nomes em vez de números.
  final bool words;
  final Alignment side;
  final String Function(int i) text;
  final ValueChanged<int> onChanged;
  const _Wheel({super.key, required this.name, required this.count, required this.start, required this.text, required this.onChanged, this.loop = false, this.words = false, this.side = Alignment.center});

  @override
  State<_Wheel> createState() => _WheelState();
}

class _WheelState extends State<_Wheel> {
  late final _c = FixedExtentScrollController(initialItem: widget.start);
  late int _at = widget.start;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _go(int by) => _c.animateToItem(_c.selectedItem + by, duration: const Duration(milliseconds: 180), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final n = widget.count, last = n - 1;
    final style = widget.words ? TextStyle(fontSize: 19, height: 1.1, fontWeight: FontWeight.w600, color: p.ink) : numStyle(36, color: p.ink, height: 1.1);
    Widget cell(int i) => Align(
          alignment: widget.side,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(widget.text(i), maxLines: 1, textScaler: TextScaler.noScaling, style: style)),
          ),
        );
    return Semantics(
      label: widget.name,
      value: widget.text(_at),
      increasedValue: widget.text(widget.loop ? (_at + 1) % n : math.min(_at + 1, last)),
      decreasedValue: widget.text(widget.loop ? (_at + last) % n : math.max(_at - 1, 0)),
      onIncrease: () => _go(1),
      onDecrease: () => _go(-1),
      excludeSemantics: true,
      child: ListWheelScrollView.useDelegate(
        controller: _c,
        itemExtent: _Drum.row,
        diameterRatio: 1.6,
        overAndUnderCenterOpacity: 0.36,
        physics: const FixedExtentScrollPhysics(),
        onSelectedItemChanged: (i) {
          HapticFeedback.selectionClick();
          setState(() => _at = i % n);
          widget.onChanged(i % n);
        },
        childDelegate: widget.loop ? ListWheelChildLoopingListDelegate(children: [for (var i = 0; i < n; i++) cell(i)]) : ListWheelChildBuilderDelegate(childCount: n, builder: (_, i) => cell(i)),
      ),
    );
  }
}
