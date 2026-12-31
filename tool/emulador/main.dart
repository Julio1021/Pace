// Só para o teste no emulador (tool/emulador/roda.py): o app de verdade, com uma
// porta local para começar, terminar e consultar o treino sem tocar na tela.
// Não entra na versão publicada, que é compilada a partir de lib/main.dart.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart' show timeDilation;
import 'package:flutter/widgets.dart' hide Split;
import 'package:pace/boot.dart';
import 'package:pace/core/accent.dart';
import 'package:pace/domain/black_box.dart';
import 'package:pace/domain/coach.dart';
import 'package:pace/domain/dark_test.dart';
import 'package:pace/domain/ghost.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/services/native_track.dart';
import 'package:pace/services/phone.dart';
import 'package:pace/services/recorder.dart';
import 'package:pace/services/speech.dart';
import 'package:pace/services/weather.dart';
import 'package:pace/state/app_state.dart';
import 'package:pace/ui/glass/glass.dart';
import 'package:pace/ui/screens/live_run_screen.dart';
import 'package:pace/ui/screens/run_setup_screen.dart';
import 'package:pace/ui/world/place_scene.dart';
import 'package:pace/ui/world/scenery.dart';
import 'package:pace/ui/world/sky.dart';

const _port = 8787;

int _now() => DateTime.now().millisecondsSinceEpoch;

/// Quanto tempo os quadros levaram para montar e para desenhar, em ms.
Map<String, Object?> _paceOf(List<FrameTiming> l) {
  if (l.length < 2) return {'n': l.length};
  final build = [for (final t in l) t.buildDuration.inMicroseconds / 1000]..sort(), draw = [for (final t in l) t.rasterDuration.inMicroseconds / 1000]..sort();
  final span = (l.last.timestampInMicroseconds(FramePhase.rasterFinish) - l.first.timestampInMicroseconds(FramePhase.buildStart)) / 1e6;
  double mean(List<double> v) => (v.reduce((a, b) => a + b) / v.length * 10).round() / 10;
  double p90(List<double> v) => (v[(v.length * 0.9).floor()] * 10).round() / 10;
  return {'n': l.length, 'porSegundo': (l.length / span).round(), 'monta': mean(build), 'monta90': p90(build), 'desenha': mean(draw), 'desenhaMeio': draw[draw.length ~/ 2], 'desenha90': p90(draw)};
}

/// A tela [T] está montada?
bool _shows<T extends Widget>() {
  var found = false;
  void look(Element e) {
    if (found) return;
    if (e.widget is T) {
      found = true;
    } else {
      e.visitChildren(look);
    }
  }

  WidgetsBinding.instance.rootElement?.visitChildren(look);
  return found;
}

