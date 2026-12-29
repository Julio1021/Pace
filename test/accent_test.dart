import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pace/core/theme.dart';
import 'package:pace/state/app_state.dart';
import 'package:pace/ui/glass/glass.dart';
import 'package:pace/ui/widgets/look_change.dart';

import 'helpers.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  for (final g in const [Greens.mint, Greens.lime]) {
    test('os tons do verde ${g.accent.key} leem bem onde são usados', () {
      // Letra escura sobre o que é cheio e para tocar.
      for (final tone in const [GlassTone.day, GlassTone.night, GlassTone.clear]) {
        final p = Pal(tone, g);
        expect(_contrast(p.chosen, PaceColors.onVivid), greaterThan(7), reason: '$tone');
      }
      expect(_contrast(g.vivid, PaceColors.onVivid), greaterThan(7));
      expect(_contrast(g.wash, PaceColors.ink), greaterThan(7));
      // Letra branca, e letra verde sobre o branco.
      expect(_contrast(g.fill, Colors.white), greaterThan(4.5));
      expect(_contrast(g.dark, Colors.white), greaterThan(4.5));
      expect(_contrast(g.darker, Colors.white), greaterThan(7));
      expect(_contrast(g.deep, Colors.white), greaterThan(3));
      expect(_contrast(g.band, g.onBand), greaterThan(4.5));
      // Sobre a noite.
      expect(_contrast(g.bright, PaceColors.bgDark), greaterThan(7));
      expect(_contrast(g.bright, PaceColors.cardDark), greaterThan(7));
    });
  }

  test('no limão, os dias do calendário e o que é chapado levam letra escura', () {
    for (final tone in const [GlassTone.day, GlassTone.clear]) {
      const g = Greens.lime;
      final p = Pal(tone, g);
      expect(_contrast(p.gel, p.onGel), greaterThan(7));
      expect(_contrast(p.gelPale, p.onGel), greaterThan(7));
      expect(_contrast(g.solid, g.onSolid), greaterThan(7));
      expect(_contrast(g.low, g.onSolid), greaterThan(4.5));
    }
  });

  test('do lento ao rápido, o laranja nunca se confunde com o verde', () {
    double hue(Color c) => HSVColor.fromColor(c).hue;
    for (final ramp in [for (final g in const [Greens.mint, Greens.lime]) ...[g.ramp, g.rampDay]]) {
      final h = [for (final c in ramp) hue(c)];
      expect(h.first, lessThan(40));
      expect(h.last - h.first, greaterThan(60));
      for (var i = 1; i < h.length - 1; i++) {
        expect(h[i], greaterThan(h[i - 1]));
      }
      // A ponta rápida é bem mais escura que a do meio: dá para ver sem distinguir a cor.
      expect(ramp.last.computeLuminance(), lessThan(ramp[2].computeLuminance() * 0.6));
    }
  });

  test('a escolha do verde fica guardada; quem nunca mexeu continua na menta', () async {
    final db = await openTestDb();
    final app = AppState()..autoBackground = false;
    await app.init(database: db);
    expect(app.accent, Accent.mint);
    var told = 0;
    app.addListener(() => told++);
    await app.setAccent(Accent.lime);
    expect(told, 1);
    final again = AppState()..autoBackground = false;
    await again.init(database: db);
    expect(again.accent, Accent.lime);
    await again.setAccent(Accent.mint);
    final back = AppState()..autoBackground = false;
    await back.init(database: db);
    expect(back.accent, Accent.mint);
  });

  testWidgets('a troca não perde o lugar nem o que estava aberto, e a onda acaba', (tester) async {
    final accent = ValueNotifier(Accent.mint);
    final finish = ValueNotifier(GlassFinish.clear);
    addTearDown(accent.dispose);
    addTearDown(finish.dispose);
    Color? seen;
    await tester.pumpWidget(ListenableBuilder(
      listenable: Listenable.merge([accent, finish]),
      builder: (_, __) => MaterialApp(
        theme: buildTheme(finish.value == GlassFinish.clear ? GlassTone.clear : GlassTone.day, Greens.of(accent.value)),
        themeAnimationDuration: Duration.zero,
        builder: (_, child) => LookChange(finish: finish.value, accent: accent.value, child: child!),
        home: Scaffold(
          body: ListView.builder(
            itemCount: 60,
            itemBuilder: (context, i) {
              seen = Pal.of(context).chosen;
              return SizedBox(height: 60, child: Text('linha $i'));
            },
          ),
        ),
      ),
    ));
    expect(seen, const Color(0xFF17D79C));
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();
    final list = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    final place = list.pixels;
    expect(place, greaterThan(300));

    int layers() => tester.widget<Stack>(find.descendant(of: find.byType(LookChange), matching: find.byType(Stack)).first).children.length;
    expect(layers(), 1);
    for (final change in [() => accent.value = Accent.lime, () => finish.value = GlassFinish.frosted, () => accent.value = Accent.mint]) {
      await tester.tapAt(const Offset(200, 300));
      change();
      await tester.pump();
      expect(layers(), 2);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(layers(), 1);
      expect(list.pixels, place);
    }
    expect(seen, const Color(0xFF17D79C));

    // Dois toques seguidos: a segunda onda sai do que estava na tela, sem erro nem sobra.
    for (final (i, a) in const [Accent.lime, Accent.mint, Accent.lime].indexed) {
      await tester.tapAt(Offset(100.0 + 90 * i, 260));
      accent.value = a;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      expect(layers(), 2);
      expect(tester.takeException(), isNull);
    }
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    expect(layers(), 1);
    expect(seen, const Pal(GlassTone.day, Greens.lime).chosen);
  });
}
