import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/ui/world/alive.dart';
import 'package:pace/ui/world/ducks.dart';
import 'package:pace/ui/world/place_scene.dart';
import 'package:pace/ui/world/sky.dart';

void main() {
  test('o rodízio passa por todos os lugares, um por dia, sem repetir', () {
    for (final sport in Sport.values) {
      final all = Place.forSport(sport);
      final seen = [for (var i = 0; i < all.length; i++) Place.of(sport, DateTime(2027, 1, 1 + i, 7))];
      expect(seen.toSet(), all.toSet());
      expect(Place.of(sport, DateTime(2027, 1, 1, 5)), Place.of(sport, DateTime(2027, 1, 1, 23)));
    }
    expect({...Place.runs, ...Place.rides}, Place.values.toSet());
  });

  test('o lugar escolhido fica; um nome que não é da modalidade volta ao rodízio', () {
    final day = DateTime(2027, 3, 9);
    expect(Place.of(Sport.run, day, 'cachoeira'), Place.veil);
    expect(Place.of(Sport.run, day.add(const Duration(days: 1)), 'cachoeira'), Place.veil);
    expect(Place.of(Sport.bike, day, 'cachoeira'), Place.of(Sport.bike, day));
    expect(Place.of(Sport.run, day, ''), Place.of(Sport.run, day));
  });

  test('cada lugar tem as sete luzes e o mapa do que se mexe', () {
    for (final p in Place.values) {
      for (final h in ['aurora', 'nascer', 'dia', 'por', 'anoitecer', 'noite', 'nublado']) {
        expect(File('assets/cenas/${p.image}_$h.webp').existsSync(), isTrue, reason: '${p.image} $h');
      }
      expect(File('assets/cenas/${p.map}.webp').existsSync(), isTrue, reason: p.map);
    }
  });

  testWidgets('o que se mexe fica dentro dos trechos pintados, e nenhum se sobrepõe', (tester) async {
    expect(aliveParts.keys.toSet(), {for (final p in Place.values) if (p.map.endsWith('_vivo')) p.image});
    for (final MapEntry(key: name, value: l) in aliveParts.entries) {
      final (w, h, data) = (await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(File('assets/cenas/${name}_vivo.webp').readAsBytesSync());
        final im = (await codec.getNextFrame()).image;
        return (im.width, im.height, (await im.toByteData())!);
      }))!;
      final cell = w / 2 / aliveGrid, times = <int, int>{};
      for (var i = 0; i < l.length; i += 4) {
        for (var y = l[i + 1]; y < l[i + 3]; y++) {
          for (var x = l[i]; x < l[i + 2]; x++) {
            times.update(y * aliveGrid + x, (n) => n + 1, ifAbsent: () => 1);
          }
        }
      }
      expect(times.values.every((n) => n == 1), isTrue, reason: '$name: trechos sobrepostos');
      var moving = 0, out = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w ~/ 2; x++) {
          final o = (y * w + x) * 4;
          if (data.getUint8(o) < 4 && data.getUint8(o + 1) < 4 && data.getUint8(o + 2) < 4) continue;
          moving++;
          if (!times.containsKey(((y + 0.5) / cell).floor() * aliveGrid + ((x + 0.5) / cell).floor())) out++;
        }
      }
      expect(moving, greaterThan(1000), reason: name);
      expect(out, 0, reason: name);
    }
  });

  group('patos', () {
    final ducks = Ducks.read(ByteData.sublistView(File('assets/cenas/patos.bin').readAsBytesSync()));

    test('nadam sem saltos e param para comer', () {
      for (final p in [Place.ducks, Place.cherry]) {
        for (final w in p.swimmers) {
          var last = w.at(0);
          for (var t = 0.05; t < 180; t += 0.05) {
            final now = w.at(t), v = (now - last).distance / 0.05;
            expect(v, lessThan(0.75), reason: '${p.image} ${w.kind} em $t');
            if (w.meal(t) > 0.98) expect(v, lessThan(0.03), reason: 'comendo em $t');
            last = now;
          }
          expect([for (var t = 0.0; t < 60; t += 0.2) w.meal(t)].any((m) => m > 0.9), w.dips);
        }
      }
    });

    testWidgets('aparecem no lago em todas as luzes', (tester) async {
      final sun = SunTimes.of(DateTime(2027, 1, 5), SkyInfo.defaultLat, SkyInfo.defaultLon);
      for (final at in [sun.sunrise, sun.sunrise.add(const Duration(hours: 4)), sun.sunset, sun.sunset.add(const Duration(hours: 3))]) {
        final rec = ui.PictureRecorder();
        final sec = ValueNotifier(9.0);
        DuckPainter(ducks, Place.ducks.swimmers, Place.ducks.eye, SkyInfo.at(at), (s) => const Rect.fromLTWH(0, 0, 360, 700), sec).paint(Canvas(rec), const Size(360, 700));
        final pic = rec.endRecording(), im = pic.toImageSync(360, 700);
        final data = (await tester.runAsync(() => im.toByteData()))!;
        var drawn = 0;
        for (var i = 3; i < data.lengthInBytes; i += 4) {
          if (data.getUint8(i) > 200) drawn++;
        }
        expect(drawn, greaterThan(150));
        im.dispose();
        pic.dispose();
      }
    });
  });
}
