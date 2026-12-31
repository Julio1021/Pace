// Gera imagens (prints) das principais telas com dados de exemplo.
// Executado no GitHub Actions com:
//   flutter test --update-goldens --dart-define=PRINTS=true --dart-define=FLUTTER_ROOT=$FLUTTER_ROOT test/prints_test.dart
// Sem PRINTS=true os testes são ignorados.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:pace/core/format.dart';
import 'package:pace/domain/coach.dart';
import 'package:pace/domain/dark_test.dart';
import 'package:pace/domain/ghost.dart';
import 'package:pace/ui/screens/year_review_screen.dart';
import 'package:pace/core/theme.dart';
import 'package:pace/data/import_service.dart';
import 'package:pace/data/importers.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/domain/intro_messages.dart';
import 'package:pace/services/pcloud.dart';
import 'package:pace/services/phone.dart';
import 'package:pace/services/recorder.dart';
import 'package:pace/state/app_state.dart';
import 'package:pace/state/dark_controller.dart';
import 'package:pace/app.dart';
import 'package:pace/ui/glass/backdrop.dart';
import 'package:pace/ui/glass/glass.dart';
import 'package:pace/ui/intro_overlay.dart';
import 'package:pace/ui/screens/activity_detail_screen.dart';
import 'package:pace/domain/achievements.dart';
import 'package:pace/domain/plans.dart';
import 'package:pace/ui/widgets/achievement_widgets.dart';
import 'package:pace/ui/widgets/activity_tile.dart';
import 'package:pace/ui/widgets/share_card.dart';
import 'package:pace/ui/widgets/start_countdown.dart';
import 'package:pace/services/weather.dart';
import 'package:pace/ui/screens/evolution_screen.dart';
import 'package:pace/ui/screens/home_screen.dart';
import 'package:pace/ui/screens/reminders_screen.dart';
import 'package:pace/ui/screens/records_screen.dart';
import 'package:pace/ui/screens/cloud_backup_screen.dart';
import 'package:pace/ui/screens/dark_screen.dart';
import 'package:pace/ui/screens/plans_screen.dart';
import 'package:pace/ui/screens/profile_edit_screen.dart';
import 'package:pace/ui/screens/profile_screen.dart';
import 'package:pace/ui/screens/achievements_screen.dart';
import 'package:pace/ui/screens/import_screen.dart';
import 'package:pace/ui/screens/live_run_screen.dart';
import 'package:pace/ui/screens/onboarding_screen.dart';
import 'package:pace/ui/screens/run_setup_screen.dart';
import 'package:pace/ui/shell.dart';
import 'package:pace/ui/widgets/medal_rack.dart';
import 'package:pace/ui/widgets/look_change.dart';
import 'package:pace/ui/widgets/route_widgets.dart';
import 'package:pace/ui/world/place_scene.dart';
import 'package:pace/ui/world/scenery.dart';
import 'package:pace/ui/world/trail.dart';
import 'package:pace/ui/world/sky.dart';
import 'package:pace/ui/world/sky_now.dart';
import 'package:provider/provider.dart';

import 'fake_track.dart';
import 'helpers.dart';

const _enabled = bool.fromEnvironment('PRINTS');
const _flutterRoot = String.fromEnvironment('FLUTTER_ROOT');

/// Prints com o vidro fosco: --dart-define=VIDRO=fosco. No verde-limão: COR=limao.
final _finish = GlassFinishX.parse(const String.fromEnvironment('VIDRO'));
final _accent = AccentX.parse(const String.fromEnvironment('COR'));

/// O visual destes prints (os das trocas mudam no meio).
ThemeData _look(GlassFinish f, Accent a) {
  Backdrop.clear = f == GlassFinish.clear;
  return buildTheme(f == GlassFinish.clear ? GlassTone.clear : GlassTone.day, Greens.of(a));
}

Future<void> _loadFonts() async {
  final dir = Directory('$_flutterRoot/bin/cache/artifacts/material_fonts');
  if (!dir.existsSync()) return;
  final roboto = FontLoader('Roboto');
  final icons = FontLoader('MaterialIcons');
  for (final f in dir.listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    final data = f.readAsBytes().then((b) => ByteData.view(b.buffer));
    if (name.startsWith('Roboto-') && name.endsWith('.ttf') && !name.contains('Italic')) roboto.addFont(data);
    if (name.startsWith('MaterialIcons')) icons.addFont(data);
  }
  await roboto.load();
  await icons.load();
  const own = {
    'Archivo': ['Regular', 'Medium', 'SemiBold', 'Bold'],
    'ArchivoWide': ['SemiBold', 'Bold'],
    'ArchivoNum': ['Medium', 'Bold'],
  };
  for (final e in own.entries) {
    final f = FontLoader(e.key);
    for (final w in e.value) {
      f.addFont(File('assets/fonts/${e.key}-$w.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
    }
    await f.load();
  }
}

class _Env {
  final AppState app;
  final Recorder rec;
  _Env(this.app, this.rec);
}

Future<_Env> _makeEnv(WidgetTester tester, {bool withData = true, bool withProfile = true, bool years = false}) async {
  late _Env env;
  await tester.runAsync(() async {
    final db = await openTestDb();
    if (withProfile) {
      await db.saveProfile(UserProfile(
        name: 'Júlio César',
        birthDate: DateTime(1990, 5, 10),
        heightCm: 176,
        weightKg: 74,
        level: 'Intermediário',
        weeklyGoalKm: 20,
      ));
    }
    if (withData) {
      final now = DateTime.now().toUtc();
      final items = <ImportItem>[
        ImportItem('nrc_2016-11-24.tcx', fixture('nrc_2016-11-24.tcx')),
        ImportItem('nrc_2016-11-20.tcx', fixture('nrc_2016-11-20.tcx')),
      ];
      // Corridas de exemplo (só para os prints): últimas três semanas.
      const plan = [
        (days: 1, km: 6.2, v: 3.45),
        (days: 3, km: 5.0, v: 3.3),
        (days: 5, km: 10.4, v: 3.2),
        (days: 8, km: 5.6, v: 3.35),
        (days: 10, km: 7.1, v: 3.25),
        (days: 12, km: 12.0, v: 3.1),
        (days: 16, km: 5.0, v: 3.2),
        (days: 19, km: 8.3, v: 3.15),
        (days: 33, km: 6.0, v: 3.05),
        (days: 40, km: 9.0, v: 3.0),
      ];
      for (final p in plan) {
        final start = DateTime.utc(now.year, now.month, now.day, 9, 15).subtract(Duration(days: p.days));
        // Quase todas de rua; uma em voltas, como na pista.
        items.add(ImportItem(
            'ex_${p.days}.gpx',
            utf8.encode(p.days == 3
                ? syntheticGpx(startUtc: start, distanceM: p.km * 1000, baseSpeed: p.v)
                : streetGpx(startUtc: start, distanceM: p.km * 1000, baseSpeed: p.v, seed: p.days + 2))));
      }
      await ImportService.run(db, items, weightKg: 74);
      if (years) await seedYears(db, DateTime.now());
    }
    final app = AppState()..autoBackground = false;
    await app.init(database: db);
    await app.afterChange();
    if (years) {
      // Os treinos semeados não têm pontos: os melhores trechos vêm do ritmo.
      app.efforts = {
        ...app.efforts,
        for (final a in app.activities)
          if ((app.efforts[a.id] ?? const {}).isEmpty && a.paceSecPerKm != null)
            a.id!: {
              for (final (m, k) in const [(1000, 0.91), (5000, 0.975), (10000, 0.99), (21097, 1.02)])
                if (a.distanceM >= m) m: (a.paceSecPerKm! * k * m / 1000).round(),
            },
      };
      await app.saveProfile(app.profile);
    }
    final rec = Recorder(db: () => app.db, weightKg: () => app.profile.weightForCalc);
    app
      ..finish = _finish
      ..accent = _accent;
    env = _Env(app, rec);
  });
  return env;
}

/// Localização liberada e com bom sinal, como num celular já configurado.
void _allowLocation(WidgetTester tester) {
  final m = tester.binding.defaultBinaryMessenger;
  const pos = {'latitude': -22.81, 'longitude': -45.19, 'timestamp': 1798440000000, 'accuracy': 5.0, 'altitude': 530.0, 'heading': 0.0, 'speed': 0.0, 'speed_accuracy': 0.5};
  const geo = MethodChannel('flutter.baseflow.com/geolocator');
  m.setMockMethodCallHandler(geo, (c) async => switch (c.method) { 'checkPermission' || 'requestPermission' => 3, 'isLocationServiceEnabled' => true, 'getLastKnownPosition' || 'getCurrentPosition' => pos, _ => null });
  const up = EventChannel('flutter.baseflow.com/geolocator_updates');
  m.setMockStreamHandler(up, MockStreamHandler.inline(onListen: (args, sink) => sink.success(pos)));
  addTearDown(() {
    m.setMockMethodCallHandler(geo, null);
    m.setMockStreamHandler(up, null);
  });
}

Future<void> _settle(WidgetTester tester) async {
  // As paisagens abrem em segundo plano.
  await tester.runAsync(() => Scenery.instance.settle());
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 120));
  }
  // O vidro pega a cor do que está atrás.
  await tester.runAsync(Backdrop.refresh);
  await tester.pump();
}

