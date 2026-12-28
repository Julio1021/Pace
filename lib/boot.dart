import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'services/recorder.dart';
import 'services/run_notification.dart';
import 'state/app_state.dart';
import 'ui/glass/glass.dart';

/// Liga o app. Durante um treino isto também roda sem tela nenhuma, quando o
/// gravador traz o app de volta depois de o Android encerrá-lo: o treino continua
/// na hora, e as telas só nascem se a pessoa abrir o app.
///
/// [onRecorder]: só para o teste no emulador (tool/emulador), que acompanha o
/// treino desde o primeiro instante.
Future<({AppState state, Recorder recorder})> boot({void Function(Recorder)? onRecorder}) async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  Intl.defaultLocale = 'pt_BR';
  await initializeDateFormatting('pt_BR');
  final state = AppState();
  final recorder = Recorder(
    db: () => state.db,
    weightKg: () => state.profile.weightForCalc,
    coachStyle: () => state.coachStyle,
  );
  onRecorder?.call(recorder);
  _whenVisible(binding, () {
    // O app vai até as bordas da tela: a barra de vidro flutua acima dos botões
    // do Android, com a paisagem passando atrás deles.
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    unawaited(Glass.load());
    runApp(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: state),
        ChangeNotifierProvider.value(value: recorder),
      ],
      child: const PaceApp(),
    ));
  });
  await state.init(beforeReady: recorder.wake);
  await RunNotification.ready();
  return (state: state, recorder: recorder);
}

/// Chama [show] assim que houver uma tela com tamanho.
void _whenVisible(WidgetsBinding binding, VoidCallback show) {
  if (_visible(binding)) {
    show();
  } else {
    binding.addObserver(_FirstScreen(binding, show));
  }
}

bool _visible(WidgetsBinding binding) {
  final view = binding.platformDispatcher.implicitView;
  return view == null || !view.physicalSize.isEmpty;
}

class _FirstScreen with WidgetsBindingObserver {
  final WidgetsBinding binding;
  final VoidCallback show;
  _FirstScreen(this.binding, this.show);

  @override
  void didChangeMetrics() {
    if (!_visible(binding)) return;
    binding.removeObserver(this);
    show();
  }
}
