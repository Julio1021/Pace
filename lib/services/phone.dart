import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import '../domain/black_box.dart';

/// O que este celular deixa o PACE fazer com a tela apagada.
class PhoneStatus {
  /// Localização exata (não a aproximada).
  final bool precise;

  /// Localização liberada "o tempo todo": sem ela o Android não devolve o GPS a
  /// uma gravação que ele mesmo encerrou.
  final bool always;

  /// Fora da economia de bateria do Android.
  final bool unrestricted;

  /// O uso em segundo plano foi proibido nos ajustes do app.
  final bool blocked;
  final bool notification;

  /// Economia de bateria ligada, e num modo que desliga o GPS com a tela apagada.
  final bool saver, saverCuts;

  /// Tem o DuraSpeed, da MediaTek, que encerra apps em segundo plano.
  final bool duraSpeed;

  /// "Duoqin Qin 3 Ultra, Android 12" (vazio fora do Android).
  final String name;

  const PhoneStatus({
    this.precise = true,
    this.always = true,
    this.unrestricted = true,
    this.blocked = false,
    this.notification = true,
    this.saver = false,
    this.saverCuts = false,
    this.duraSpeed = false,
    this.name = '',
  });

  static const _ch = MethodChannel('pace/run_notification');

  static Future<PhoneStatus> read() async {
    Future<T> ask<T>(Future<T> Function() f, T otherwise) async {
      try {
        return await f();
      } catch (_) {
        return otherwise; // sem a parte nativa (testes)
      }
    }

    final m = await ask(() => _ch.invokeMapMethod<String, Object?>('power'), null) ?? const <String, Object?>{};
    return PhoneStatus(
      precise: await ask(() async => await Geolocator.getLocationAccuracy() != LocationAccuracyStatus.reduced, true),
      always: await ask(() async => await Geolocator.checkPermission() == LocationPermission.always, true),
      unrestricted: m['unrestricted'] != false,
      blocked: m['blocked'] == true,
      notification: await ask(() => ph.Permission.notification.isGranted, true),
      saver: m['saver'] == true,
      saverCuts: m['saver'] == true && saverCutsGps((m['saverMode'] as num?)?.toInt() ?? 0),
      duraSpeed: m['duraspeed'] == true,
      name: m['model'] == null ? '' : '${m['maker']} ${m['model']}, Android ${m['android']}',
    );
  }

  /// Uma linha para o diagnóstico da gravação.
  String get summary => [
        if (name.isNotEmpty) name,
        'localização ${precise ? 'precisa' : 'aproximada'}${always ? ', o tempo todo' : ', só com o app em uso'}',
        blocked ? 'segundo plano proibido' : 'bateria ${unrestricted ? 'sem restrição' : 'otimizada'}',
        if (saver) 'economia de bateria ligada${saverCuts ? ', cortando o GPS' : ''}',
        if (!notification) 'sem notificação',
        if (duraSpeed) 'tem DuraSpeed',
      ].join(' · ');

  /// Abre uma tela de ajustes do celular: "app", "saver", "location" ou "duraspeed".
  static Future<void> open(String what) async {
    try {
      await _ch.invokeMethod('openPhone', what);
    } catch (_) {}
  }

  /// O que conferir antes de um treino, do que mais atrapalha ao que só ajuda.
  List<PhoneCheck> get checks => [
        PhoneCheck(
          'Localização precisa',
          precise ? 'Ativada' : 'Está como "aproximada": o GPS não consegue medir a distância',
          ok: precise,
          critical: true,
          fixLabel: 'Abrir ajustes',
          fix: () => open('app'),
        ),
        PhoneCheck(
          'Bateria sem restrição',
          blocked
              ? 'O uso em segundo plano está proibido: a gravação para quando a tela apaga'
              : unrestricted
                  ? 'O celular não vai encerrar o PACE para poupar bateria'
                  : 'A economia do Android pode encerrar o PACE com a tela apagada',
          ok: unrestricted && !blocked,
          critical: true,
          fixLabel: blocked ? 'Abrir ajustes' : 'Permitir',
          fix: () async {
            if (blocked) return open('app');
            try {
              await ph.Permission.ignoreBatteryOptimizations.request();
            } catch (_) {
              await open('app');
            }
          },
        ),
        PhoneCheck(
          'Economia de bateria',
          saverCuts
              ? 'Está ligada e desliga o GPS quando a tela apaga'
              : saver
                  ? 'Está ligada, mas não mexe no GPS do treino'
                  : 'Está desligada',
          ok: !saverCuts,
          critical: true,
          fixLabel: 'Desligar',
          fix: () => open('saver'),
        ),
        PhoneCheck(
          'Notificação do treino',
          notification ? 'Mantém a gravação ativa com a tela bloqueada' : 'Sem ela o Android pode parar o GPS em segundo plano',
          ok: notification,
          critical: true,
          fixLabel: 'Permitir',
          fix: () async {
            try {
              final r = await ph.Permission.notification.request();
              if (r.isPermanentlyDenied) await open('app');
            } catch (_) {}
          },
        ),
        PhoneCheck(
          'Localização o tempo todo',
          always
              ? 'Se o celular encerrar o PACE, a gravação volta sozinha'
              : 'Escolha "Permitir o tempo todo" para a gravação voltar sozinha se o celular encerrar o PACE',
          ok: always,
          critical: false,
          fixLabel: 'Permitir',
          fix: () async {
            try {
              final r = await ph.Permission.locationAlways.request();
              if (r.isPermanentlyDenied) await open('app');
            } catch (_) {
              await open('app');
            }
          },
        ),
      ];
}

/// Um item da conferência, com o atalho para resolver.
class PhoneCheck {
  final String title, detail, fixLabel;
  final bool ok;

  /// Sem isto o treino pode não ser gravado até o fim.
  final bool critical;
  final Future<void> Function() fix;
  const PhoneCheck(this.title, this.detail, {required this.ok, required this.critical, required this.fix, required this.fixLabel});
}
