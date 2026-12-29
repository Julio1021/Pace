#version 460 core

// Água do PACE. Três usos:
//   0  lago visto de lado: uImage traz a paisagem de cima e aparece refletida.
//      Negativo, ele continua bem mais fundo, por trás da folha de vidro
//      translúcido: o número é a altura em que a parte de sempre termina, e
//      uMask traz as ondas prontas (é muita água para refazer a conta a cada ponto);
//   1  lago dentro de um cenário: a própria imagem ondula onde uMask manda;
//   2  mar de nuvens: a névoa escorre devagar.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec4 uArea;    // x, y, largura e altura da água na tela
uniform float uTime;
uniform float uUnit;   // pontos por unidade do cenário
uniform float uKind;
uniform vec4 uWater;   // cor funda; a = força do reflexo (uso 0) ou horizonte (1 e 2)
uniform vec4 uGlint;   // cor e força do brilho
uniform vec2 uSource;  // tamanho da imagem, na escala da tela
uniform float uWind;
uniform float uFloor;  // uso 0 fundo: a altura em que a água chega ao mais escuro
uniform sampler2D uImage;
uniform sampler2D uMask;

out vec4 fragColor;

float hash(vec2 p) {
  p = mod(p, 289.0); // o padrão se repete sem emenda: o tempo pode crescer à vontade
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Ondas largas e baixas, comprimidas pela distância.
float waves(vec2 p, float t) {
  return (noise(vec2(p.x * 0.35 + t * 0.30, p.y - t * 0.55)) + noise(vec2(p.x * 0.55 - t * 0.42, p.y * 1.9 + t * 0.38)) * 0.55 + noise(vec2(p.x * 1.3 + t * 0.7, p.y * 4.1 - t * 0.9)) * 0.22) / 1.77 - 0.5;
}

// O mesmo ruído, lido de uma imagem de 64 × 64 (assets/cenas/ondas.webp, à direita).
float quick(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return texture(uMask, (mod(i, 64.0) + f + vec2(259.5, 1.5)) / vec2(324.0, 258.0)).r;
}

float ripple(vec2 p, float t) {
  return (quick(vec2(p.x * 0.35 + t * 0.30, p.y - t * 0.55)) + quick(vec2(p.x * 0.55 - t * 0.42, p.y * 1.9 + t * 0.38)) * 0.55 + quick(vec2(p.x * 1.3 + t * 0.7, p.y * 4.1 - t * 0.9)) * 0.22) / 1.77 - 0.5;
}

// Ondas de verdade, prontas num azulejo de 256 × 256 sem emenda (ondas.webp, à esquerda;
// tool/cenarios/ondas.py): para que lado a água se inclina (x, y) e a altura (z), de -1
// a 1.
vec3 swell(vec2 p) { return texture(uMask, (fract(p) * 256.0 + 1.0) / vec2(324.0, 258.0)).rgb * 2.0 - 1.0; }

// O lago que segue por trás do vidro translúcido. Perto da margem é o de sempre; mais
// fundo, a água vista de cima, com ondas que crescem para quem olha.
vec3 deepLake(vec2 p, vec2 q, float t) {
  float base = -uKind, d = clamp(p.y / base, 0.0, 1.0), below = smoothstep(0.55, 1.15, p.y / base), near = 1.0 - below;
  float low = clamp((p.y - base * 0.6) / (uFloor - base * 0.6), 0.0, 1.0);
  vec2 slope = vec2(0.0);
  float mirror = uWater.a * mix(1.0, 0.24, smoothstep(0.0, 1.0, d)), spark = 0.0;
  if (near > 0.0) {
    float z = log(1.0 + q.y * 0.060) * 26.0;
    vec2 w = vec2(q.x * mix(0.16, 0.055, d), z);
    float a = ripple(w, t), b = ripple(w + vec2(7.3, 0.35), t);
    slope = near * vec2(a, -abs(b) * 0.9) * mix(0.8, 9.5, d) * uUnit;
    mirror *= 1.0 - 0.30 * near * smoothstep(0.02, 0.20, b);
    spark = near * smoothstep(0.17, 0.30, a) * smoothstep(0.55, 0.95, quick(vec2(q.x * 0.45 + t * 0.6, z * 2.3 - t * 1.1))) * mix(0.55, 0.30, d);
  }
  if (below > 0.0) {
    // Do mesmo tamanho em todas as telas, seja qual for a escala da cena.
    float k = uArea.z / 360.0, far = 1.0 + p.y / (170.0 * k);
    vec2 m = vec2((p.x / k - 180.0) / far, 170.0 * log(far)) / 200.0;
    vec3 u = swell(m * vec2(0.75, 1.0) + t * vec2(0.004, -0.012)), v = swell(m * vec2(1.55, 2.2) + vec2(0.37, 0.11) + t * vec2(-0.007, -0.021));
    vec2 n = u.xy + 0.7 * v.xy;
    slope += below * vec2(n.x * 16.0, n.y * 12.0) * k;
    mirror = mix(mirror, uWater.a * 0.50 * (1.0 - 0.36 * low) * (1.0 + 0.78 * n.y), below);
    // Um lustro na face das ondas (à noite é quase só ele que se vê) e uns poucos brilhos.
    spark += below * (0.085 * max(n.y, 0.0) + 0.16 * (1.0 - 0.75 * low) * smoothstep(0.66, 1.10, n.y + 0.30 * v.z));
  }
  vec2 uv = clamp(vec2(p.x, uSource.y - p.y * 1.02 - 1.0) + slope, vec2(1.0), uSource - 1.0);
  vec3 c = mix(uWater.rgb, texture(uImage, uv / uSource).rgb, clamp(mirror, 0.0, 1.0));
  // Sombra do barranco na linha d'água.
  c *= (1.0 - 0.45 * exp(-q.y * 0.42)) * (1.0 - 0.30 * low);
  return c + uGlint.rgb * uGlint.a * spark;
}

void main() {
  vec2 p = FlutterFragCoord().xy - uArea.xy;
  vec2 q = p / uUnit;
  float t = uTime * (0.8 + 0.2 * uWind);

  if (uKind < -0.5) {
    fragColor = vec4(deepLake(p, q, t), 1.0);
    return;
  }

  if (uKind < 0.5) {
    float d = clamp(p.y / uArea.w, 0.0, 1.0);
    // Linhas de onda: finas junto à margem, largas perto de quem olha.
    float z = log(1.0 + q.y * 0.060) * 26.0;
    vec2 w = vec2(q.x * mix(0.16, 0.055, d), z);
    float a = waves(w, t), b = waves(w + vec2(7.3, 0.35), t);
    float amp = mix(0.8, 9.5, d) * uUnit;
    vec2 uv = vec2(p.x + a * amp, uSource.y - p.y * 1.02 - 1.0 - abs(b) * amp * 0.9);
    uv.x = clamp(uv.x, 1.0, uSource.x - 1.0);
    uv.y = clamp(uv.y, 1.0, uSource.y - 1.0);
    vec3 sky = texture(uImage, uv / uSource).rgb;
    // De perto se vê o fundo; ao longe, só o reflexo.
    float mirror = uWater.a * mix(1.0, 0.24, smoothstep(0.0, 1.0, d));
    mirror *= 1.0 - 0.30 * smoothstep(0.02, 0.20, b);
    vec3 c = mix(uWater.rgb, sky, mirror);
    // Sombra do barranco na linha d'água.
    c *= 1.0 - 0.45 * exp(-q.y * 0.42);
    float spark = smoothstep(0.17, 0.30, a) * smoothstep(0.55, 0.95, noise(vec2(q.x * 0.45 + t * 0.6, z * 2.3 - t * 1.1)));
    c += uGlint.rgb * uGlint.a * spark * mix(0.55, 0.30, d);
    fragColor = vec4(c, 1.0);
    return;
  }

  vec2 uv = p / uArea.zw;
  float m = texture(uMask, uv).a;
  if (m < 0.02) {
    fragColor = vec4(0.0);
    return;
  }
  // Distância até quem olha: 0 na outra margem, 1 perto (passa disso na margem de cá).
  float k = clamp((p.y - uWater.a) / (uArea.z * 0.24), 0.0, 1.8), kn = min(k, 1.0);
  float z = -log(k + 0.06) * 60.0, spark = 0.0;
  vec2 off;
  if (uKind < 1.5) {
    vec2 w = vec2(q.x * mix(0.30, 0.075, kn), z * 0.32);
    float a = waves(w, t), b = waves(w + vec2(3.7, 1.9), t);
    off = vec2(a * mix(1.4, 7.0, kn), b * mix(0.8, 4.2, kn)) * uUnit;
    // Brilhos: riscos finos e deitados.
    spark = smoothstep(0.08, 0.26, a) * smoothstep(0.70, 0.96, noise(vec2(q.x * mix(0.55, 0.16, kn) + t * 0.35, z * 1.6 - t * 1.4))) * smoothstep(0.02, 0.16, k);
  } else {
    float a = noise(vec2(q.x * 0.022 + t * 0.030, q.y * 0.10)), b = noise(vec2(q.x * 0.016 - t * 0.022, q.y * 0.07 + 9.0));
    off = vec2((a - 0.5) * 20.0, (b - 0.5) * 5.0) * uUnit;
  }
  vec2 to = uv + off / uArea.zw;
  // A onda não puxa a margem nem o píer para dentro d'água.
  float keep = smoothstep(0.55, 0.95, texture(uMask, to).a);
  vec4 c = mix(texture(uImage, uv), texture(uImage, to), keep);
  if (uKind < 1.5) {
    // O caminho do sol na água se parte em reflexos.
    float hot = smoothstep(0.62, 0.95, c.g / max(c.a, 0.001));
    float r = 0.62 * noise(vec2(q.x * mix(0.44, 0.13, kn) - t * 0.25, z * 1.5 + t)) + 0.38 * noise(vec2(q.x * mix(0.90, 0.30, kn) + t * 0.4, z * 2.9 - t * 1.6));
    float calm = hot * smoothstep(0.42, 0.62, r) * smoothstep(0.0, 0.10, k) * mix(0.55, 0.80, kn);
    c.rgb = mix(c.rgb, mix(uWater.rgb, uGlint.rgb, 0.48) * c.a, calm);
    c.rgb += uGlint.rgb * uGlint.a * spark * 0.42 * c.a;
  }
  fragColor = c * smoothstep(0.02, 0.6, m);
}
