#version 460 core

// O que se mexe nas paisagens com cachoeira, mar e campo de flores. Três usos:
//   1  queda: a água cai pelos fios da própria imagem, o poço ondula e a névoa sobe;
//   2  mar: ondula ao longe e, na praia, as ondas chegam e voltam;
//   3  campo: o vento passa pelas flores.
// uMap tem duas metades. À esquerda: onde há água parada (r), água que corre (g) e névoa
// ou campo (b). À direita: para onde ela corre, em 160 unidades por segundo (r, g), e
// quanto ela ainda corre para cima e para baixo dali, em 64 unidades (b).
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec4 uArea;    // x, y, largura e altura da imagem na tela
uniform float uTime;
uniform float uUnit;   // pontos por unidade (1/360 da largura)
uniform float uKind;
uniform float uHorizon;
uniform vec4 uGlint;   // cor e força do brilho da água
uniform vec4 uFoot;    // de onde vem a cor da névoa (frações); o fôlego da queda (s) e a pressa dos fios
uniform float uWind;
uniform sampler2D uImage;
uniform sampler2D uMap;

out vec4 fragColor;

vec4 im(vec2 uv) { return texture(uImage, clamp(uv, vec2(0.001), vec2(0.999))); }

// O mapa, sem que uma metade vaze na outra.
vec4 where(vec2 uv) { return texture(uMap, vec2(clamp(uv.x, 0.003, 0.997) * 0.5, uv.y)); }
vec3 course(vec2 uv) { return (texture(uMap, vec2(0.5 + clamp(uv.x, 0.003, 0.997) * 0.5, uv.y)).rgb - vec3(0.50196, 0.50196, 0.0)) * vec3(320.0, 320.0, 64.0); }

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

float cloud(vec2 p) { return noise(p) * 0.55 + noise(p * 2.1 + 7.3) * 0.30 + noise(p * 4.3 + 1.7) * 0.15; }

// Ondas largas e baixas, comprimidas pela distância (as mesmas dos lagos).
float waves(vec2 p, float t) {
  return (noise(vec2(p.x * 0.35 + t * 0.30, p.y - t * 0.55)) + noise(vec2(p.x * 0.55 - t * 0.42, p.y * 1.9 + t * 0.38)) * 0.55 + noise(vec2(p.x * 1.3 + t * 0.7, p.y * 4.1 - t * 0.9)) * 0.22) / 1.77 - 0.5;
}

// Duas cópias da imagem que andam com a água e se revezam sem emenda: [a] é a volta de uma
// (0 a 1), e a outra vem meia volta depois.
//
// Na praia, [v] em unidades por segundo: nada de arrastar o barco, a planta ou o que fica
// fora da imagem; onde nenhuma cópia serve, fica [still].
float open(vec2 uv) { return smoothstep(0.03, 0.20, where(uv).g) * smoothstep(0.0, 0.06, uv.x) * smoothstep(1.0, 0.94, uv.x); }

vec4 wash(vec2 uv, vec2 v, vec2 size, float t, float cycle, vec4 still) {
  float a = fract(t / cycle), b = fract(a + 0.5), f = abs(a * 2.0 - 1.0);
  vec2 d = v * cycle / size, ua = uv - d * (a - 0.5), ub = uv - d * (b - 0.5);
  float wa = (1.0 - f) * open(ua), wb = f * open(ub), rest = max(0.25 - wa - wb, 0.0);
  return (im(ua) * wa + im(ub) * wb + still * rest) / (wa + wb + rest);
}

// Na queda, o passo encolhe junto da borda e do pé, para o contorno dela não tremer.
// [shift] atrasa o revezamento e só muda de um fio para o outro, senão a imagem estica.
vec4 pour(vec2 uv, vec2 v, float room, vec2 size, float t, float cycle, float shift) {
  float a = fract(t / cycle + shift), b = fract(a + 0.5);
  vec2 d = v * cycle * min(1.0, room * 1.7 / max(length(v) * cycle, 0.01)) / size;
  return mix(im(uv - d * (a - 0.5)), im(uv - d * (b - 0.5)), abs(a * 2.0 - 1.0));
}

