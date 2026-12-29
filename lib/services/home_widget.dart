import 'package:flutter/services.dart';

import '../domain/home_widget_data.dart';

/// Ponte com o widget da tela inicial do Android.
class HomeWidget {
  static const _ch = MethodChannel('pace/run_notification');
  static Map<String, Object>? _last;

  /// true enquanto uma corrida está sendo gravada (o widget mostra a corrida).
  static bool live = false;

  /// A barra e o nome vão no verde escolhido no app.
  static bool lime = false;

  /// Chamado quando a corrida termina ou é descartada, para voltar à meta da semana.
  static void Function()? onIdle;

  static void endLive() {
    if (!live) return;
    live = false;
    onIdle?.call();
  }

  /// Envia os textos ao widget (ignora se nada mudou).
  static Future<void> update(HomeWidgetData d) async {
    final m = {...d.toMap(), 'lime': lime};
    final last = _last;
    if (last != null && last.length == m.length && m.entries.every((e) => last[e.key] == e.value)) return;
    _last = m;
    try {
      await _ch.invokeMethod('widget', m);
    } catch (_) {
      // Sem a parte nativa (testes) não há widget.
    }
  }

  /// "run" quando o app foi aberto pelo botão Correr do widget (lido uma vez).
  static Future<String?> takeLaunchAction() async {
    try {
      return await _ch.invokeMethod<String>('takeLaunchAction');
    } catch (_) {
      return null;
    }
  }
}
