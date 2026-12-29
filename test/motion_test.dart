// Telas com as animações ligadas: nada pode quebrar enquanto algo se mexe.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:pace/core/theme.dart';
import 'package:pace/ui/glass/glass.dart';
import 'package:pace/data/import_service.dart';
import 'package:pace/data/importers.dart';
import 'package:pace/domain/intro_messages.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/services/recorder.dart';
import 'package:pace/state/app_state.dart';
import 'package:pace/ui/intro_overlay.dart';
import 'package:pace/ui/screens/achievements_screen.dart';
import 'package:pace/ui/screens/activity_detail_screen.dart';
import 'package:pace/ui/screens/onboarding_screen.dart';
import 'package:pace/ui/screens/plans_screen.dart';
import 'package:pace/ui/screens/records_screen.dart';
import 'package:pace/ui/screens/year_review_screen.dart';
import 'package:pace/ui/shell.dart';
import 'package:pace/ui/widgets/achievement_widgets.dart';
import 'package:pace/ui/widgets/medal_rack.dart';
import 'package:pace/ui/widgets/route_widgets.dart';
import 'package:pace/ui/widgets/share_card.dart';
import 'package:pace/ui/world/scenery.dart';
import 'package:provider/provider.dart';

import 'helpers.dart';

late AppState _app;
late Recorder _rec;

Future<void> _env(WidgetTester tester, {bool data = true}) async {
  tester.view.physicalSize = const Size(390 * 2, 844 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.runAsync(() async {
    final db = await openTestDb();
    if (data) {
      await db.saveProfile(const UserProfile(name: 'Júlio César', weightKg: 74, level: 'Intermediário', weeklyGoalKm: 20));
      final now = DateTime.now().toUtc();
      final day = DateTime.utc(now.year, now.month, now.day, 8, 40);
      await ImportService.run(
        db,
        [
          for (final (d, km) in const [(1, 5.4), (3, 6.8), (9, 10.6), (16, 5.2)])
            ImportItem('m_$d.gpx', utf8.encode(streetGpx(startUtc: day.subtract(Duration(days: d)), distanceM: km * 1000, seed: d))),
        ],
        weightKg: 74,
      );
      await seedYears(db, DateTime.now());
    }
    _app = AppState()..autoBackground = false;
    await _app.init(database: db);
    await _app.afterChange();
    _rec = Recorder(db: () => _app.db, weightKg: () => _app.profile.weightForCalc);
  });
}

Widget _host(Widget home) => MultiProvider(
      providers: [ChangeNotifierProvider.value(value: _app), ChangeNotifierProvider.value(value: _rec)],
      child: MaterialApp(
        theme: buildTheme(GlassTone.day),
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: home,
      ),
    );

/// Deixa o tempo passar, quadro a quadro, e o banco responder.
Future<void> _run(WidgetTester tester, int ms) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await tester.runAsync(() => Scenery.instance.settle()); // as paisagens abrem em segundo plano
  for (var t = 0; t < ms; t += 40) {
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(tester.takeException(), isNull);
}

/// Espera algo que depende do banco de verdade (numa máquina cheia, demora mais).
Future<void> _until(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await _run(tester, 40);
  }
}

/// Desmonta e espera os temporizadores acabarem.
Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 6));
}

