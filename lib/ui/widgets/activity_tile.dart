import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';
import 'route_widgets.dart';

/// Pontos da miniatura já lidos, para a lista rolar sem reler o texto.
final _points = <int, List<List<double>>>{};

List<List<double>> cachedPreview(Activity a) {
  final id = a.id;
  if (id == null) return a.previewPoints;
  final key = Object.hash(id, a.preview.length);
  if (_points.length > 1200) _points.clear();
  return _points.putIfAbsent(key, () => a.previewPoints);
}

/// Um treino na lista: o dia do mês (ou a posição no ranking), o desenho do
/// percurso, a distância e, à direita, tempo e ritmo.
class RunRow extends StatelessWidget {
  final Activity a;
  final int? rank;
  final bool record;
  final VoidCallback onTap;

  /// Recuo dos lados, dentro do cartão.
  final double side;
  const RunRow({super.key, required this.a, required this.onTap, this.rank, this.record = false, this.side = 16});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final l = a.start.toLocal();
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    final note = TextStyle(fontSize: 13.5, height: 1.25, color: p.muted, fontWeight: FontWeight.w500);
    return Semantics(
      button: true,
      label: '${Fmt.weekdayDate(a.start)}: ${Fmt.kmUnit(a.distanceM)} em ${Fmt.duration(a.movingSec)}, ${Fmt.effort(a.paceSecPerKm, bike: a.isBike)}${record ? ', com recorde' : ''}',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            // O número da esquerda já vem centrado na coluna dele, com folga.
            padding: EdgeInsets.fromLTRB(side, 11, side + 2, 11),
            child: Row(
              children: [
                SizedBox(
                  width: 34 * k,
                  child: rank != null
                      ? Text('$rank', textAlign: TextAlign.center, style: numStyle(24, color: p.muted, height: 1))
                      : Column(
                        children: [
                          Text('${l.day}', style: numStyle(24, color: p.ink, height: 1)),
                          Text(Fmt.weekdayShort(l).toLowerCase(), style: note.copyWith(fontSize: 13)),
                        ],
                      ),
                ),
                const SizedBox(width: 12),
                RouteThumbnail(points: cachedPreview(a), size: 46, strokeWidth: 2.4),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(Fmt.km(a.distanceM), style: numStyle(28, color: p.ink, height: 1.05)),
                            const SizedBox(width: 4),
                            Text('km', style: note),
                            if (record) ...[
                              const SizedBox(width: 6),
                              const Icon(Icons.emoji_events_rounded, size: 19, color: PaceColors.gold),
                            ],
                            if (a.isBike) ...[
                              const SizedBox(width: 6),
                              Icon(Icons.directions_bike_rounded, size: 18, color: p.muted),
                            ],
                          ],
                        ),
                      ),
                      Text(
                        rank != null ? Fmt.date(a.start) : a.type,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: note,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(Fmt.duration(a.movingSec), style: numStyle(21, color: p.ink, height: 1.2)),
                    Text(Fmt.effort(a.paceSecPerKm, bike: a.isBike), style: note),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
