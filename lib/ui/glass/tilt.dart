import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:sensors_plus/sensors_plus.dart';

import 'glass.dart';

/// A luz do vidro acompanha a mão: inclinar o celular mexe o brilho, a beirada
/// acesa e a paisagem de trás.
class MovingLight {
  static StreamSubscription<AccelerometerEvent>? _sub;
  static double _x = 0, _y = 0, _restX = 0, _restY = 0;
  static bool _first = true;

  /// Liga ou desliga o sensor. Ele só fica ligado com o app na frente e fora dos
  /// treinos; nos testes não há sensor.
  static void follow(bool on) {
    if (on == (_sub != null) || !Platform.isAndroid) return;
    if (!on) {
      _sub?.cancel();
      _sub = null;
      Glass.tilt.value = Offset.zero;
      return;
    }
    _first = true;
    try {
      _sub = accelerometerEventStream(samplingPeriod: const Duration(milliseconds: 40)).listen(_read, onError: (Object _) => follow(false), cancelOnError: true);
    } catch (_) {
      _sub = null; // celular sem o sensor: a luz fica parada
    }
  }

  static void _read(AccelerometerEvent e) {
    if (_first) {
      _first = false;
      _x = _restX = e.x;
      _y = _restY = e.y;
      return;
    }
    // A média rápida segue a mão; a lenta vira o "normal" depois de uns segundos.
    // A diferença entre as duas é a inclinação: a luz anda e volta ao lugar.
    _x += (e.x - _x) * 0.30;
    _y += (e.y - _y) * 0.30;
    _restX += (e.x - _restX) * 0.024;
    _restY += (e.y - _restY) * 0.024;
    double soft(double v) => v / (1 + v.abs());
    final next = Offset(soft((_x - _restX) / 2.6), soft((_y - _restY) / -2.6));
    // Tremidas pequenas não redesenham nada.
    if ((next - Glass.tilt.value).distance > 0.016) Glass.tilt.value = next;
  }
}
