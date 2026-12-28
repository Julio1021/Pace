#version 460 core

// Água do PACE. Três usos:
//   0  lago visto de lado: uImage traz a paisagem de cima e aparece refletida;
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
uniform sampler2D uImage;
uniform sampler2D uMask;

out vec4 fragColor;

float hash(vec2 p) {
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

void main() {
  vec2 p = FlutterFragCoord().xy - uArea.xy;
  vec2 q = p / uUnit;
  float t = uTime * (0.8 + 0.2 * uWind);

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
  float k = clamp((p.y - uWater.a) / (uArea.z * 0.24), 0.0, 1.0);
  vec2 off;
  float spark = 0.0;
  if (uKind < 1.5) {
    float z = 5.5 / (k + 0.10);
    vec2 w = vec2(q.x * mix(0.30, 0.075, k), z * 3.2);
    float a = waves(w, t), b = waves(w + vec2(3.7, 1.9), t);
    off = vec2(a * mix(1.4, 7.0, k), b * mix(0.8, 4.2, k)) * uUnit;
    spark = smoothstep(0.16, 0.30, a) * smoothstep(0.62, 0.98, noise(vec2(q.x * 0.6 + t * 0.7, z * 5.0 - t * 1.3)));
  } else {
    float a = noise(vec2(q.x * 0.022 + t * 0.030, q.y * 0.10)), b = noise(vec2(q.x * 0.016 - t * 0.022, q.y * 0.07 + 9.0));
    off = vec2((a - 0.5) * 20.0, (b - 0.5) * 5.0) * uUnit;
  }
  vec2 to = uv + off / uArea.zw;
  // A onda não puxa a margem nem o píer para dentro d'água.
  float keep = smoothstep(0.55, 0.95, texture(uMask, to).a);
  vec4 c = mix(texture(uImage, uv), texture(uImage, to), keep);
  c.rgb += uGlint.rgb * uGlint.a * spark * 0.30 * c.a;
  fragColor = c * smoothstep(0.02, 0.6, m);
}