void main() {
  vec2 p = FlutterFragCoord().xy - uArea.xy;
  vec2 uv = p / uArea.zw, q = p / uUnit, size = uArea.zw / uUnit;
  float t = uTime * (0.8 + 0.2 * uWind);
  vec4 w = where(uv);
  if (max(w.r, max(w.g, w.b)) < 0.012) {
    fragColor = vec4(0.0);
    return;
  }

  if (uKind > 2.5) {
    // Rajadas largas que cruzam o campo; as hastes de perto vergam mais.
    // Ao longe elas ficam baixas e largas, sem virar riscos de pé junto do horizonte.
    float deep = max(q.y - uHorizon / uUnit, 0.0), near = clamp(deep / 180.0, 0.0, 1.0);
    vec2 g = vec2(q.x - 180.0, 60.0) * 2.6 / (deep + 14.0);
    float gust = cloud(vec2(g.x * 0.9 - t * 0.55, g.y * 0.8 + t * 0.10)), sway = sin(t * 2.3 + g.x * 5.0 + g.y * 7.0 + noise(q * 0.21) * 5.0);
    float bend = (0.35 + 1.5 * smoothstep(0.40, 0.78, gust)) * uWind;
    vec2 off = vec2(sway * 0.55 + (gust - 0.45) * 2.2, abs(sway) * 0.16) * bend * mix(0.35, 1.9, near);
    float keep = smoothstep(0.35, 0.85, where(uv + off / size).b);
    vec4 c = mix(im(uv), im(uv + off / size), keep);
    // O avesso das folhas aparece onde a rajada passa.
    c.rgb *= 1.0 + 0.16 * (smoothstep(0.42, 0.80, gust) - 0.30) * w.b;
    fragColor = c * smoothstep(0.02, 0.5, w.b);
    return;
  }

  // Distância até quem olha: 0 no horizonte, 1 perto.
  float k = clamp((p.y - uHorizon) / (uArea.z * 0.24), 0.0, 4.0), kn = min(k, 1.0), z = -log(k + 0.06) * 60.0;
  vec3 run = course(uv);
  vec2 v = run.xy;
  vec4 c = im(uv);
  if (w.r > 0.02) {
    vec2 o = vec2(q.x * mix(0.30, 0.075, kn), z * 0.32);
    float a = waves(o, t), b = waves(o + vec2(3.7, 1.9), t);
    // Onde a água já corre (espuma, ondas), a ondulação quase não mexe nela.
    float calm = 1.0 - 0.80 * smoothstep(0.03, 0.30, w.g);
    vec2 to = uv + vec2(a * mix(1.4, 6.0, kn), b * mix(0.8, 3.6, kn)) * calm / size;
    // A onda não puxa a margem, a pedra nem a ponte para dentro d'água.
    c = mix(c, im(to), smoothstep(0.55, 0.95, where(to).r));
    float spark = smoothstep(0.08, 0.26, a) * smoothstep(0.70, 0.96, noise(vec2(q.x * mix(0.55, 0.16, kn) + t * 0.35, z * 1.6 - t * 1.4))) * smoothstep(0.02, 0.16, k);
    c.rgb += uGlint.rgb * uGlint.a * spark * 0.34 * c.a * w.r * calm;
  }
  float cover = smoothstep(0.02, 0.5, max(w.r, w.g));

  if (uKind > 1.5) {
    // As ondas andam para a areia, crescem e se desfazem; a renda da beira vai e volta.
    float go = smoothstep(0.04, 0.35, w.g);
    vec4 s = wash(uv + v * 0.16 * sin(t * 0.85 - (1.0 - w.g) * 3.0) / size, v * 0.30, size, t, 3.0, c);
    c = mix(c, s, go * smoothstep(0.30, 0.75, max(w.r, w.g)));
    fragColor = c * cover;
    return;
  }

  // Água que cai: os fios correm, e riscos mais claros passam por eles.
  float fall = smoothstep(0.26, 0.72, w.g), speed = length(v);
  if (fall > 0.0 && speed > 1.0) {
    // Os fios são quase de pé: a coluna diz de que fio se trata.
    vec4 s = pour(uv, v, run.z, size, t, uFoot.z, noise(vec2(q.x * 0.21, 3.0)) * 1.4);
    vec2 f = vec2(q.x, q.y - t * uFoot.w);
    float streak = noise(vec2(f.x * 0.80, f.y * 0.080)) * 0.6 + noise(vec2(f.x * 1.9 + 5.0, f.y * 0.17)) * 0.4;
    float white = smoothstep(0.30, 0.75, dot(s.rgb, vec3(0.3, 0.5, 0.2)));
    s.rgb *= 1.0 + (streak - 0.5) * mix(0.14, 0.40, white);
    c = mix(c, s, fall);
  }
  fragColor = c * cover;
  // Névoa que se ergue do pé da queda.
  if (w.b > 0.012) {
    vec3 m = (im(uFoot.xy + vec2(-0.014, 0.0)) + im(uFoot.xy + vec2(0.014, 0.0)) + im(uFoot.xy + vec2(0.0, -0.007)) + im(uFoot.xy + vec2(0.0, 0.007))).rgb * 0.25;
    float n = cloud(q * vec2(0.030, 0.040) + vec2(t * 0.055, t * 0.30)) * 0.62 + cloud(q * vec2(0.055, 0.070) + vec2(-t * 0.11, t * 0.46)) * 0.38;
    float a = clamp(w.b * smoothstep(0.30, 0.74, n) * 0.78, 0.0, 0.85);
    fragColor = vec4(min(m * 1.05, vec3(1.0)) * a, a) + fragColor * (1.0 - a);
  }
}
