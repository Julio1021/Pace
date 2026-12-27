import 'dart:math' as math;

/// Número "aleatório" fixo entre 0 e 1 para cada [i] (o cenário não muda a
/// cada abertura).
double hash01(num i) {
  final v = math.sin(i * 127.1 + 11.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// Ruído suave em uma dimensão.
double noise1(double x, num seed) {
  final i = x.floorToDouble();
  final f = x - i;
  final u = f * f * (3 - 2 * f);
  final a = hash01(i + seed * 57), b = hash01(i + 1 + seed * 57);
  return a + (b - a) * u;
}

/// Ondulação de colina (soma de ruídos cada vez mais finos).
double fbm1(double x, num seed, [int octaves = 4]) {
  var amp = 0.5, sum = 0.0, norm = 0.0;
  for (var o = 0; o < octaves; o++) {
    sum += amp * noise1(x, seed + o * 13);
    norm += amp;
    x *= 2.03;
    amp *= 0.5;
  }
  return sum / norm;
}

/// Perfil de serra: ruído dobrado, que forma cristas e picos.
double ridged1(double x, num seed, [int octaves = 5]) {
  var amp = 0.5, sum = 0.0, norm = 0.0;
  for (var o = 0; o < octaves; o++) {
    final v = 1 - (2 * noise1(x, seed + o * 17) - 1).abs();
    sum += amp * v * v;
    norm += amp;
    x *= 2.07;
    amp *= 0.48;
  }
  return sum / norm;
}

double lerpD(double a, double b, double t) => a + (b - a) * t;

/// Passagem suave de 0 a 1 entre [a] e [b].
double smooth(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}
