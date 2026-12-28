import 'dart:io';

import 'package:flutter/services.dart';

/// Situação do gravador do Android.
class TrackInfo {
  /// Há uma gravação valendo (mesmo que o Android a tenha encerrado há pouco).
  final bool on;

  /// O gravador está no ar agora.
  final bool running;
  final String session;
  final DateTime? startedAt;

  /// Hora marcada para desligar sozinho (teste da tela apagada).
  final DateTime? until;

  /// Última vez em que o gravador escreveu alguma coisa.
  final DateTime? lastSeen;
  final String dir;

  const TrackInfo({this.on = false, this.running = false, this.session = '', this.startedAt, this.until, this.lastSeen, this.dir = ''});

  String get path => '$dir/$session.log';

  static TrackInfo of(Map<Object?, Object?> m) {
    DateTime? d(String k) {
      final v = (m[k] as num?)?.toInt() ?? 0;
      return v <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(v);
    }

    return TrackInfo(
      on: m['on'] == true,
      running: m['running'] == true,
      session: '${m['session'] ?? ''}',
      startedAt: d('startedAt'),
      until: d('until'),
      lastSeen: d('lastSeen'),
      dir: '${m['dir'] ?? ''}',
    );
  }
}

/// Quem grava as posições do treino.
abstract class TrackSource {
  /// Liga o gravador (precisa do app aberto) e devolve o arquivo em que ele
  /// escreve; nulo se não deu. Com a mesma [session], continua no mesmo arquivo.
  /// [minutes] > 0 desliga sozinho.
  Future<String?> start(String session, {String title = '', int minutes = 0});

  /// Refaz o pedido de posições; se o gravador tiver caído, religa.
  Future<void> kick();
  Future<void> stop();

  /// Nulo onde não existe gravador (testes, computador).
  Future<TrackInfo?> info();

  /// Vibra para avisar que algo parou.
  Future<void> buzz();
}

/// O gravador do Android (TrackService.kt): um processo separado, que segue
/// gravando com a tela apagada e mesmo se o app fechar ou travar.
class NativeTrack implements TrackSource {
  const NativeTrack();

  static const _ch = MethodChannel('pace/run_notification');

  static bool get supported {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  Future<T?> _call<T>(String method, [Object? args]) async {
    if (!supported) return null;
    try {
      return await _ch.invokeMethod<T>(method, args);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> start(String session, {String title = '', int minutes = 0}) =>
      _call<String>('trackStart', {'session': session, 'title': title, 'minutes': minutes});

  @override
  Future<void> kick() => _call('trackKick');

  @override
  Future<void> stop() => _call('trackStop');

  @override
  Future<TrackInfo?> info() async {
    final m = await _call<Map<Object?, Object?>>('trackInfo');
    return m == null ? null : TrackInfo.of(m);
  }

  @override
  Future<void> buzz() => _call('buzz');
}
