import 'dart:io';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

/// GPS gravado pelo serviço nativo do Android (TrackService).
///
/// O serviço fica ligado do início ao fim do treino e guarda as posições;
/// o app busca o que chegou a cada segundo. Assim a gravação continua com a
/// tela apagada, mesmo se o Android segurar o app por um tempo.
class NativeTrack {
  static const _ch = MethodChannel('pace/run_notification');

  static bool get supported {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  /// Liga o serviço (precisa do app aberto). Devolve false se não deu.
  static Future<bool> start() async {
    if (!supported) return false;
    try {
      return await _ch.invokeMethod<bool>('trackStart') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Refaz o pedido de posições trocando de provedor (GPS ↔ fused).
  static Future<void> kick() async {
    try {
      await _ch.invokeMethod('trackKick');
    } catch (_) {}
  }

  static Future<void> stop() async {
    if (!supported) return;
    try {
      await _ch.invokeMethod('trackStop');
    } catch (_) {}
  }

  /// Posições que chegaram desde a última busca (em ordem).
  static Future<List<Position>> drain() async {
    try {
      final raw = await _ch.invokeMethod<List<Object?>>('trackDrain') ?? const [];
      return [
        for (final m in raw)
          if (m is Map) Position.fromMap(m),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<Map<String, Object?>> status() async {
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('trackStatus');
      return {for (final e in (m ?? const {}).entries) '${e.key}': e.value};
    } catch (_) {
      return const {};
    }
  }
}
