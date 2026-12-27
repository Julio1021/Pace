import 'models.dart';

/// Um tempo numa distância: quando, em quantos segundos e em qual corrida.
typedef EffortMark = ({DateTime when, int sec, int id});

/// Todos os tempos numa distância e os que foram recorde na época.
class RecordHistory {
  final List<EffortMark> all;
  final List<EffortMark> records;
  const RecordHistory(this.all, this.records);

  factory RecordHistory.of(int meters, List<Activity> activities, Map<int, Map<int, int>> efforts) {
    final all = <EffortMark>[
      for (final a in activities)
        if (efforts[a.id]?[meters] case final s?) (when: a.start, sec: s, id: a.id!),
    ]..sort((a, b) => a.when.compareTo(b.when));
    final records = <EffortMark>[];
    for (final e in all) {
      if (records.isEmpty || e.sec < records.last.sec) records.add(e);
    }
    return RecordHistory(all, records);
  }

  EffortMark? get best => records.isEmpty ? null : records.last;
}