void main() {
  setUpAll(() async {
    MapConfig.tilesEnabled = false;
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final e in const {
      'Archivo': ['Regular', 'Medium', 'SemiBold', 'Bold'],
      'ArchivoWide': ['SemiBold', 'Bold'],
      'ArchivoNum': ['Medium', 'Bold'],
    }.entries) {
      final f = FontLoader(e.key);
      for (final w in e.value) {
        f.addFont(File('assets/fonts/${e.key}-$w.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      }
      await f.load();
    }
  });

  testWidgets('abas', (tester) async {
    await _env(tester);
    await tester.pumpWidget(_host(const HomeShell()));
    await _run(tester, 2400);
    for (final i in [1, 3, 4, 0]) {
      await tester.tap(find.byKey(ValueKey('nav-$i')));
      await _run(tester, 1800);
      if (i == 3) {
        await tester.tapAt(const Offset(150, 330)); // encosta de um ano
        await _run(tester, 400);
        await tester.drag(find.byType(ListView).first, const Offset(0, -900));
        await _run(tester, 600);
      }
      if (i == 4) {
        await tester.tapAt(const Offset(262, 96)); // o Guará se esconde
        await _run(tester, 1700);
      }
    }
    await _end(tester);
  });

  // A barra de navegação do Android recebe a cor da tela: os botões precisam
  // contrastar com ela, senão somem.
  testWidgets('botões do Android legíveis em todas as telas', (tester) async {
    await _env(tester);
    void check(String name) {
      final s = SystemChrome.latestStyle;
      expect(s, isNotNull, reason: name);
      final light = s!.systemNavigationBarColor!.computeLuminance() > 0.4;
      expect(s.systemNavigationBarIconBrightness, light ? Brightness.dark : Brightness.light, reason: name);
    }

    final a = _app.activities.first;
    final screens = <String, Widget>{
      'detalhe': ActivityDetailScreen(activityId: a.id!),
      'recordes': const RecordsScreen(),
      'medalhas': const AchievementsScreen(),
      'planos': const PlansScreen(),
      'compartilhar': ShareRunScreen(activity: a),
      'retrospectiva': const YearReviewScreen(year: 2021),
      'cadastro': const OnboardingScreen(),
      'abas': const HomeShell(),
    };
    for (final e in screens.entries) {
      await tester.pumpWidget(_host(KeyedSubtree(key: ValueKey(e.key), child: e.value)));
      await _run(tester, 700);
      check(e.key);
    }
    for (final i in [1, 3, 4, 0]) {
      await tester.tap(find.byKey(ValueKey('nav-$i')));
      await _run(tester, 700);
      check('aba $i');
    }
    await _end(tester);
  });

  testWidgets('recordes e medalhas', (tester) async {
    await _env(tester);
    await tester.pumpWidget(_host(const RecordsScreen()));
    await _run(tester, 2600);
    await tester.tap(find.text('1 km').first);
    await _run(tester, 1400);
    await tester.pumpWidget(_host(const AchievementsScreen(key: ValueKey('m'))));
    await _run(tester, 1200);
    // Desliza a barra: as medalhas balançam e depois param.
    final rail = find.descendant(of: find.byType(MedalRail).first, matching: find.byType(ListView));
    await tester.fling(rail, const Offset(-240, 0), 1600);
    await _run(tester, 3000);
    await tester.fling(rail, const Offset(400, 0), 2000);
    await _run(tester, 1500);
    await tester.tap(find.text('10 corridas').first);
    await _run(tester, 1900);
    expect(find.byType(MedalCoin), findsOneWidget);
    await tester.drag(find.byType(MedalCoin), const Offset(130, 0));
    await _run(tester, 1500);
    await tester.tap(find.byType(MedalCoin));
    await _run(tester, 1500);
    await _end(tester);
  });

  testWidgets('cadastro inteiro', (tester) async {
    await _env(tester, data: false);
    await tester.pumpWidget(_host(const OnboardingScreen()));
    await _run(tester, 1200);
    await tester.tap(find.text('Vamos começar'));
    await _run(tester, 1500);
    await tester.enterText(find.byType(TextField), 'Júlio César');
    await _run(tester, 200);
    await tester.tap(find.text('Continuar'));
    await _run(tester, 1500);
    await tester.tap(find.text('Pular por enquanto'));
    await _run(tester, 1500);
    await tester.tap(find.text('Avançado'));
    await tester.tap(find.text('Continuar'));
    await _run(tester, 1500);
    await tester.tap(find.byTooltip('Voltar'));
    await _run(tester, 1500);
    await tester.tap(find.text('Continuar'));
    await _run(tester, 1500);
    await tester.tap(find.text('Concluir'));
    await _run(tester, 2000);
    expect(find.text('Tudo pronto, Júlio!'), findsOneWidget);
    await tester.tap(find.text('Bora correr'));
    await _until(tester, () => _app.profile.name.isNotEmpty);
    expect(_app.profile.name, 'Júlio César');
    expect(_app.profile.level, 'Avançado');
    expect(_app.profile.weeklyGoalKm, 35);
    await _end(tester);
  });

  testWidgets('abertura em todos os modos fecha sozinha', (tester) async {
    await _env(tester);
    for (final e in IntroEntrance.values) {
      for (final p in [GuaraPoseHint.wave, GuaraPoseHint.sleep]) {
        var done = false;
        await tester.pumpWidget(_host(IntroOverlay(
          key: ValueKey('$e$p'),
          onDone: () => done = true,
          message: IntroMessage(title: 'Bom dia, Júlio!', text: 'Faltam 8,3 km para a meta da semana.', tip: 'Aqueça antes de acelerar.', tipIsAdvice: true, pose: p, entrance: e),
        )));
        await _run(tester, 3200);
        expect(done, isFalse, reason: 'tem que dar tempo de ler');
        await _run(tester, 9000);
        expect(done, isTrue, reason: '$e');
      }
    }
    await _end(tester);
  });

  testWidgets('retrospectiva do começo ao fim', (tester) async {
    await _env(tester);
    await tester.pumpWidget(_host(YearReviewScreen(year: DateTime.now().year)));
    await _run(tester, 1500);
    for (var i = 0; i < 9; i++) {
      await tester.tapAt(const Offset(330, 420));
      await _run(tester, i == 4 ? 2600 : 900);
    }
    expect(find.text('Compartilhar o meu ano'), findsOneWidget);
    await _run(tester, 1500);
    await _end(tester);
  });

  testWidgets('treino, replay e compartilhar', (tester) async {
    await _env(tester);
    final a = _app.activities.first;
    await tester.pumpWidget(_host(ActivityDetailScreen(activityId: a.id!, justFinished: true)));
    await _run(tester, 9500);
    await tester.pumpWidget(_host(ShareRunScreen(key: const ValueKey('s'), activity: a, highlight: 'Novo recorde: 5 km')));
    await _run(tester, 2200);
    for (final s in ShareStyle.values.skip(1)) {
      await tester.tap(find.text(s.label));
      await _run(tester, 600);
    }
    await tester.tap(find.text('Stories'));
    await _run(tester, 600);
    await tester.pumpWidget(_host(const PlansScreen(key: ValueKey('p'))));
    await _run(tester, 1200);
    await _end(tester);
  });
}
