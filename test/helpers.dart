import 'dart:io';
import 'dart:math' as math;

import 'package:pace/data/database.dart';
import 'package:pace/domain/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

var _dbCounter = 0;

/// Banco SQLite temporário (FFI) para testes.
Future<PaceDatabase> openTestDb() async {
  sqfliteFfiInit();
  final path = '${Directory.systemTemp.path}/pace_test_${pid}_${_dbCounter++}.db';
  final f = File(path);
  if (f.existsSync()) f.deleteSync();
  return PaceDatabase.open(factory: databaseFactoryFfi, path: path);
}

List<int> fixture(String name) => File('test/fixtures/$name').readAsBytesSync();

/// Gera um GPX sintético: voltas num circuito de ~1,2 km, 1 ponto por segundo,
/// com variação de ritmo e de altitude. Usado só em testes e prints.
String syntheticGpx({
  required DateTime startUtc,
  double distanceM = 5200,
  double baseSpeed = 3.4,
  double lat0 = -22.80,
  double lon0 = -42.50,
}) {
  final buf = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<gpx version="1.1" creator="teste" xmlns="http://www.topografix.com/GPX/1/1"><trk><trkseg>');
  const r = 190.0; // raio do circuito (m)
  var d = 0.0;
  var t = 0;
  while (d <= distanceM) {
    final ang = d / r;
    final dLat = (r * math.sin(ang)) / 111195.0;
    final dLon = (r * (1 - math.cos(ang))) / (111195.0 * math.cos(lat0 * math.pi / 180));
    final ele = 540 + 6 * math.sin(d / 400);
    final time = startUtc.add(Duration(seconds: t)).toIso8601String().replaceFirst('.000', '');
    buf.writeln('<trkpt lat="${(lat0 + dLat).toStringAsFixed(7)}" lon="${(lon0 + dLon).toStringAsFixed(7)}">'
        '<ele>${ele.toStringAsFixed(1)}</ele><time>$time</time></trkpt>');
    final v = baseSpeed + 0.25 * math.sin(d / 900);
    d += v;
    t++;
  }
  buf.writeln('</trkseg></trk></gpx>');
  return buf.toString();
}

double _h(num i) {
  final v = math.sin(i * 127.1 + 11.7) * 43758.5453;
  return v - v.floorToDouble();
}

double _wave(double x, int seed) {
  double n(double x, int s) {
    final i = x.floorToDouble(), f = x - i, u = f * f * (3 - 2 * f);
    return _h(i + s * 57) * (1 - u) + _h(i + 1 + s * 57) * u;
  }

  return n(x, seed) * 0.6 + n(x * 2.03, seed + 13) * 0.27 + n(x * 4.1, seed + 26) * 0.13;
}

/// Traçado fechado parecido com um percurso de rua (quarteirões, curvas),
/// em unidades quaisquer.
List<(double, double)> streetShape(int seed) {
  double r(int i) => _h(seed * 31 + i);
  final rot = (r(1) - 0.5) * 1.2;
  const m = 11;
  final pts = [
    for (var i = 0; i < m; i++)
      () {
        final a = i / m * 2 * math.pi + (r(i + 10) - 0.5) * 0.35, k = 0.62 + 0.55 * r(i + 40);
        return (math.cos(a) * k * 1.25, math.sin(a) * k);
      }(),
  ];
  final corner = <(double, double)>[];
  for (var i = 0; i < m; i++) {
    final a = pts[i], b = pts[(i + 1) % m];
    corner.add(a);
    if (r(i + 70) > 0.35) corner.add(r(i + 90) > 0.5 ? (b.$1, a.$2) : (a.$1, b.$2));
  }
  corner.add(pts.first);
  var q = <(double, double)>[];
  for (var i = 0; i + 1 < corner.length; i++) {
    final a = corner[i], b = corner[i + 1];
    final d = math.sqrt(math.pow(b.$1 - a.$1, 2) + math.pow(b.$2 - a.$2, 2));
    final k = math.max(1, (d / 0.02).round());
    for (var j = 0; j < k; j++) {
      q.add((a.$1 + (b.$1 - a.$1) * j / k, a.$2 + (b.$2 - a.$2) * j / k));
    }
  }
  for (var it = 0; it < 5; it++) {
    q = [
      for (var i = 0; i < q.length; i++)
        () {
          final a = q[(i - 1 + q.length) % q.length], b = q[(i + 1) % q.length], c = q[i];
          return ((a.$1 + c.$1 * 2 + b.$1) / 4, (a.$2 + c.$2 * 2 + b.$2) / 4);
        }(),
    ];
  }
  final c = math.cos(rot), s = math.sin(rot);
  return [for (final p in q) (p.$1 * c - p.$2 * s, p.$1 * s + p.$2 * c)];
}

