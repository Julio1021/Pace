import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:pace/core/format.dart';
import 'package:pace/core/theme.dart';
import 'package:pace/ui/glass/backdrop.dart';
import 'package:pace/ui/glass/glass.dart';
import 'package:pace/ui/glass/menu.dart';
import 'package:pace/ui/widgets/pickers.dart';
import 'package:pace/ui/widgets/scene_scroll.dart';
import 'package:pace/ui/widgets/settings.dart';
import 'package:pace/ui/widgets/week_road.dart';
import 'package:pace/ui/world/sky.dart';
import 'package:pace/ui/world/trail.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  /// Uma tela com um botão que chama [open] e guarda a resposta.
  Future<List<Object?>> screen(WidgetTester tester, Future<Object?> Function(BuildContext) open) async {
    tester.view
      ..physicalSize = const Size(720, 1520)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final got = <Object?>[];
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(GlassTone.day),
      home: Scaffold(
        body: Center(
          child: Builder(builder: (context) => TextButton(onPressed: () async => got.add(await open(context)), child: const Text('abrir'))),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    return got;
  }

  /// Gira a roda [i] por [n] casas (para cima = depois).
  Future<void> spin(WidgetTester tester, int i, int n) async {
    await tester.drag(find.byType(ListWheelScrollView).at(i), Offset(0, -54.0 * n));
    await tester.pumpAndSettle();
  }

  group('rodas', () {
    testWidgets('hora: gira, dá a volta e devolve', (tester) async {
      final got = await screen(tester, (c) => pickTime(c, title: 'Hora do lembrete', start: const TimeOfDay(hour: 23, minute: 45)));
      expect(find.text('Hora do lembrete'), findsOneWidget);
      await spin(tester, 0, 2);
      await spin(tester, 1, -3);
      await tester.tap(find.text('Pronto'));
      await tester.pumpAndSettle();
      expect(got, [const TimeOfDay(hour: 1, minute: 42)]);
    });

    testWidgets('sem mexer devolve a hora de antes; fechar não muda nada', (tester) async {
      var got = await screen(tester, (c) => pickTime(c, title: 'Hora', start: const TimeOfDay(hour: 6, minute: 5)));
      await tester.tap(find.text('Pronto'));
      await tester.pumpAndSettle();
      expect(got, [const TimeOfDay(hour: 6, minute: 5)]);
      got = await screen(tester, (c) => pickTime(c, title: 'Hora', start: const TimeOfDay(hour: 6, minute: 5)));
      await tester.tapAt(const Offset(180, 60));
      await tester.pumpAndSettle();
      expect(got, [null]);
    });

    testWidgets('data: 31 de janeiro vira 28 em fevereiro', (tester) async {
      final got = await screen(tester, (c) => pickDate(c, title: 'Data', start: DateTime(1991, 1, 31), firstYear: 1920, last: DateTime(2026, 12, 28)));
      await spin(tester, 1, 1);
      await tester.tap(find.text('Pronto'));
      await tester.pumpAndSettle();
      expect(got, [DateTime(1991, 2, 28)]);
    });

    testWidgets('data: não passa do último dia', (tester) async {
      final got = await screen(tester, (c) => pickDate(c, title: 'Data', start: DateTime(2026, 11, 30), firstYear: 1920, last: DateTime(2026, 12, 28)));
      await spin(tester, 1, 1);
      await tester.tap(find.text('Pronto'));
      await tester.pumpAndSettle();
      expect(got, [DateTime(2026, 12, 28)]);
    });
  });

  testWidgets('menu de três pontinhos abre, escolhe e fecha', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1520)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final got = <int>[];
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(GlassTone.day),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomRight,
          child: GlassMenuButton<int>(
            tooltip: 'Opções',
            onSelected: got.add,
            options: const [
              (value: 1, icon: Icons.check, label: 'Guardar', danger: false),
              (value: 2, icon: Icons.delete, label: 'Excluir', danger: true),
            ],
          ),
        ),
      ),
    ));
    await tester.tap(find.byTooltip('Opções'));
    await tester.pumpAndSettle();
    // No canto de baixo da tela, ele abre por cima do botão e cabe inteiro.
    expect(tester.getRect(find.text('Excluir')).bottom, lessThan(760));
    expect(tester.getRect(find.text('Excluir')).right, lessThan(360));
    await tester.tapAt(const Offset(40, 40));
    await tester.pumpAndSettle();
    expect(find.text('Excluir'), findsNothing);
    expect(got, isEmpty);
    await tester.tap(find.byTooltip('Opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();
    expect(got, [2]);
    expect(find.text('Guardar'), findsNothing);
  });

  testWidgets('o que fica à direita termina junto com o risco', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(GlassTone.day),
      home: Scaffold(
        body: SettingGroup(children: [
          SettingRow(title: 'Texto', trailing: const Text('Informar')),
          SettingSwitch(title: 'Chave', value: true, onChanged: (_) {}),
          const SettingRow(title: 'Escolha', trailing: CheckGem()),
        ]),
      ),
    ));
    final edge = tester.getRect(find.byType(Groove).first).right;
    expect(tester.getRect(find.text('Informar')).right, moreOrLessEquals(edge, epsilon: 0.6));
    expect(tester.getRect(find.byType(CheckGem)).right, moreOrLessEquals(edge, epsilon: 0.6));
    expect(tester.getRect(find.byType(GlassSwitch)).right - 2, moreOrLessEquals(edge, epsilon: 0.6));
  });

  test('o texto lê bem sobre as folhas, seja qual for a paisagem', () {
    const w = 64, h = 96;
    final r = math.Random(7);
    // Cores ao acaso, das apagadas às mais vivas, e as extremas.
    final src = Uint8List.fromList([
      for (var i = 0; i < w * h; i++) ...[for (var c = 0; c < 3; c++) i < 27 ? (i ~/ math.pow(3, c)) % 3 * 127 : r.nextInt(256), 255],
    ]);
    final out = milky(src, w, h);
    expect(out.length, w * 2 * h * 4);
    const pal = Pal(GlassTone.day), lime = Pal(GlassTone.day, Greens.lime);
    final inks = [pal.muted, pal.greenText, lime.greenText, pal.youText, pal.bad, pal.ink].map((c) => c.computeLuminance()).toList();
    var least = 99.0;
    for (var y = 0; y < h; y++) {
      for (var x = w; x < 2 * w; x++) {
        final i = (y * 2 * w + x) * 4;
        final bg = Color.fromARGB(255, out[i], out[i + 1], out[i + 2]).computeLuminance();
        for (final ink in inks) {
          least = math.min(least, (bg + 0.05) / (ink + 0.05));
        }
      }
    }
    expect(least, greaterThan(4.45));
  });

  test('no translúcido também: o véu escurece só o que precisa', () {
    const w = 64, h = 96;
    final r = math.Random(11);
    final src = Uint8List.fromList([
      for (var i = 0; i < w * h; i++) ...[for (var c = 0; c < 3; c++) i < 27 ? (i ~/ math.pow(3, c)) % 3 * 127 : r.nextInt(256), 255],
    ]);
    const pal = Pal(GlassTone.clear), lime = Pal(GlassTone.clear, Greens.lime);
    final inks = [pal.muted, pal.greenText, lime.greenText, pal.youText, pal.bad, pal.ink].map((c) => c.computeLuminance()).toList();
    var least = 99.0, light = 0.0;
    for (final look in SkyLook.looks.values) {
      final l = look.water, deep = Color.from(alpha: 1, red: l.r * 0.40, green: l.g * 0.40 + 0.01, blue: l.b * 0.40 + 0.02);
      final out = veiled(src, w, h, deep);
      expect(out.length, w * 2 * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final i = (y * w + x) * 4, m = (y * 2 * w + w + x) * 4, a = out[m + 3];
          // O véu por cima da paisagem, mais a claridade da folha.
          int over(int c) => (src[i + c] * (255 - a) / 255 + out[m + c] + 0.016 * 255).round().clamp(0, 255);
          final bg = Color.fromARGB(255, over(0), over(1), over(2)).computeLuminance();
          light = math.max(light, bg);
          for (final ink in inks) {
            least = math.min(least, (ink + 0.05) / (bg + 0.05));
          }
        }
      }
    }
    expect(least, greaterThan(4.45), reason: 'fundo mais claro: $light');
  });

  testWidgets('no translúcido a cena sobe junto com a folha e para quando ela chega ao alto', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1520)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    addTearDown(() => Backdrop.clear = false);
    const scene = Key('cena'), sheet = Key('folha');

    Future<void> open(GlassTone tone) async {
      Backdrop.clear = tone == GlassTone.clear;
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(tone),
        theme: buildTheme(tone),
        home: Builder(
          builder: (context) => SceneScroll(
            sky: SkyInfo.at(DateTime(2026, 12, 29, 12)),
            sceneHeight: 446,
            sheetTop: 400,
            scene: SizedBox(key: scene, height: SceneScroll.depth(context, 446) ?? 446),
            header: const SizedBox(),
            sheet: const SizedBox(key: sheet, height: 2200),
          ),
        ),
      ));
      await tester.pump();
    }

    Future<(double, double)> at(double y) async {
      tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(y);
      await tester.pump();
      return (tester.getTopLeft(find.byKey(scene)).dy, tester.getTopLeft(find.byKey(sheet)).dy);
    }

    await open(GlassTone.clear);
    final (scene0, sheet0) = await at(0);
    expect(scene0, 0);
    // Juntas, ponto a ponto, enquanto a beirada da folha está na tela.
    for (final y in [90.0, 250.0, 400.0]) {
      final (a, b) = await at(y);
      expect(a, closeTo(-y, 0.01));
      expect(b, closeTo(sheet0 - y, 0.01));
    }
    // Depois a cena para sem tranco, e ainda cobre a tela até o pé.
    var last = -400.0, step = 40.0;
    for (var y = 440.0; y <= 760; y += 40) {
      final (a, _) = await at(y);
      expect(last - a, inInclusiveRange(-0.01, step + 0.01));
      step = last - a;
      last = a;
    }
    expect(last, closeTo(-480, 0.01));
    expect((await at(1500)).$1, closeTo(-480, 0.01));
    expect(tester.getBottomLeft(find.byKey(scene)).dy, greaterThanOrEqualTo(760));

    // No fosco nada mudou: ela anda a 40% da folha.
    await open(GlassTone.day);
    expect(await at(0), (0.0, sheet0));
    expect((await at(200)).$1, closeTo(-80, 0.01));
  });

  test('vitórias-régias só nos dias sem corrida, e dentro da tela', () {
    for (final width in [320.0, 360.0, 412.0, 600.0]) {
      final l = WeekRoadLayout(width, 30), step = (width - 33) / 7;
      for (var days = 0; days < 128; days++) {
        final busy = {for (var i = 0; i < 7; i++) if (days >> i & 1 == 1) i};
        final pads = l.pads(shelf: 600, busy: busy);
        for (final p in pads) {
          expect(p.x - p.w / 2, greaterThan(0), reason: '$width $busy');
          expect(p.x + p.w / 2, lessThan(width), reason: '$width $busy');
          if (p.y > 600) {
            expect(p.kind, PadKind.leaf, reason: 'embaixo há texto: nada de flor clara');
            continue;
          }
          // Por cima das calhas: nenhuma entra na coluna de um dia com corrida.
          for (final d in busy) {
            final left = 20 + step * d, right = left + step - 7;
            expect(p.x + p.w / 2 <= left + 3 || p.x - p.w / 2 >= right - 3, isTrue, reason: '$width dia $d de $busy: ${p.x} ± ${p.w / 2}');
          }
        }
        // Sempre há lago à vista enquanto sobra dia.
        expect(pads.where((p) => p.y < 600).isEmpty, busy.length == 7, reason: '$busy');
      }
    }
  });

  test('a última palavra não fica sozinha', () {
    expect(Fmt.tie('Sua corrida já está no histórico.'), 'Sua corrida já está no\u00A0histórico.');
    expect(Fmt.tie('Ativada'), 'Ativada');
    // Nem o número longe da unidade.
    expect(Fmt.tie('Aqueça 5 min. 6 × 1 min forte com 2 min leve.'), 'Aqueça 5\u00A0min. 6\u00A0×\u00A01\u00A0min forte com 2\u00A0min\u00A0leve.');
    expect(Fmt.tie('Semana 20 km, mês 80 km, ano 1.000 km'), 'Semana 20\u00A0km, mês 80\u00A0km, ano\u00A01.000\u00A0km');
    expect(Fmt.tie('Fiz 3 metas e 12 medalhas neste semestre inteiro'), 'Fiz 3 metas e 12 medalhas neste semestre\u00A0inteiro');
  });
}
