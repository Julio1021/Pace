import 'dart:io';
import 'dart:math' as math;

import 'package:pace/data/database.dart';
import 'package:pace/domain/calc.dart';
import 'package:pace/domain/models.dart';
import 'package:pace/services/native_track.dart';
import 'package:pace/services/recorder.dart';
import 'package:pace/services/speech.dart';

import 'helpers.dart';

/// Gravador de mentira: escreve o mesmo arquivo que o do Android.
class FakeTrack implements TrackSource {
  final Directory dir = Directory.systemTemp.createTempSync('gps');
  bool on = false, running = false;
  String session = '';
  DateTime? last;
  int starts = 0, kicks = 0, stops = 0, buzzes = 0;

  File get file => File('${dir.path}/$session.log');

  void write(DateTime at, String line) {
    file.writeAsStringSync('$line\n', mode: FileMode.append);
    last = at;
  }

  @override
  Future<String?> start(String session, {String title = '', int minutes = 0}) async {
    starts++;
    on = running = true;
    this.session = session;
    return file.path;
  }

  @override
  Future<void> kick() async => kicks++;
  @override
  Future<void> stop() async {
    stops++;
    on = running = false;
  }

  @override
  Future<TrackInfo?> info() async => TrackInfo(on: on, running: running, session: session, lastSeen: last, dir: dir.path);
  @override
  Future<void> buzz() async => buzzes++;
}

/// Sem som nos testes.
class Mute extends Speaker {
  @override
  Future<void> init(String voiceName) async {}
  @override
  void say(List<String?> parts) {}
}

/// Uma corrida de verdade, segundo a segundo: a pessoa anda, o gravador escreve
/// e o app, se estiver no ar, lê.
class Stage {
  final FakeTrack track = FakeTrack();
  final PaceDatabase db;
  DateTime now = DateTime(2026, 12, 28, 6);
  double x = 0;
  double speed = 3;
  bool gps = true;
  bool located = true;
  int saver = 0;

  /// Erro do GPS agora: metros para o leste e para o norte, precisão informada, uma
  /// posição a cada tantos segundos, e se ela traz a velocidade.
  double east = 0, north = 0, accuracy = 4;
  int every = 1;
  bool doppler = true;
  int _n = 0;
  final said = <String>[];

  Stage(this.db);

  static Future<Stage> open() async => Stage(await openTestDb());

  Recorder app() => Recorder(db: () => db, weightKg: () => 70, track: track, clock: () => now, autoTick: false, speaker: Mute())
    ..onSay = (parts) => said.add(parts.join(' '));

  Future<void> pass(int seconds, [Recorder? app]) async {
    for (var i = 0; i < seconds; i++) {
      now = now.add(const Duration(seconds: 1));
      x += speed;
      _n++;
      if (track.running) {
        final w = now.subtract(const Duration(milliseconds: 200));
        final ms = w.millisecondsSinceEpoch;
        if (gps && _n % every == 0) {
          final (lat, lon) = place(x, east: east, north: north);
          track.write(w, 'F,$ms,$ms,${lat.toStringAsFixed(7)},${lon.toStringAsFixed(7)},$accuracy,540.0,3.0,${doppler ? speed : ''},0.3,0.0,gps,0');
        }
        if (_n % 10 == 0) track.write(w, 'B,$ms,$_n,${gps ? 0 : 20000},9,${gps ? 14 : -1},0,80,$saver,1,${located ? 1 : 0},0');
      }
      if (app != null) await app.tick();
    }
  }

  /// Onde se está depois de [x] metros, com o erro do GPS.
  static (double, double) place(double x, {double east = 0, double north = 0}) =>
      (-22.8 + (x + north) / 111195, -45.2 + (20 * math.sin(x / 260) + east) / (111195 * math.cos(22.8 * math.pi / 180)));

  /// Metros entre um ponto gravado e o caminho feito.
  static double off(TrackPoint p) {
    final (lat, lon) = place((p.lat + 22.8) * 111195);
    return Calc.haversine(lat, lon, p.lat, p.lon);
  }

  void event(String code, String text) => track.write(now, 'E,${now.millisecondsSinceEpoch},$code,$text');

  /// O app nasce de novo, sem lembrar de nada; o que havia está no banco e no arquivo.
  Recorder reopen() => app();

  Future<Activity> openRun() async => (await db.listActivities(status: ActivityStatus.inProgress)).single;
}