Future<void> main() async {
  final born = _now();
  final said = <Map<String, Object?>>[], played = <Map<String, Object?>>[], errors = <String>[];
  FlutterError.onError = (d) => errors.add('${d.exceptionAsString()}\n${d.stack}');
  // ignore: invalid_use_of_visible_for_testing_member
  Speaker.onDone = (parts, ok) => played.add({'at': _now(), 'ok': ok, 'text': parts.join(' ')});
  final app = await boot(
    // ignore: invalid_use_of_visible_for_testing_member
    onRecorder: (r) => r.onSay = (parts) => said.add({'at': _now(), 'text': parts.join(' ')}),
  );
  WidgetsBinding.instance.platformDispatcher.onError = (e, s) {
    errors.add('$e\n$s');
    return true;
  };
  final rec = app.recorder, state = app.state;
  final frames = <FrameTiming>[];
  WidgetsBinding.instance.addTimingsCallback((l) {
    frames.addAll(l);
    if (frames.length > 4000) frames.removeRange(0, 2000);
  });
  final ready = _now();
  DarkTest? test;

  Future<Object?> run(Uri u) async {
    final q = u.queryParameters;
    double n(String k) => double.tryParse(q[k] ?? '') ?? 0;
    switch (u.path) {
      case '/situacao':
        final view = WidgetsBinding.instance.platformDispatcher.implicitView;
        return {
          'pid': pid,
          'nasceu': born,
          'pronto': ready,
          'agora': _now(),
          'estado': rec.state.name,
          'atividade': rec.activityId,
          'distancia': rec.distance,
          'movimento': rec.moving,
          'pontos': rec.points.length,
          'parciais': [for (final s in rec.splits) s.sec],
          'voltas': rec.laps.length,
          'pausaAuto': rec.autoPaused,
          'voltouSozinho': rec.woke,
          'aviso': rec.gpsWarning,
          'mudo': rec.gpsSilentSec,
          'localizada': !rec.locationOff,
          'bolso': rec.litForGps,
          'tela': !(view?.physicalSize.isEmpty ?? true),
          'vida': WidgetsBinding.instance.lifecycleState?.name,
          'mostraTreino': _shows<LiveRunScreen>(),
          'verde': state.accent.key,
          'lugar': state.place,
          'falou': said,
          'tocou': played,
          'erros': errors,
          'diag': rec.diag.toJson(),
        };
      case '/perfil':
        await state.saveProfile(const UserProfile(name: 'Júlio', weightKg: 70, heightCm: 175, weeklyGoalKm: 20));
        await state.db.setKv('intro_mode', 'off');
        return {'completo': state.profile.isComplete};
      case '/comecar':
        await rec.start(RunConfig(
          goalType: n('meta') > 0 ? GoalType.distance : GoalType.none,
          goalValue: n('meta'),
          autoLapM: n('volta'),
          coachStyle: CoachStyle.energetic,
          ghost: n('alvo') > 0 ? Ghost.pace(n('alvo')) : null,
        ));
        return {'atividade': rec.activityId};
      case '/pausar':
        rec.pause();
      case '/retomar':
        rec.resume();
      case '/terminar':
        final id = await rec.finish();
        await state.reload();
        rec.clear();
        final a = id == null ? null : await state.db.getActivity(id);
        return {
          'id': id,
          'status': a?.status,
          'distancia': a?.distanceM,
          'movimento': a?.movingSec,
          'voltas': a?.lapCount,
          'parciais': [for (final s in id == null ? const <Split>[] : await state.db.getSplits(id)) s.sec],
          'diagnostico': rec.diag.report(),
        };
      case '/descartar':
        await rec.discard();
      case '/atividades':
        return [
          for (final st in [ActivityStatus.inProgress, ActivityStatus.done])
            for (final a in await state.db.listActivities(status: st)) {'id': a.id, 'status': a.status, 'distancia': a.distanceM, 'movimento': a.movingSec},
        ];
      case '/gravador':
        final i = await const NativeTrack().info();
        return {'ligado': i?.on, 'noAr': i?.running, 'sessao': i?.session, 'visto': i?.lastSeen?.millisecondsSinceEpoch, 'arquivo': i?.path};
      case '/celular':
        final p = await PhoneStatus.read();
        return {for (final c in p.checks) c.title: c.ok, 'duraspeed': p.duraSpeed};
      case '/paisagens':
        final s = Scenery.instance;
        return {'mb': s.bytes / 1048576, 'descansando': s.resting, 'agua': s.water != null, 'vida': s.life != null, 'patos': s.ducks != null};
      case '/lugar':
        // Um lugar da tela Correr, com céu limpo, na luz pedida.
        final now = DateTime.now(), sun = SunTimes.of(now, SkyInfo.defaultLat, SkyInfo.defaultLon);
        final at = switch (q['luz']) {
          'nascer' => sun.sunrise.add(const Duration(minutes: 15)),
          'por' => sun.sunset.subtract(const Duration(minutes: 25)),
          'noite' => sun.sunset.add(const Duration(hours: 2)),
          _ => sun.sunrise.add(const Duration(hours: 4)),
        };
        RunSetupScreen.clock = () => at;
        state.weather = WeatherNow(kind: WeatherKind.clear, tempC: 24, windKmh: 8, fetchedAt: now);
        final place = Place.values.firstWhere((p) => p.image == q['qual']);
        await state.setSport(Place.rides.contains(place) ? Sport.bike : Sport.run);
        await state.setPlace(place.image);
      case '/quadros':
        final r = _paceOf(List.of(frames));
        frames.clear();
        return {...r, 'luz': [Glass.tilt.value.dx, Glass.tilt.value.dy], 'vidro': Glass.ready.value};
      case '/vidro':
        // O acabamento das telas: translúcido ou fosco.
        await state.setFinish(GlassFinishX.parse(q['qual']));
      case '/lento':
        // Animações x vezes mais lentas, para dar tempo de fotografar o meio delas.
        timeDilation = n('x') < 1 ? 1 : n('x');
      case '/teste':
        final now = DateTime.now(), min = n('min').round();
        final s = 'teste-${now.millisecondsSinceEpoch}';
        final path = await const NativeTrack().start(s, title: 'Teste da tela apagada', minutes: min);
        test = DarkTest(session: s, path: path ?? '', from: now, to: now.add(Duration(minutes: min)));
        return {'arquivo': path};
      case '/veredito':
        final t = test;
        if (t == null) return null;
        final lines = await BoxReader(t.path).readAll();
        return DarkResult.of(lines, from: t.from, to: t.to).toJson();
      default:
        return {'erro': 'não conheço ${u.path}'};
    }
    return {'ok': true};
  }

  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, _port, shared: true);
  await for (final req in server) {
    Object? out;
    try {
      out = await run(req.uri);
    } catch (e, s) {
      out = {'erro': '$e', 'onde': '$s'};
    }
    req.response
      ..headers.contentType = ContentType('application', 'json', charset: 'utf-8')
      ..write(jsonEncode(out));
    await req.response.close();
  }
}
