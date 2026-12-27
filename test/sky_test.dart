import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pace/ui/world/sky.dart';

void main() {
  test('nascer e pôr do sol em Guaratinguetá (22/11)', () {
    final s = SunTimes.of(DateTime(2026, 11, 22, 12), -22.81, -45.19);
    // Referência: nascer ~05:13 e pôr ~18:28 (UTC-3).
    expect(s.sunrise.toUtc().difference(DateTime.utc(2026, 11, 22, 8, 13)).inMinutes.abs(), lessThan(8));
    expect(s.sunset.toUtc().difference(DateTime.utc(2026, 11, 22, 21, 28)).inMinutes.abs(), lessThan(8));
  });

  test('momentos seguem o sol', () {
    final s = SunTimes.of(DateTime(2026, 6, 21, 12), -22.81, -45.19);
    SkyMoment at(DateTime t) => SkyInfo.at(t).moment;
    expect(at(s.sunrise.subtract(const Duration(minutes: 30))), SkyMoment.aurora);
    expect(at(s.sunrise.add(const Duration(minutes: 20))), SkyMoment.sunrise);
    expect(at(s.sunrise.add(const Duration(hours: 4))), SkyMoment.day);
    expect(at(s.sunset.subtract(const Duration(minutes: 30))), SkyMoment.sunset);
    expect(at(s.sunset.add(const Duration(minutes: 20))), SkyMoment.dusk);
    expect(at(s.sunset.add(const Duration(hours: 3))), SkyMoment.night);
  });

  test('texto branco sobre o céu tem contraste em qualquer hora', () {
    double contrast(Color c) => 1.05 / (c.computeLuminance() + 0.05);
    for (var h = 0; h < 24; h++) {
      for (final day in [DateTime(2026, 6, 21), DateTime(2026, 12, 21)]) {
        final l = SkyInfo.at(day.add(Duration(hours: h, minutes: 20))).look;
        // Data e saudação ficam no quarto de cima do céu.
        expect(contrast(l.top), greaterThan(4.4), reason: '$h h, topo');
        expect(contrast(Color.lerp(l.top, l.mid, 0.16)!), greaterThan(3.4), reason: '$h h, saudação');
      }
    }
  });
}