Widget _wrap(_Env env, Widget home, {ThemeMode mode = ThemeMode.light, double textScale = 1, bool still = true, bool change = false}) => MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: env.app),
        ChangeNotifierProvider.value(value: env.rec),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _look(env.app.finish, env.app.accent),
        darkTheme: buildTheme(GlassTone.night, Greens.of(env.app.accent)),
        themeMode: mode,
        themeAnimationDuration: Duration.zero,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // Prints sem animação (mostra o estado final de cada efeito).
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(disableAnimations: still, textScaler: TextScaler.linear(textScale)),
          child: change ? LookChange(finish: env.app.finish, accent: env.app.accent, child: child!) : child!,
        ),
        home: home,
      ),
    );

Future<void> _shot(WidgetTester tester, String name, {double height = 844, double width = 390}) async {
  tester.view.physicalSize = Size(width * 2.0, height * 2.0);
  tester.view.devicePixelRatio = 2.0;
  await _settle(tester);
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('prints/$name.png'));
}

Future<void> _tab(WidgetTester tester, String label) async {
  const idx = {'Início': 0, 'Histórico': 1, 'Correr': 2, 'Evolução': 3, 'Perfil': 4};
  await tester.tap(find.byKey(ValueKey('nav-${idx[label]}')));
  await _settle(tester);
}

