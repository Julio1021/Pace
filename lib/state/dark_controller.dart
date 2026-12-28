import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../domain/black_box.dart';
import '../domain/dark_test.dart';
import '../services/native_track.dart';

/// Conduz o teste da tela apagada: liga o gravador por 10 minutos e, depois, lê
/// na caixa-preta o que aconteceu.
class DarkController extends ChangeNotifier {
  static const key = 'dark_test';

  final PaceDatabase db;
  final TrackSource track;
  DarkController(this.db, {this.track = const NativeTrack()});

  DarkTest? test;

  /// O que chegou até agora (teste em andamento).
  List<BoxLine> lines = const [];
  BoxReader? _reader;
  Timer? _timer;
  bool _polling = false;
  bool _gone = false;

  bool get running => test != null && test!.result == null;

  /// Posições do satélite até agora.
  int get satNow {
    final n = FixCount();
    for (final l in lines) {
      if (l is BoxFix && !l.backup) n.add(l);
    }
    return n.total;
  }

  /// Satélites em uso na última batida (nulo antes da primeira).
  int? get usedNow => lines.whereType<BoxBeat>().lastOrNull?.used;

  Future<void> load() async {
    try {
      final raw = await db.getKv(key);
      test = raw == null ? null : DarkTest.fromJson(jsonDecode(raw));
    } catch (_) {
      test = null;
    }
    if (_gone) return;
    if (running) {
      _follow();
      return;
    }
    await _refresh();
    if (!_gone) notifyListeners();
  }

  /// Resultado de uma versão anterior: refaz com o que o arquivo do teste conta.
  Future<void> _refresh() async {
    final t = test, r = t?.result;
    if (t == null || r == null || r.version >= DarkResult.current) return;
    try {
      final all = await BoxReader(t.path).readAll();
      if (all.isEmpty) return;
      test = t.withResult(DarkResult.of(all, from: t.from, to: t.to));
      await _save();
    } catch (_) {}
  }

  /// O teste em texto, com os acontecimentos do gravador.
  Future<String> report(String phone) async {
    final t = test!;
    var all = const <BoxLine>[];
    try {
      all = await BoxReader(t.path).readAll();
    } catch (_) {}
    return t.report(all, phone: phone);
  }

  /// Começa o teste. Devolve false se o gravador não ligou.
  Future<bool> start() async {
    final now = DateTime.now();
    final session = 'teste-${now.millisecondsSinceEpoch}';
    final path = await track.start(session, title: 'Teste da tela apagada', minutes: DarkTest.length.inMinutes);
    if (path == null) return false;
    test = DarkTest(session: session, path: path, from: now, to: now.add(DarkTest.length));
    await _save();
    _follow();
    return true;
  }

  Future<void> cancel() async {
    _timer?.cancel();
    await track.stop();
    test = null;
    lines = const [];
    await db.deleteKv(key);
    if (!_gone) notifyListeners();
  }

  Future<void> _save() async {
    final t = test;
    if (t != null) await db.setKv(key, jsonEncode(t.toJson()));
  }

  void _follow() {
    lines = const [];
    _reader = BoxReader(test!.path);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
    if (!_gone) notifyListeners();
    _poll();
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final t = test;
      if (t == null) return;
      final more = await _reader!.readAll();
      if (more.isNotEmpty) lines = [...lines, ...more];
      final done = lines.any((l) => l is BoxEvent && l.code == 'fim');
      if (done || DateTime.now().isAfter(t.to.add(const Duration(seconds: 6)))) {
        _timer?.cancel();
        test = t.withResult(DarkResult.of(lines, from: t.from, to: t.to));
        await _save();
      }
      if (!_gone) notifyListeners();
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    _gone = true;
    _timer?.cancel();
    super.dispose();
  }
}
