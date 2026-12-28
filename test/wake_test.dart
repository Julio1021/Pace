import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:pace/app.dart';
import 'package:pace/domain/coach.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/services/recorder.dart';
import 'package:pace/state/app_state.dart';
import 'package:pace/ui/screens/live_run_screen.dart';
import 'package:provider/provider.dart';

import 'fake_track.dart';
import 'helpers.dart';

/// O app nasce de novo com um treino no meio do caminho, parado há [away].
Future<(AppState, Recorder, Stage)> _reborn(WidgetTester tester, Duration away) async {
  late AppState app;
  late Recorder rec;
  late Stage s;
  await tester.runAsync(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
    s = Stage(await openTestDb());
    await s.db.saveProfile(const UserProfile(name: 'Júlio', weightKg: 70));
    final first = s.app();
    await first.start(const RunConfig(coachStyle: CoachStyle.off));
    await s.pass(300, first);
    s.track.running = false;
    s.now = s.now.add(away);
    rec = s.app();
    app = AppState()..autoBackground = false;
    await app.init(database: s.db, beforeReady: rec.wake);
  });
  return (app, rec, s);
}

Future<void> _show(WidgetTester tester, AppState app, Recorder rec) async {
  tester.view.physicalSize = const Size(780, 1688);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiProvider(
    providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: rec)],
    child: const PaceApp(),
  ));
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('reaberto no meio do treino: mostra o treino, sem abertura nem pergunta', (tester) async {
    final (app, rec, _) = await _reborn(tester, const Duration(seconds: 40));
    expect(rec.state, RecState.running);
    expect(app.showIntroNow, isFalse);
    await _show(tester, app, rec);
    expect(find.byType(LiveRunScreen), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('parado há meia hora: pergunta, e salvar desliga o GPS', (tester) async {
    final (app, rec, s) = await _reborn(tester, const Duration(minutes: 30));
    expect(rec.state, RecState.idle);
    await _show(tester, app, rec);
    expect(find.byType(LiveRunScreen), findsNothing);
    expect(find.text('Corrida interrompida'), findsOneWidget);
    s.track.on = true;
    await tester.tap(find.text('Salvar como está'));
    await _settle(tester);
    expect(s.track.on, isFalse);
    expect(app.activities.single.distanceM, closeTo(890, 15));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