void main() {
  setUpAll(() async {
    MapConfig.tilesEnabled = false;
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
    if (_enabled) {
      await _loadFonts();
      await Glass.load();
    }
  });

  testWidgets('01 boas-vindas', (tester) async {
    final env = await _makeEnv(tester, withData: false, withProfile: false);
    await tester.pumpWidget(_wrap(env, const OnboardingScreen()));
    await _shot(tester, '01-boas-vindas');
    await tester.tap(find.text('Vamos começar'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'Júlio César');
    await _settle(tester);
    await _shot(tester, '01b-cadastro-nome');
    await tester.tap(find.text('Continuar'));
    await _settle(tester);
    await _shot(tester, '01c-cadastro-voce');
    await tester.tap(find.text('Pular por enquanto'));
    await _settle(tester);
    await tester.tap(find.text('Intermediário'));
    await _settle(tester);
    await _shot(tester, '01d-cadastro-nivel');
    await tester.tap(find.text('Continuar'));
    await _settle(tester);
    await _shot(tester, '01e-cadastro-meta');
    await tester.tap(find.text('Concluir'));
    await _settle(tester);
    await _shot(tester, '01f-cadastro-pronto');
  }, skip: !_enabled);

  testWidgets('02 início', (tester) async {
    final env = await _makeEnv(tester);
    await tester.pumpWidget(_wrap(env, const HomeShell()));
    await _shot(tester, '02-inicio', height: 1700);
  }, skip: !_enabled);

  // Acessibilidade: celular pequeno (360 dp) com a fonte do sistema em 130%.
  // Qualquer texto estourando o espaço faz o teste falhar.
  testWidgets('50 fonte grande em celular pequeno', (tester) async {
    final env = await _makeEnv(tester);
    tester.view.physicalSize = const Size(360 * 2.0, 1500 * 2.0);
    tester.view.devicePixelRatio = 2.0;
    await tester.pumpWidget(_wrap(env, const HomeShell(), textScale: 1.3));
    await _settle(tester);
    await _shot(tester, '50-fonte-grande-inicio', width: 360, height: 1500);
    for (final t in ['Histórico', 'Correr', 'Evolução', 'Perfil']) {
      await _tab(tester, t);
      await _shot(tester, '50-fonte-grande-${t.toLowerCase().replaceAll('ó', 'o').replaceAll('ç', 'c').replaceAll('ã', 'a')}', width: 360, height: 1500);
    }
    late ActivityBundle b;
    await tester.runAsync(() async {
      final id = env.app.activities.firstWhere((a) => a.source == ActivitySource.gpx && a.distanceM > 10000).id!;
      b = (await env.app.db.getBundle(id))!;
    });
    await tester.pumpWidget(_wrap(env, ActivityDetailScreen(activityId: b.activity.id!), textScale: 1.3));
    await _shot(tester, '50-fonte-grande-detalhe', width: 360, height: 2600);
    final rec = env.rec
      ..state = RecState.running
      ..startTime = DateTime.now().toUtc().subtract(const Duration(hours: 1, minutes: 3))
      ..distance = 12437
      ..moving = 3712;
    rec.points.addAll(b.points.where((p) => p.dist <= 12437));
    await tester.pumpWidget(_wrap(env, const LiveRunScreen(), textScale: 1.3));
    await _shot(tester, '50-fonte-grande-corrida', width: 360, height: 760);
    rec.state = RecState.idle;
  }, skip: !_enabled);

  testWidgets('02b Guará do Início em cada humor', (tester) async {
    // O último sábado: a semana já tem corridas.
    final today = DateTime.now();
    final n = today.subtract(Duration(days: (today.weekday - DateTime.saturday) % 7));
    final day = DateTime(n.year, n.month, n.day, 10);
    final sun = SunTimes.of(n, SkyInfo.defaultLat, SkyInfo.defaultLon);
    final cases = <String, (DateTime, double)>{
      'a-acenando': (day, 200),
      'b-comemorando': (day, 20),
      'c-chamando': (day.add(const Duration(days: 15)), 20),
      'd-dormindo': (DateTime(n.year, n.month, n.day, 23), 20),
      'e-amanhecer': (sun.sunrise.add(const Duration(minutes: 15)), 90),
      'f-entardecer': (sun.sunset.subtract(const Duration(minutes: 30)), 45),
      'g-sem-meta': (sun.sunrise.add(const Duration(hours: 6)), 0),
      'h-comeco': (sun.sunrise.add(const Duration(hours: 3)), 420),
      'i-na-reta': (sun.sunrise.add(const Duration(hours: 9)), 31),
    };
    for (final e in cases.entries) {
      HomeScreen.clock = () => e.value.$1;
      final env = await _makeEnv(tester);
      await tester.runAsync(() => env.app.saveProfile(env.app.profile.copyWith(weeklyGoalKm: e.value.$2)));
      await tester.pumpWidget(_wrap(env, const HomeShell()));
      await _settle(tester);
      await _shot(tester, '02-inicio-${e.key}', height: 844);
    }
    HomeScreen.clock = DateTime.now;
  }, skip: !_enabled);

  testWidgets('04 histórico', (tester) async {
    final env = await _makeEnv(tester, years: true);
    await tester.pumpWidget(_wrap(env, const HomeShell()));
    await _settle(tester);
    await _tab(tester, 'Histórico');
    await _shot(tester, '04-historico', height: 1300);
    await tester.tap(find.text('Mural'));
    await _settle(tester);
    await _shot(tester, '04-historico-mural', height: 1300);
    await tester.tap(find.text('Filtros'));
    await _settle(tester);
    await _shot(tester, '04-historico-filtros', height: 844);
  }, skip: !_enabled);

  testWidgets('05 correr', (tester) async {
    final env = await _makeEnv(tester);
    await tester.pumpWidget(_wrap(env, const HomeShell()));
    await _settle(tester);
    await _tab(tester, 'Correr');
    await _shot(tester, '05-correr', height: 1000);
  }, skip: !_enabled);

  testWidgets('05b céu da tela Correr em cada momento', (tester) async {
    // Dia útil mostra a rua; sábado, o parque.
    DateTime on(int weekday) => DateTime.now().add(Duration(days: (weekday - DateTime.now().weekday) % 7));
    for (final (tag, day) in [('', on(DateTime.wednesday)), ('-parque', on(DateTime.saturday))]) {
    final sun = SunTimes.of(day, SkyInfo.defaultLat, SkyInfo.defaultLon);
    final moments = <String, DateTime>{
      'a-aurora': sun.sunrise.subtract(const Duration(minutes: 30)),
      'b-nascer': sun.sunrise.add(const Duration(minutes: 25)),
      'c-dia': sun.sunrise.add(const Duration(hours: 4)),
      'd-por': sun.sunset.subtract(const Duration(minutes: 35)),
      'e-anoitecer': sun.sunset.add(const Duration(minutes: 25)),
      'f-noite': sun.sunset.add(const Duration(hours: 3)),
    };
    for (final e in moments.entries) {
      RunSetupScreen.clock = () => e.value;
      final env = await _makeEnv(tester);
      await tester.pumpWidget(_wrap(env, const HomeShell()));
      await _settle(tester);
      await _tab(tester, 'Correr');
      await _shot(tester, '05-correr-${e.key}$tag', height: 844);
    }
    }
    RunSetupScreen.clock = DateTime.now;
  }, skip: !_enabled);

  testWidgets('05c céu com o tempo e meta editável', (tester) async {
    final sun = SunTimes.of(DateTime.now(), SkyInfo.defaultLat, SkyInfo.defaultLon);
    RunSetupScreen.clock = () => sun.sunrise.add(const Duration(hours: 4));
    final cases = <String, WeatherNow>{
      'chuva': WeatherNow(kind: WeatherKind.rain, tempC: 18, windKmh: 14, fetchedAt: DateTime.now()),
      'tempestade': WeatherNow(kind: WeatherKind.storm, tempC: 17, windKmh: 30, fetchedAt: DateTime.now()),
      'neblina': WeatherNow(kind: WeatherKind.fog, tempC: 14, windKmh: 3, fetchedAt: DateTime.now()),
      'nublado': WeatherNow(kind: WeatherKind.cloudy, tempC: 21, windKmh: 8, fetchedAt: DateTime.now()),
    };
    for (final e in cases.entries) {
      final env = await _makeEnv(tester);
      env.app.weather = e.value;
      await tester.pumpWidget(_wrap(env, const HomeShell()));
      await _settle(tester);
      await _tab(tester, 'Correr');
      await _shot(tester, '05-correr-clima-${e.key}', height: 900);
      if (e.key == 'chuva') {
        // Engrenagem: painel com treino (meta por distância) e ajustes.
        await tester.tap(find.byKey(const ValueKey('run-settings')));
        await _settle(tester);
        await tester.tap(find.text('Distância'));
        await _settle(tester);
        await _shot(tester, '05-correr-engrenagem-treino', height: 900);
        // Adversário: ritmo-alvo.
        await tester.ensureVisible(find.text('Ritmo-alvo'));
        await _settle(tester);
        await tester.tap(find.text('Ritmo-alvo'));
        await _settle(tester);
        await _shot(tester, '05-correr-engrenagem-adversario', height: 900);
        await tester.tap(find.text('Ajustes da corrida'));
        await _settle(tester);
        await _shot(tester, '05-correr-engrenagem-ajustes', height: 900);
      }
    }
    RunSetupScreen.clock = DateTime.now;
  }, skip: !_enabled);

  testWidgets('05d cada lugar da tela Correr', (tester) async {
    _allowLocation(tester);
    final env = await _makeEnv(tester);
    final today = DateTime.now();
    final sun = SunTimes.of(today, SkyInfo.defaultLat, SkyInfo.defaultLon);
    for (final p in Place.values) {
      await tester.runAsync(() async {
        await env.app.setSport(Place.rides.contains(p) ? Sport.bike : Sport.run);
        await env.app.setPlace(p.image);
      });
      for (final (name, at, kind) in [
        ('a-nascer', sun.sunrise.add(const Duration(minutes: 15)), WeatherKind.clear),
        ('b-dia', sun.sunrise.add(const Duration(hours: 4)), WeatherKind.clear),
        ('c-chuva', sun.sunrise.add(const Duration(hours: 5)), WeatherKind.rain),
        ('d-por-do-sol', sun.sunset.subtract(const Duration(minutes: 25)), WeatherKind.clear),
        ('e-noite', sun.sunset.add(const Duration(hours: 2)), WeatherKind.clear),
      ]) {
        RunSetupScreen.clock = () => at;
        env.app.weather = WeatherNow(kind: kind, tempC: 24, windKmh: 8, fetchedAt: today);
        await tester.pumpWidget(_wrap(env, HomeShell(key: ValueKey('${p.name}-$name'))));
        await _settle(tester);
        await _tab(tester, 'Correr');
        await _shot(tester, '05-lugar-${p.image}-$name');
      }
    }
    RunSetupScreen.clock = DateTime.now;
  }, skip: !_enabled);

  testWidgets('05e escolha da paisagem', (tester) async {
    _allowLocation(tester);
    final env = await _makeEnv(tester);
    final sun = SunTimes.of(DateTime.now(), SkyInfo.defaultLat, SkyInfo.defaultLon);
    for (final (name, at, sport) in [
      ('dia', sun.sunrise.add(const Duration(hours: 4)), Sport.run),
      ('por-do-sol', sun.sunset.subtract(const Duration(minutes: 20)), Sport.run),
      ('pedal', sun.sunrise.add(const Duration(hours: 4)), Sport.bike),
    ]) {
      RunSetupScreen.clock = () => at;
      await tester.runAsync(() => env.app.setSport(sport));
      await tester.pumpWidget(_wrap(env, HomeShell(key: ValueKey(name))));
      await _settle(tester);
      await _tab(tester, 'Correr');
      await tester.tap(find.byKey(const ValueKey('run-settings')));
      await _settle(tester);
      await tester.tap(find.text(sport == Sport.bike ? 'Ajustes do pedal' : 'Ajustes da corrida'));
      await _settle(tester);
      await tester.ensureVisible(find.text('Paisagem'));
      await _settle(tester);
      await _shot(tester, '05-paisagem-$name-ajuste');
      await tester.tap(find.text('Paisagem'));
      await _settle(tester);
      // As miniaturas abrem fora do relógio de teste.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
      await _settle(tester);
      await _shot(tester, '05-paisagem-$name');
      await _shot(tester, '05-paisagem-$name-inteira', height: 1500);
      // Escolhida uma, as folhas se fecham e ela aparece.
      final today = Place.of(sport, at), pick = Place.forSport(sport).lastWhere((p) => p != today);
      await tester.ensureVisible(find.text(pick.title));
      await _settle(tester);
      await tester.tap(find.text(pick.title));
      await _settle(tester);
      expect(env.app.place, pick.image);
      expect(find.text('Uma por dia'), findsNothing);
      await _shot(tester, '05-paisagem-$name-escolhida');
      await tester.runAsync(() => env.app.setPlace(null));
    }
    RunSetupScreen.clock = DateTime.now;
  }, skip: !_enabled);

  testWidgets('06 evolução', (tester) async {
    final env = await _makeEnv(tester, years: true);
    await tester.pumpWidget(_wrap(env, const HomeShell()));
    await _settle(tester);
    await _tab(tester, 'Evolução');
    await _shot(tester, '06-evolucao', height: 1900);
    // Toca na encosta de um ano antigo.
    await tester.tapAt(const Offset(150, 330));
    await _settle(tester);
    await _shot(tester, '06-evolucao-ano', height: 844);
    // Poucos treinos: a serra ainda baixa.
    final novo = await _makeEnv(tester);
    await tester.pumpWidget(_wrap(novo, const HomeShell(key: ValueKey('novo'))));
    await _settle(tester);
    await _tab(tester, 'Evolução');
    await _shot(tester, '06-evolucao-novo', height: 844);
  }, skip: !_enabled);

  testWidgets('07 perfil', (tester) async {
    final env = await _makeEnv(tester);
    await tester.pumpWidget(_wrap(env, const HomeShell()));
    await _settle(tester);
    await _tab(tester, 'Perfil');
    await _shot(tester, '07-perfil', height: 1300);
  }, skip: !_enabled);

  testWidgets('08 detalhe com GPS', (tester) async {
    final env = await _makeEnv(tester);
    final id = env.app.activities.firstWhere((a) => a.distanceM > 10000 && a.source == ActivitySource.gpx).id!;
    await tester.pumpWidget(_wrap(env, ActivityDetailScreen(activityId: id)));
    await _shot(tester, '08-detalhe', height: 2600);
  }, skip: !_enabled);

  testWidgets('09 detalhe NRC (GPS parcial)', (tester) async {
    final env = await _makeEnv(tester);
    final id = env.app.activities.firstWhere((a) => a.source == ActivitySource.tcx).id!;
    await tester.pumpWidget(_wrap(env, ActivityDetailScreen(activityId: id)));
    await _shot(tester, '09-detalhe-nrc', height: 1400);
  }, skip: !_enabled);

  testWidgets('10 corrida em andamento', (tester) async {
    final env = await _makeEnv(tester);
    late ActivityBundle b;
    await tester.runAsync(() async {
      final id = env.app.activities.firstWhere((a) => a.source == ActivitySource.gpx).id!;
      b = (await env.app.db.getBundle(id))!;
    });
    final rec = env.rec
      ..state = RecState.running
      ..startTime = DateTime.now().toUtc().subtract(const Duration(minutes: 23, seconds: 40))
      ..distance = 4237
      ..moving = 1306;
    rec.points.addAll(b.points.where((p) => p.dist <= 4237));
    await tester.pumpWidget(_wrap(env, const LiveRunScreen()));
    await _shot(tester, '10-corrida');
  }, skip: !_enabled);

  testWidgets('10b corrida contra o fantasma', (tester) async {
    final env = await _makeEnv(tester);
    late ActivityBundle b;
    await tester.runAsync(() async {
      final id = env.app.activities.firstWhere((a) => a.source == ActivitySource.gpx && a.distanceM > 6000).id!;
      b = (await env.app.db.getBundle(id))!;
    });
    final ghost = Ghost.fromRun(b.activity, b.points, label: 'Seu treino de 02/12')!;
    final rec = env.rec
      ..config = RunConfig(ghost: ghost)
      ..state = RecState.running
      ..startTime = DateTime.now().toUtc().subtract(const Duration(minutes: 23, seconds: 40))
      ..distance = 4237
      ..moving = ghost.timeAt(4237)! - 14
      ..ghostDelta = -14;
    rec.points.addAll(b.points.where((p) => p.dist <= 4237));
    await tester.pumpWidget(_wrap(env, const LiveRunScreen()));
    await _shot(tester, '10b-corrida-fantasma');
    rec
      ..config = RunConfig(ghost: Ghost.pace(330))
      ..ghostDelta = 9;
    await tester.pumpWidget(_wrap(env, const LiveRunScreen(key: ValueKey('alvo'))));
    await _shot(tester, '10c-corrida-ritmo-alvo');
    rec
      ..config = const RunConfig()
      ..ghostDelta = null
      ..state = RecState.idle;
  }, skip: !_enabled);

  testWidgets('10c corrida com o GPS impedido', (tester) async {
    final env = await _makeEnv(tester);
    Future<void> show(String name, void Function(Stage s) block, int seconds) async {
      late Recorder rec;
      await tester.runAsync(() async {
        final s = Stage(env.app.db);
        rec = s.app();
        await rec.start(const RunConfig(coachStyle: CoachStyle.off));
        await s.pass(420, rec);
        s.gps = false;
        block(s);
        await s.pass(seconds, rec);
      });
      await tester.pumpWidget(_wrap(_Env(env.app, rec), LiveRunScreen(key: ValueKey(name))));
      await _shot(tester, name);
      await tester.runAsync(rec.discard);
    }

    await show('10c-localizacao-desligada', (s) {
      s.located = false;
      s.event('localizacao', 'Localização do celular desligada');
    }, 14);
    await show('10d-economia', (s) => s.saver = 11, 24);
    await tester.pumpWidget(const SizedBox());
  }, skip: !_enabled);

  testWidgets('32 retrospectiva', (tester) async {
    final env = await _makeEnv(tester, years: true);
    // Um ano cheio (2021) e, para a maquete da mais longa, o atual.
    await tester.pumpWidget(_wrap(env, YearReviewScreen(key: const ValueKey('atual'), year: DateTime.now().year)));
    await _settle(tester);
    for (var i = 0; i < 5; i++) {
      await tester.tapAt(const Offset(330, 420));
      await _settle(tester);
    }
    await _shot(tester, '32-retrospectiva-atual-6');
    await tester.pumpWidget(_wrap(env, const YearReviewScreen(year: 2021)));
    await _settle(tester);
    for (var i = 0; i < 9; i++) {
      await _shot(tester, '32-retrospectiva-${(i + 1).toString().padLeft(2, '0')}');
      await tester.tapAt(const Offset(330, 420));
      await _settle(tester);
      if (find.byType(YearReviewScreen).evaluate().isEmpty) break;
    }
  }, skip: !_enabled);

  testWidgets('03 corrida salva', (tester) async {
    final env = await _makeEnv(tester);
    final id = env.app.activities.first.id!;
    await tester.pumpWidget(_wrap(env, ActivityDetailScreen(activityId: id, justFinished: true)));
    await _shot(tester, '03-corrida-salva', height: 1200);
  }, skip: !_enabled);

  testWidgets('20 etapa 2', (tester) async {
    final env = await _makeEnv(tester, years: true);
    await tester.runAsync(() async {
      await env.app.saveProfile(env.app.profile.copyWith(monthlyGoalKm: 80, yearlyGoalKm: 1000));
      await env.app.startPlan('rumo10k', DateTime.now().subtract(const Duration(days: 9)));
      await env.app.afterChange();
    });
    final shots = <String, (Widget, double)>{
      '20-recordes': (const RecordsScreen(), 1750),
      '21-conquistas': (const AchievementsScreen(), 1650),
      '22-planos': (const PlansScreen(), 1300),
      '23-plano-detalhe': (PlanDetailScreen(plan: TrainingPlan.byId('rumo10k')!), 1700),
      '23-plano-novo': (PlanDetailScreen(plan: TrainingPlan.byId('primeiros5k')!), 844),
      '24-lembretes': (const RemindersScreen(), 1000),
      '35-editar-perfil': (const ProfileEditScreen(), 1100),
    };
    for (final e in shots.entries) {
      await tester.pumpWidget(_wrap(env, e.value.$1));
      await _settle(tester);
      await _shot(tester, e.key, height: e.value.$2);
    }
    // Uma medalha de perto.
    await tester.pumpWidget(_wrap(env, const AchievementsScreen()));
    await _settle(tester);
    await tester.tap(find.text('10 corridas').first);
    await _settle(tester);
    await _shot(tester, '21-medalha', height: 844);
    Navigator.of(tester.element(find.byType(AchievementsScreen, skipOffstage: false))).pop();
    await _settle(tester);
    await tester.pumpWidget(_wrap(env, const HomeShell(key: ValueKey('plano'))));
    await _settle(tester);
    await _shot(tester, '25-inicio-com-plano', height: 1300);
    await _tab(tester, 'Evolução');
    await _shot(tester, '26-evolucao-metas', height: 1300);
    await _tab(tester, 'Histórico');
    await tester.tap(find.text('Calendário'));
    await _settle(tester);
    await _shot(tester, '27-calendario', height: 1100);
    await _tab(tester, 'Perfil');
    await _shot(tester, '28-perfil', height: 2200);
  }, skip: !_enabled);

  testWidgets('34 backup', (tester) async {
    final env = await _makeEnv(tester);
    await tester.pumpWidget(_wrap(env, const CloudBackupScreen()));
    await _shot(tester, '34-backup-fora', height: 844);
    env.app
      ..pcloud = _FakeCloud()
      ..pcloudEmail = 'corredor@exemplo.com'
      ..lastCloudBackup = DateTime.now().subtract(const Duration(hours: 2))
      ..lastCloudSize = 31000000;
    await tester.pumpWidget(_wrap(env, const CloudBackupScreen(key: ValueKey('on'))));
    await _shot(tester, '34-backup', height: 1300);
    env.app.cloudBusy = true;
    await tester.pumpWidget(_wrap(env, const CloudBackupScreen(key: ValueKey('envio'))));
    await _shot(tester, '34-backup-enviando', height: 844);
    env.app.cloudBusy = false;
  }, skip: !_enabled);

  testWidgets('33 tela apagada', (tester) async {
    final env = await _makeEnv(tester);
    Future<void> show(String name, DarkTest? t, PhoneStatus phone, {double height = 1240, double width = 390}) async {
      await tester.runAsync(() => env.app.db.setKv(DarkController.key, t == null ? '' : jsonEncode(t.toJson())));
      await tester.pumpWidget(_wrap(env, DarkScreen(key: ValueKey(name), status: phone)));
      // Ler o arquivo do teste em andamento são vários passos de disco.
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }
      await _shot(tester, '33-$name', height: height, width: width);
    }

    DarkTest ended(DarkResult r) {
      final from = DateTime(2026, 12, 28, 6, 12);
      return DarkTest(session: 'teste-1', path: '/nada', from: from, to: from.add(DarkTest.length), result: r);
    }

    await show('a-antes', null, const PhoneStatus(always: false, unrestricted: false, duraSpeed: true));
    // Em andamento há 4 min: o GPS demorou 20 s e falhou um pouco no meio.
    final from = DateTime.now().subtract(const Duration(seconds: 252));
    final file = File('${Directory.systemTemp.createTempSync('teste').path}/teste-2.log');
    String at(int i) => '${from.add(Duration(seconds: i)).millisecondsSinceEpoch}';
    file.writeAsStringSync([
      for (var i = 0; i <= 251; i++)
        if (i > 20 && !(i > 130 && i < 147 && i.isEven)) 'F,${at(i)},${at(i)},-22.8,-45.2,4.0,,,3.0,,,gps,0\n',
    ].join());
    await show('b-durante', DarkTest(session: 'teste-2', path: file.path, from: from, to: from.add(DarkTest.length)), const PhoneStatus());
    // Dentro de casa: só o Wi-Fi responde.
    file.writeAsStringSync([
      for (var i = 10; i <= 251; i++) ...[
        if (i % 5 == 0) 'F,${at(i)},${at(i)},-22.8,-45.2,22.0,,,,,,reserva,0\n',
        if (i % 10 == 0) 'B,${at(i)},0,9000,1,7,0,80,0,1,1,1,19,10,0,0,0,0\n',
      ],
    ].join());
    await show('b-durante-casa', DarkTest(session: 'teste-3', path: file.path, from: from, to: from.add(DarkTest.length)), const PhoneStatus());
    final full = [0.2, 0.9, for (var i = 0; i < 58; i++) i == 31 ? 0.7 : 1.0];
    await show(
      'c-passou',
      ended(DarkResult(verdict: DarkVerdict.perfect, sat: 588, expected: 600, satSlices: full, slices: full, everyMs: 1000, used: 17, seen: 34, full: true)),
      const PhoneStatus(),
    );
    final cut = [for (var i = 0; i < 60; i++) i >= 24 && i < 30 ? 0.0 : i == 30 ? 0.4 : 1.0];
    await show(
      'd-voltou',
      ended(DarkResult(
        verdict: DarkVerdict.revived,
        sat: 531,
        expected: 600,
        restarts: 1,
        downSec: 66,
        satSlices: cut,
        slices: cut,
        everyMs: 1000,
        used: 15,
        seen: 31,
        full: true,
      )),
      const PhoneStatus(always: false, duraSpeed: true, saver: true, saverCuts: true),
    );
    // O teste de 28/12, na tela do celular dele, nas três causas possíveis.
    final bars = [0.0, 1.0, for (var i = 2; i < 60; i++) const {2, 5, 13, 21, 29, 37, 44, 52}.contains(i) ? 0.1 : 0.2];
    await show(
      'e-casa',
      ended(DarkResult(
        verdict: DarkVerdict.weak,
        sat: 11,
        other: 108,
        expected: 600,
        satSlices: [for (final (i, b) in bars.indexed) i == 1 ? b : 0.0],
        slices: bars,
        everyMs: 1000,
        used: 2,
        seen: 9,
        longestSec: 580,
      )),
      const PhoneStatus(),
      width: 360,
    );
    await show(
      'f-lento',
      ended(DarkResult(verdict: DarkVerdict.slow, sat: 119, expected: 600, satSlices: bars, slices: bars, everyMs: 5300, used: 14, seen: 31, full: true, force: 3)),
      const PhoneStatus(),
      width: 360,
    );
    await show(
      'g-cortado',
      ended(DarkResult(
        verdict: DarkVerdict.gpsCut,
        sat: 11,
        other: 108,
        expected: 600,
        satSlices: [for (final (i, b) in bars.indexed) i == 1 ? b : 0.0],
        slices: bars,
        everyMs: 1000,
        used: 12,
        seen: 28,
        offSec: 580,
        saver: true,
      )),
      const PhoneStatus(saver: true, saverCuts: true),
      width: 360,
    );
    final lit = [for (var i = 0; i < 60; i++) i >= 3 && i < 6 ? 0.0 : i == 6 ? 0.5 : 1.0];
    await show(
      'h-bolso',
      ended(DarkResult(verdict: DarkVerdict.perfect, sat: 565, expected: 600, satSlices: lit, slices: lit, everyMs: 1000, used: 16, seen: 33, full: true, pocket: true, saver: true)),
      const PhoneStatus(saver: true, saverCuts: true),
      width: 360,
    );
    // Rolada, com o título na barra do alto (era aqui que ele saía cortado).
    await _shot(tester, '33-i-titulo', width: 360, height: 700);
    await tester.drag(find.byType(ListView).first, const Offset(0, -160));
    await _shot(tester, '33-i-titulo', width: 360, height: 700);
    await tester.pumpWidget(const SizedBox());
  }, skip: !_enabled);

  testWidgets('29 todas as medalhas', (tester) async {
    final env = await _makeEnv(tester);
    final all = [
      for (final b in computeAchievements(const [], const {}))
        Achievement(
          id: b.id,
          group: b.group,
          title: b.title,
          description: b.description,
          icon: b.icon,
          color: b.color,
          tier: b.tier,
          unlockedAt: DateTime.utc(2026),
        ),
    ];
    final locked = computeAchievements(const [], const {}).take(4).toList();
    await tester.pumpWidget(_wrap(
      env,
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          child: Wrap(
            spacing: 4,
            runSpacing: 6,
            children: [
              for (final b in [...all, ...locked])
                SizedBox(
                  width: 90,
                  child: Column(children: [
                    BadgeMedal(badge: b, size: 80),
                    Text(b.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
                  ]),
                ),
            ],
          ),
        ),
      ),
    ));
    await _shot(tester, '29-medalhas', height: 1650);
  }, skip: !_enabled);

  testWidgets('51 telas com fonte grande', (tester) async {
    final env = await _makeEnv(tester, years: true);
    await tester.runAsync(() async {
      await env.app.saveProfile(env.app.profile.copyWith(monthlyGoalKm: 80, yearlyGoalKm: 1000));
      await env.app.startPlan('rumo10k', DateTime.now().subtract(const Duration(days: 9)));
      await env.app.afterChange();
    });
    env.app
      ..pcloud = _FakeCloud()
      ..pcloudEmail = 'corredor@exemplo.com'
      ..lastCloudBackup = DateTime.now().subtract(const Duration(hours: 2))
      ..lastCloudSize = 31000000;
    final a = env.app.activities.first;
    final shots = <String, (Widget, double)>{
      'recordes': (const RecordsScreen(), 1300),
      'medalhas': (const AchievementsScreen(), 1300),
      'planos': (const PlansScreen(), 1300),
      'plano': (PlanDetailScreen(plan: TrainingPlan.byId('rumo10k')!), 1300),
      'lembretes': (const RemindersScreen(), 1100),
      'backup': (const CloudBackupScreen(), 1100),
      'editar': (const ProfileEditScreen(), 1100),
      'compartilhar': (ShareRunScreen(activity: a), 760),
      'cadastro': (const OnboardingScreen(), 760),
      'retrospectiva': (const YearReviewScreen(year: 2021), 760),
      'abertura': (
        IntroOverlay(
          onDone: () {},
          spot: Trail.flowers,
          message: const IntroMessage(
            title: 'Bom dia, Júlio!',
            text: 'Você está a 8,3 km da meta da semana e a 41 km de fechar o seu melhor mês do ano. Hoje pode ser o dia.',
            tip: 'A maior parte dos treinos deve ser leve, conversando sem perder o fôlego.',
            tipIsAdvice: true,
            pose: GuaraPoseHint.run,
            entrance: IntroEntrance.runIn,
          ),
        ),
        760
      ),
    };
    for (final e in shots.entries) {
      await tester.pumpWidget(_wrap(env, KeyedSubtree(key: ValueKey(e.key), child: e.value.$1), textScale: 1.3));
      await _settle(tester);
      await _shot(tester, '51-${e.key}', width: 360, height: e.value.$2);
    }
  }, skip: !_enabled);

  // Celular compacto HD (360 x 760 pontos), com barra de status alta e os três
  // botões do Android, que ficam por cima do app. As cores das barras saem no log,
  // para conferir o contraste.
  testWidgets('70 celular compacto', (tester) async {
    final env = await _makeEnv(tester, years: true);
    _allowLocation(tester);
    addTearDown(tester.view.reset);
    tester.view
      ..padding = const FakeViewPadding(top: 60, bottom: 96)
      ..viewPadding = const FakeViewPadding(top: 60, bottom: 96);
    Future<void> shot(String name) async {
      await _shot(tester, '70-$name', width: 360, height: 760);
      final s = SystemChrome.latestStyle;
      // ignore: avoid_print
      print('BARRAS 70-$name ${s?.statusBarIconBrightness?.name} ${s?.systemNavigationBarColor?.toARGB32().toRadixString(16)} ${s?.systemNavigationBarIconBrightness?.name}');
    }

    Future<void> open(String name, Widget screen) async {
      await tester.pumpWidget(_wrap(env, KeyedSubtree(key: ValueKey(name), child: screen)));
      await _settle(tester);
    }

    await open('abas', const HomeShell());
    await shot('a-inicio');
    for (final (t, n) in const [('Histórico', 'b-historico'), ('Evolução', 'd-evolucao'), ('Perfil', 'e-perfil'), ('Correr', 'c-correr')]) {
      await _tab(tester, t);
      await shot(n);
    }
    await tester.tap(find.byKey(const ValueKey('run-settings')));
    await _settle(tester);
    await shot('c-correr-ajustes');
    await tester.tap(find.text('Pronto'));
    await _settle(tester);

    late ActivityBundle b;
    await tester.runAsync(() async {
      final id = env.app.activities.firstWhere((a) => a.source == ActivitySource.gpx && a.distanceM > 10000).id!;
      b = (await env.app.db.getBundle(id))!;
    });
    final ghost = Ghost.fromRun(b.activity, b.points, label: 'Seu treino de 02/12')!;
    final rec = env.rec
      ..config = RunConfig(goalType: GoalType.distance, goalValue: 10000, ghost: ghost)
      ..state = RecState.running
      ..startTime = DateTime.now().toUtc().subtract(const Duration(minutes: 46, seconds: 12))
      ..distance = 8437
      ..moving = ghost.timeAt(8437)! + 21
      ..ghostDelta = 21;
    rec.points.addAll(b.points.where((p) => p.dist <= 8437));
    await open('viva', const LiveRunScreen());
    await shot('f-ao-vivo');
    rec
      ..config = const RunConfig()
      ..ghostDelta = null
      ..state = RecState.idle;

    await open('detalhe', ActivityDetailScreen(activityId: b.activity.id!));
    await shot('g-detalhe');
    await open('recordes', const RecordsScreen());
    await shot('h-recordes');
    await open('medalhas', const AchievementsScreen());
    await shot('i-medalhas');
    await open('compartilhar', ShareRunScreen(activity: b.activity, highlight: 'Novo recorde: 10 km'));
    await shot('j-compartilhar');
    await tester.tap(find.text('Stories'));
    await _settle(tester);
    await shot('j-compartilhar-stories');
    await open('ano', const YearReviewScreen(year: 2021));
    await shot('k-retrospectiva');
    await open('cadastro', const OnboardingScreen());
    await shot('l-cadastro');
    await open(
      'abertura',
      IntroOverlay(
        onDone: () {},
        spot: Trail.palms,
        message: const IntroMessage(
          title: 'Bom dia, Júlio!',
          text: 'Faltam 8,3 km para a meta da semana. Você consegue!',
          tip: 'Aqueça de 5 a 10 minutos antes de acelerar.',
          tipIsAdvice: true,
          pose: GuaraPoseHint.wave,
          entrance: IntroEntrance.drop,
        ),
      ),
    );
    await shot('m-abertura');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }, skip: !_enabled);

  // Janelas, menus e avisos do sistema, no mesmo celular compacto.
  testWidgets('71 janelas e menus', (tester) async {
    final env = await _makeEnv(tester, years: true);
    addTearDown(tester.view.reset);
    tester.view
      ..padding = const FakeViewPadding(top: 60, bottom: 96)
      ..viewPadding = const FakeViewPadding(top: 60, bottom: 96);
    Future<void> shot(String name) => _shot(tester, '71-$name', width: 360, height: 760);
    Future<void> open(String name, Widget screen) async {
      await tester.pumpWidget(_wrap(env, KeyedSubtree(key: ValueKey(name), child: screen)));
      await _settle(tester);
    }

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f.first);
      await _settle(tester);
      await tester.tap(f.first);
      await _settle(tester);
    }

    tester.view.physicalSize = const Size(720, 1520);
    tester.view.devicePixelRatio = 2;
    await open('detalhe', ActivityDetailScreen(activityId: env.app.activities.first.id!));
    await tap(find.byTooltip('Mais opções'));
    await shot('a-menu');
    await tap(find.text('Excluir corrida'));
    await shot('b-excluir');
    await tap(find.text('Cancelar'));
    await tap(find.text('Tipo de treino'));
    await shot('c-opcoes');
    await tap(find.text('Corrida livre').last);
    await tap(find.text('Observações'));
    await tester.enterText(find.byType(TextField), 'Calor forte, mas o ritmo encaixou no fim.');
    await shot('d-observacoes');
    await tap(find.text('Salvar'));
    await shot('e-aviso');
    await tester.pump(const Duration(seconds: 6));

    await open('perfil', const ProfileEditScreen());
    await shot('f-editar');
    await tap(find.text('10/05/1990'));
    await shot('g-data');
    await tap(find.text('Pronto'));

    await tester.runAsync(() => env.app.setReminders(env.app.reminders.copyWith(reminder: true)));
    await open('lembretes', const RemindersScreen());
    await shot('h-lembretes');
    await tap(find.text('Mudar'));
    await shot('i-hora');
    await tap(find.text('Pronto'));

    await open('abas', const HomeShell());
    await tap(find.byIcon(Icons.edit_rounded));
    await shot('j-metas');
    await tester.tapAt(const Offset(180, 40));
    await _settle(tester);
    await _tab(tester, 'Correr');
    await tap(find.byKey(const ValueKey('run-settings')));
    await tap(find.text('Distância'));
    await shot('k-meta-km');
    await tap(find.text('Toque para digitar'));
    await shot('l-digitar');
    await tester.enterText(find.byType(TextField), '0');
    await tap(find.text('Definir'));
    await shot('m-erro');
    await tester.pumpWidget(const SizedBox());

    env.app
      ..pcloud = _FakeCloud()
      ..pcloudEmail = 'corredor@exemplo.com'
      ..lastCloudBackup = DateTime.now().subtract(const Duration(hours: 2))
      ..lastCloudSize = 31000000;
    await open('backup', const CloudBackupScreen());
    await tap(find.byTooltip('Opções desta cópia').at(1));
    await shot('n-copia');
    await tester.pumpWidget(const SizedBox());

    // Gravando, com o app em outra aba.
    env.rec
      ..state = RecState.running
      ..startTime = DateTime.now().toUtc().subtract(const Duration(minutes: 21))
      ..distance = 3240
      ..moving = 1180;
    await open('gravando', const HomeShell());
    await _tab(tester, 'Histórico');
    await shot('o-gravando');
    await _tab(tester, 'Correr');
    await shot('p-gravando-correr');
    env.rec.state = RecState.idle;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }, skip: !_enabled);

  // O que só aparece no meio do uso: treino pausado e travado, busca, ranking, dia
  // escolhido no calendário, escolha do fantasma e diagnóstico.
  testWidgets('73 estados do meio do caminho', (tester) async {
    final env = await _makeEnv(tester, years: true);
    addTearDown(tester.view.reset);
    tester.view
      ..physicalSize = const Size(720, 1520)
      ..devicePixelRatio = 2
      ..padding = const FakeViewPadding(top: 60, bottom: 96)
      ..viewPadding = const FakeViewPadding(top: 60, bottom: 96);
    Future<void> shot(String name) => _shot(tester, '73-$name', width: 360, height: 760);
    Future<void> tap(Finder f) async {
      if (f.hitTestable().evaluate().isEmpty) await tester.ensureVisible(f.first);
      await _settle(tester);
      await tester.tap(f.first);
      await _settle(tester);
    }

    env.rec
      ..state = RecState.paused
      ..startTime = DateTime.now().toUtc().subtract(const Duration(minutes: 23))
      ..distance = 4237
      ..moving = 1306;
    await tester.pumpWidget(_wrap(env, const LiveRunScreen(key: ValueKey('pausa'))));
    await shot('a-pausado');
    env.rec.state = RecState.running;
    await tester.pumpWidget(_wrap(env, const LiveRunScreen(key: ValueKey('trava'))));
    await _settle(tester);
    await tap(find.text('Bloquear'));
    await shot('b-travado');
    env.rec.state = RecState.idle;

    await tester.pumpWidget(_wrap(env, const HomeShell()));
    await _tab(tester, 'Histórico');
    await tap(find.text('Mais recentes'));
    await shot('c-ordem');
    await tap(find.text('Mais longas'));
    await shot('d-ranking');
    await tap(find.byTooltip('Buscar'));
    await tester.enterText(find.byType(TextField), 'dez');
    await shot('e-busca');
    await tap(find.byTooltip('Fechar busca'));
    // Um dia com treino neste mês (nos primeiros dias do mês pode não haver).
    final now = DateTime.now();
    final day = env.app.activities.map((a) => a.start.toLocal()).where((d) => d.year == now.year && d.month == now.month).firstOrNull;
    if (day != null) {
      await tap(find.text('Calendário'));
      await tap(find.text('${day.day}'));
      // O que foi feito no dia tocado sai de trás da barra.
      expect(find.text('Dia ${day.day} de ${Fmt.month(day)}').hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(find.byType(RunRow).last).dy, lessThan(760 - 48 - 66));
      await shot('f-dia');
    }

    await _tab(tester, 'Correr');
    await tap(find.byKey(const ValueKey('run-settings')));
    await tap(find.text('Fantasma'));
    await shot('g-fantasma');
    await tester.pumpWidget(const SizedBox());

    await tester.runAsync(() => env.app.db.setKv('rec_diag', jsonEncode((env.rec.diag..reset()).toJson())));
    await tester.pumpWidget(_wrap(env, const HomeShell(key: ValueKey('perfil'))));
    await _tab(tester, 'Perfil');
    await tap(find.text('Diagnóstico da gravação'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await shot('h-diagnostico');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }, skip: !_enabled);

  // O vidro pega a cor da hora: a leitura tem de ser boa em todas.
  testWidgets('72 vidro em cada hora', (tester) async {
    final env = await _makeEnv(tester, years: true);
    addTearDown(() => fakeSkyTime = null);
    final day = DateTime.now(), sun = SunTimes.of(day, SkyInfo.defaultLat, SkyInfo.defaultLon);
    final hours = {
      'a-nascer': sun.sunrise.add(const Duration(minutes: 10)),
      'b-por-do-sol': sun.sunset.subtract(const Duration(minutes: 12)),
      'c-noite': DateTime(day.year, day.month, day.day, 23),
      'd-chuva': sun.sunrise.add(const Duration(hours: 5)),
    };
    for (final h in hours.entries) {
      fakeSkyTime = h.value;
      env.app.weather = h.key == 'd-chuva' ? WeatherNow(kind: WeatherKind.rain, tempC: 21, windKmh: 12, fetchedAt: DateTime.now()) : null;
      await tester.pumpWidget(_wrap(env, KeyedSubtree(key: ValueKey(h.key), child: const HomeShell())));
      await _settle(tester);
      for (final (t, n) in const [('Histórico', 'historico'), ('Evolução', 'evolucao'), ('Perfil', 'perfil')]) {
        await _tab(tester, t);
        await _shot(tester, '72-${h.key}-$n', width: 360, height: 760);
      }
      await tester.pumpWidget(_wrap(env, KeyedSubtree(key: ValueKey('l${h.key}'), child: const RemindersScreen())));
      await _settle(tester);
      await _shot(tester, '72-${h.key}-lembretes', width: 360, height: 760);
    }
    await tester.pumpWidget(const SizedBox());
  }, skip: !_enabled);

  // A folha a caminho do alto: nada do que está escrito na cena pode ficar por baixo
  // do texto dela, e a leitura continua boa sobre o lago.
  testWidgets('74 folha rolada', (tester) async {
    final env = await _makeEnv(tester, years: true);
    addTearDown(tester.view.reset);
    tester.view
      ..physicalSize = const Size(720, 1520)
      ..devicePixelRatio = 2
      ..padding = const FakeViewPadding(top: 60, bottom: 96)
      ..viewPadding = const FakeViewPadding(top: 60, bottom: 96);
    Future<void> at(Type screen, double y, String name) async {
      final list = tester.state<ScrollableState>(find.descendant(of: find.byType(screen), matching: find.byType(Scrollable)).first).position;
      list.jumpTo(math.min(y, list.maxScrollExtent));
      await _shot(tester, '74-$name', width: 360, height: 760);
    }

    await tester.pumpWidget(_wrap(env, const HomeShell()));
    await _settle(tester);
    await at(HomeScreen, 230, 'a-inicio-meio');
    await at(HomeScreen, 700, 'b-inicio-fim');
    await _tab(tester, 'Evolução');
    await at(EvolutionScreen, 260, 'c-evolucao-meio');
    await at(EvolutionScreen, 900, 'd-evolucao-fim');
    await _tab(tester, 'Perfil');
    await at(ProfileScreen, 260, 'e-perfil-meio');
    await at(ProfileScreen, 1000, 'f-perfil-fim');
    await tester.pumpWidget(_wrap(env, const RecordsScreen(key: ValueKey('recordes'))));
    await _settle(tester);
    await at(RecordsScreen, 170, 'g-recordes-meio');
    await at(RecordsScreen, 900, 'h-recordes-fim');
    env.app
      ..pcloud = _FakeCloud()
      ..pcloudEmail = 'corredor@exemplo.com'
      ..lastCloudBackup = DateTime.now().subtract(const Duration(hours: 2))
      ..lastCloudSize = 31000000;
    await tester.pumpWidget(_wrap(env, const CloudBackupScreen(key: ValueKey('backup'))));
    await _settle(tester);
    await at(CloudBackupScreen, 120, 'i-backup-meio');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }, skip: !_enabled);

  // A escolha do vidro no Perfil, e a troca com a tela aberta.
  testWidgets('75 troca do vidro', (tester) async {
    final env = await _makeEnv(tester, years: true);
    addTearDown(tester.view.reset);
    addTearDown(() => _look(_finish, _accent));
    tester.view
      ..physicalSize = const Size(720, 1520)
      ..devicePixelRatio = 2
      ..padding = const FakeViewPadding(top: 60, bottom: 96)
      ..viewPadding = const FakeViewPadding(top: 60, bottom: 96);
    Future<void> shot(String name) => _shot(tester, '75-$name', width: 360, height: 760);
    Future<void> tap(Finder f) async {
      if (f.hitTestable().evaluate().isEmpty) await tester.ensureVisible(f.first);
      await _settle(tester);
      await tester.runAsync(() async => tester.tap(f.first));
      await _settle(tester);
    }

    env.app.finish = GlassFinish.clear;
    await tester.pumpWidget(ListenableBuilder(listenable: env.app, builder: (_, __) => _wrap(env, const HomeShell())));
    await _settle(tester);
    await _tab(tester, 'Perfil');
    await tap(find.text('Vidro das telas'));
    await shot('a-escolha');
    await tap(find.text('Fosco').last);
    expect(env.app.finish, GlassFinish.frosted);
    await shot('b-fosco');
    await tester.tapAt(const Offset(180, 60));
    await _settle(tester);
    await _tab(tester, 'Início');
    await shot('c-inicio-fosco');
    await _tab(tester, 'Perfil');
    await tap(find.text('Vidro das telas'));
    await tap(find.text('Translúcido').last);
    expect(env.app.finish, GlassFinish.clear);
    await tester.tapAt(const Offset(180, 60));
    await _settle(tester);
    await _tab(tester, 'Início');
    await shot('d-inicio-translucido');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }, skip: !_enabled);

  // A chave do verde-limão no Perfil: a cor se espalha a partir do dedo, e volta.
  testWidgets('77 troca do verde', (tester) async {
    final env = await _makeEnv(tester, years: true);
    addTearDown(tester.view.reset);
    tester.view
      ..physicalSize = const Size(720, 1520)
      ..devicePixelRatio = 2
      ..padding = const FakeViewPadding(top: 60, bottom: 96)
      ..viewPadding = const FakeViewPadding(top: 60, bottom: 96);
    Future<void> shot(String name) => _shot(tester, '77-$name', width: 360, height: 760);
    Future<void> frame(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('prints/77-$name.png'));

    env.app.accent = Accent.mint;
    await tester.pumpWidget(ListenableBuilder(listenable: env.app, builder: (_, __) => _wrap(env, const HomeShell(), still: false, change: true)));
    await _settle(tester);
    await _tab(tester, 'Perfil');
    await tester.runAsync(() => Scrollable.ensureVisible(tester.element(find.text('Verde-limão')), alignment: 0.42));
    await _settle(tester);
    await shot('a-menta');
    await tester.runAsync(() async => tester.tap(find.text('Verde-limão')));
    expect(env.app.accent, Accent.lime);
    await tester.pump();
    for (final (i, ms) in const [90, 120, 130, 160].indexed) {
      await tester.pump(Duration(milliseconds: ms));
      await frame('b-onda-${i + 1}');
    }
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);
    await shot('c-limao');
    await _tab(tester, 'Evolução');
    await shot('d-evolucao');
    await _tab(tester, 'Início');
    await shot('e-inicio');
    await _tab(tester, 'Perfil');
    await tester.runAsync(() => Scrollable.ensureVisible(tester.element(find.text('Verde-limão')), alignment: 0.42));
    await _settle(tester);
    await tester.runAsync(() async => tester.tap(find.text('Verde-limão')));
    expect(env.app.accent, Accent.mint);
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);
    await shot('f-de-volta');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }, skip: !_enabled);

  // A luz que passa pelo vidro translúcido quando uma tela aparece.
  testWidgets('76 luz que entra', (tester) async {
    final env = await _makeEnv(tester, years: true);
    addTearDown(tester.view.reset);
    tester.view
      ..physicalSize = const Size(720, 1520)
      ..devicePixelRatio = 2
      ..padding = const FakeViewPadding(top: 60, bottom: 96)
      ..viewPadding = const FakeViewPadding(top: 60, bottom: 96);
    await tester.pumpWidget(_wrap(env, const HomeShell(), still: false));
    await _settle(tester);
    await _tab(tester, 'Histórico');
    await _tab(tester, 'Início');
    await tester.tap(find.byKey(const ValueKey('nav-1')));
    await tester.pump();
    for (final (i, ms) in const [60, 120, 200, 320, 700].indexed) {
      await tester.pump(Duration(milliseconds: ms));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('prints/76-luz-${i + 1}.png'));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }, skip: !_enabled);

  testWidgets('60 quadros em movimento', (tester) async {
    final env = await _makeEnv(tester, years: true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    Future<void> run(int ms) async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.runAsync(() => Scenery.instance.settle());
      for (var t = 0; t < ms; t += 20) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      await tester.runAsync(Backdrop.refresh);
      await tester.pump();
    }

    Future<void> frame(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('prints/60-$name.png'));
    Future<void> open(String key, Widget w) => tester.pumpWidget(_wrap(env, KeyedSubtree(key: ValueKey(key), child: w), still: false));

    IntroOverlay intro(IntroEntrance e) => IntroOverlay(
          onDone: () {},
          spot: switch (e) { IntroEntrance.drop => Trail.ipe, IntroEntrance.pop => Trail.bridge, _ => Trail.lookout },
          message: IntroMessage(title: 'Bom dia, Júlio!', text: 'Faltam 8,3 km para a meta da semana. Você consegue!', tip: 'Aqueça de 5 a 10 minutos antes de acelerar.', tipIsAdvice: true, pose: GuaraPoseHint.wave, entrance: e),
        );
    await open('drop', intro(IntroEntrance.drop));
    await run(1100);
    await frame('abertura-paraquedas');
    await run(960);
    await frame('abertura-pouso');
    await open('pop', intro(IntroEntrance.pop));
    await run(900);
    await frame('abertura-horizonte');
    await open('peek', intro(IntroEntrance.peek));
    await run(1500);
    await frame('abertura-espiando');

    // O Início correndo pela trilha até a chegada.
    final today = DateTime.now();
    final sat = today.subtract(Duration(days: (today.weekday - DateTime.saturday) % 7));
    HomeScreen.clock = () => DateTime(sat.year, sat.month, sat.day, 15);
    await tester.runAsync(() => env.app.saveProfile(env.app.profile.copyWith(weeklyGoalKm: 20)));
    await open('home', const HomeShell());
    for (final (i, ms) in const [500, 500, 500, 600, 700, 700, 400].indexed) {
      await run(ms);
      await frame('inicio-correndo-${i + 1}');
    }
    HomeScreen.clock = DateTime.now;

    await open('on', const OnboardingScreen());
    await run(600);
    await tester.tap(find.text('Vamos começar'));
    await run(620);
    await frame('cadastro-correndo');
    await run(1400);

    await open('rec', const RecordsScreen());
    await run(720);
    await frame('recordes-virando');

    await open('med', const AchievementsScreen());
    await run(1400);
    final rail = find.descendant(of: find.byType(MedalRail).first, matching: find.byType(ListView));
    await tester.fling(rail, const Offset(-200, 0), 1500);
    await run(160);
    await frame('medalhas-balancando');
    await run(2500);
    await tester.tap(find.text('Dez mil').first);
    await run(2000);
    await tester.drag(find.byType(MedalCoin), const Offset(64, 0));
    await run(20);
    await frame('medalha-girando');
    await run(600);
    await tester.tap(find.byType(MedalCoin));
    await run(1600);
    await frame('medalha-costas');
    Navigator.of(tester.element(find.byType(AchievementsScreen, skipOffstage: false))).pop();
    await run(500);

    await open('ano', const YearReviewScreen(year: 2021));
    await run(1500);
    await tester.tapAt(const Offset(330, 420));
    await run(600);
    await frame('ano-passando');

    await open('evo', const EvolutionScreen());
    await run(620);
    await frame('serra-subindo');

    await open('det', ActivityDetailScreen(activityId: env.app.activities.first.id!));
    await run(700);
    await frame('maquete-subindo');
    await run(3900);
    await frame('maquete-replay');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
  }, skip: !_enabled);

  testWidgets('30 compartilhar e anos', (tester) async {
    final env = await _makeEnv(tester, years: true);
    final a = env.app.activities.firstWhere((x) => x.previewPoints.length > 5);
    for (final st in ShareStyle.values) {
      await tester.pumpWidget(_wrap(env, ShareRunScreen(activity: a, highlight: 'Novo recorde: 5 km')));
      await _settle(tester);
      if (st != ShareStyle.night) {
        await tester.tap(find.text(st.label));
        await _settle(tester);
      }
      await _shot(tester, '30-compartilhar-${st.name}', height: 844);
      await tester.tap(find.text('Stories'));
      await _settle(tester);
      await _shot(tester, '30-compartilhar-${st.name}-stories', height: 844);
      await tester.tap(find.text('Post'));
      await _settle(tester);
    }
    await tester.pumpWidget(_wrap(env, const HomeShell()));
    await _settle(tester);
    await _tab(tester, 'Evolução');
    await tester.ensureVisible(find.text('Tudo'));
    await _settle(tester);
    await tester.tap(find.text('Tudo'));
    await _settle(tester);
    await _shot(tester, '31-evolucao-tudo', height: 1500);
  }, skip: !_enabled);

  testWidgets('12 início vazio', (tester) async {
    final env = await _makeEnv(tester, withData: false);
    await tester.pumpWidget(_wrap(env, const HomeShell()));
    await _shot(tester, '12-inicio-vazio');
  }, skip: !_enabled);

  testWidgets('13 abertura', (tester) async {
    final env = await _makeEnv(tester);
    const msgs = [
      IntroMessage(
        title: 'Bom dia, Júlio!',
        text: 'Faltam 8,3 km para a meta da semana. Você consegue!',
        tip: 'Aqueça de 5 a 10 minutos antes de acelerar.',
        tipIsAdvice: true,
        pose: GuaraPoseHint.wave,
        entrance: IntroEntrance.runIn,
      ),
      IntroMessage(
        title: 'Boa tarde, Júlio!',
        text: 'Ontem foram 12,00 km de corrida. Mandou bem!',
        tip: 'O treino mais difícil é o de sair de casa. O resto vem.',
        tipIsAdvice: false,
        pose: GuaraPoseHint.celebrate,
        entrance: IntroEntrance.drop,
      ),
      IntroMessage(
        title: 'Boa noite, Júlio!',
        text: 'Hora de descansar. Amanhã a gente treina com energia.',
        tip: 'Dormir bem é parte do treino. É no descanso que o corpo evolui.',
        tipIsAdvice: true,
        pose: GuaraPoseHint.sleep,
        entrance: IntroEntrance.peek,
      ),
    ];
    for (final (i, m) in msgs.indexed) {
      await tester.pumpWidget(_wrap(env, IntroOverlay(key: ValueKey(i), onDone: () {}, spot: [Trail.home, Trail.capybaras, Trail.ipe][i % 3], message: m)));
      await _shot(tester, i == 0 ? '13-abertura' : '13-abertura-${i + 1}');
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }, skip: !_enabled);

  testWidgets('14 carregando e contagem', (tester) async {
    final env = await _makeEnv(tester, withData: false);
    await tester.pumpWidget(_wrap(env, const SplashScreen()));
    await _shot(tester, '14-carregando');
    final sun = SunTimes.of(DateTime.now(), SkyInfo.defaultLat, SkyInfo.defaultLon);
    final hours = [sun.sunrise.add(const Duration(hours: 2)), sun.sunset.subtract(const Duration(minutes: 30)), sun.sunset.add(const Duration(hours: 2))];
    final cases = <String, (DateTime, double)>{
      for (final (i, p) in Place.values.indexed) p.image: (hours[i < 3 ? i : i % 2], p.spot),
    };
    for (final e in cases.entries) {
      await tester.pumpWidget(_wrap(env, StartCountdown(key: ValueKey(e.key), sky: SkyInfo.at(e.value.$1), spot: e.value.$2)));
      await _shot(tester, '14-contagem-${e.key}');
    }
    await tester.pumpWidget(const SizedBox());
  }, skip: !_enabled);

  testWidgets('11 importar', (tester) async {
    final env = await _makeEnv(tester, withData: false);
    await tester.pumpWidget(_wrap(env, const ImportScreen()));
    await _shot(tester, '11-importar');
  }, skip: !_enabled);

  testWidgets('40 pedal', (tester) async {
    final env = await _makeEnv(tester);
    await tester.runAsync(() async {
      final now = DateTime.now();
      for (final d in [1, 4]) {
        final start = DateTime.utc(now.year, now.month, now.day, 7).subtract(Duration(days: d));
        final gpx = syntheticGpx(startUtc: start, distanceM: d == 1 ? 32400 : 21000, baseSpeed: 7.2)
            .replaceFirst('<trk><trkseg>', '<trk><type>cycling</type><trkseg>');
        await ImportService.run(env.app.db, [ImportItem('pedal_$d.gpx', utf8.encode(gpx))], weightKg: 74);
      }
      await env.app.reload();
      await env.app.setSport(Sport.bike);
    });
    await tester.pumpWidget(_wrap(env, const HomeShell()));
    await _settle(tester);
    await _tab(tester, 'Correr');
    await _shot(tester, '40-pedal-preparar', height: 1000);
    await tester.tap(find.byKey(const ValueKey('run-settings')));
    await _settle(tester);
    await tester.tap(find.text('Ajustes do pedal'));
    await _settle(tester);
    await _shot(tester, '41-pedal-ajustes', height: 1000);
    await tester.tap(find.text('Pronto'));
    await _settle(tester);
    await _tab(tester, 'Histórico');
    await _shot(tester, '42-historico-com-pedal', height: 1100);
    final ride = env.app.rides.first;
    await tester.pumpWidget(_wrap(env, ActivityDetailScreen(activityId: ride.id!)));
    await _shot(tester, '43-pedal-detalhe', height: 2400);
    await tester.pumpWidget(_wrap(env, const RecordsScreen()));
    await _shot(tester, '44-recordes-pedal', height: 1500);
    late ActivityBundle b;
    await tester.runAsync(() async => b = (await env.app.db.getBundle(ride.id!))!);
    final rec = env.rec
      ..config = const RunConfig(sport: Sport.bike, type: 'Pedal longo')
      ..state = RecState.running
      ..startTime = DateTime.now().toUtc().subtract(const Duration(minutes: 49))
      ..distance = 18420
      ..moving = 2830
      ..maxKmh = 38.6;
    rec.points.addAll(b.points.where((p) => p.dist <= 18420));
    await tester.pumpWidget(_wrap(env, const LiveRunScreen()));
    await _shot(tester, '45-pedalando');
    rec.state = RecState.idle;
  }, skip: !_enabled);
}

/// pCloud de mentira para ver a tela conectada.
class _FakeCloud extends PCloudService {
  _FakeCloud() : super('x', 'localhost');

  @override
  Future<List<CloudBackup>> list() async => [
        for (final (i, h) in const [2, 74, 190].indexed)
          CloudBackup(i, 'pace_backup_${897 - i * 2}c.zip', 31000000 - i * 240000, DateTime.now().subtract(Duration(hours: h))),
      ];
}