/// GPX de uma corrida de rua sintética: um laço por quarteirões, com subidas
/// e variação de ritmo. Usado só nos prints.
String streetGpx({required DateTime startUtc, required double distanceM, double baseSpeed = 3.2, int seed = 3}) {
  final q = streetShape(seed);
  final acc = <double>[0];
  for (var i = 1; i < q.length; i++) {
    acc.add(acc.last + math.sqrt(math.pow(q[i].$1 - q[i - 1].$1, 2) + math.pow(q[i].$2 - q[i - 1].$2, 2)));
  }
  final k = distanceM / acc.last;
  final buf = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<gpx version="1.1" creator="teste" xmlns="http://www.topografix.com/GPX/1/1"><trk><trkseg>');
  const lat0 = -22.806, lon0 = -45.192;
  var d = 0.0, i = 0, t = 0;
  while (d <= distanceM) {
    while (i < q.length - 2 && acc[i + 1] * k < d) {
      i++;
    }
    final f = ((d / k - acc[i]) / math.max(1e-9, acc[i + 1] - acc[i])).clamp(0.0, 1.0);
    final x = (q[i].$1 + (q[i + 1].$1 - q[i].$1) * f) * k, y = (q[i].$2 + (q[i + 1].$2 - q[i].$2) * f) * k;
    final p = d / distanceM;
    final ele = 536 + 30 * _wave(p * 3.2 + seed, seed + 4) + 24 * math.pow(math.sin(p * math.pi), 2);
    final time = startUtc.add(Duration(seconds: t)).toIso8601String().replaceFirst('.000', '');
    buf.writeln('<trkpt lat="${(lat0 - y / 111195).toStringAsFixed(7)}" lon="${(lon0 + x / (111195 * math.cos(lat0 * math.pi / 180))).toStringAsFixed(7)}">'
        '<ele>${ele.toStringAsFixed(1)}</ele><time>$time</time></trkpt>');
    d += baseSpeed * (0.90 + 0.22 * _wave(p * 9 + seed, seed + 9));
    t++;
  }
  buf.writeln('</trkseg></trk></gpx>');
  return buf.toString();
}

/// Dez anos de corridas (só o resumo e o traçado), para ver as telas com um
/// histórico longo.
Future<void> seedYears(PaceDatabase db, DateTime now) async {
  const perMonth = {2016: 30.0, 2017: 110.0, 2018: 235.0, 2019: 310.0, 2020: 220.0, 2021: 330.0, 2022: 215.0, 2023: 90.0, 2024: 60.0, 2025: 45.0, 2026: 62.0};
  final shapes = [for (var s = 1; s <= 24; s++) streetShape(s)];
  var n = 0;
  for (var day = DateTime(2016, 11, 6); day.isBefore(now.subtract(const Duration(days: 45))); day = day.add(const Duration(days: 1))) {
    final season = 0.62 + 0.55 * math.sin((day.month - 2) / 12 * 2 * math.pi) + 0.5 * _h(day.year * 53 + day.month * 7);
    final target = perMonth[day.year]! * season.clamp(0.25, 1.5);
    final i = day.difference(DateTime(2016)).inDays;
    if (_h(i * 3.1) > (target / 240).clamp(0.10, 0.62)) continue;
    final km = 4 + 9 * _h(i * 1.7) + (_h(i * 5.3) > 0.9 ? 8 : 0);
    final pace = 330 - 26 * _h(day.year * 3) + 34 * _h(i * 2.3) - 12;
    final q = shapes[(_h(i * 9.1) * shapes.length).floor()];
    final step = (q.length / 70).ceil();
    final prev = [for (var k = 0; k < q.length; k += step) '${(-22.806 - q[k].$2 * 0.012).toStringAsFixed(5)},${(-45.192 + q[k].$1 * 0.013).toStringAsFixed(5)}'].join(';');
    final start = DateTime.utc(day.year, day.month, day.day, 8, 30);
    final sec = (km * pace).round();
    await db.insertActivity(Activity(
      start: start,
      end: start.add(Duration(seconds: sec)),
      movingSec: sec,
      elapsedSec: sec,
      distanceM: km * 1000,
      calories: km * 74,
      elevGain: km * 5,
      type: _h(i * 4.7) > 0.8 ? 'Rodagem longa' : 'Corrida livre',
      source: ActivitySource.tcx,
      preview: prev,
    ));
    n++;
  }
  assert(n > 300);
}
