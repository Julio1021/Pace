#version 460 core

// O vidro translúcido do PACE: dá para ver a paisagem de verdade através dele. O
// miolo de cada peça é quase só um véu escuro por cima do que já está na tela; a
// beirada é uma lente redonda, que entorta uma foto da paisagem; a quina acende do
// lado da luz e a grossura brilha embaixo.
//
// A letra é branca. O quanto o véu escurece em cada ponto vem pronto em uBack
// (Backdrop.veiled, em backdrop.dart): só o preciso para ela ler bem ali.
//
// Medidas em dp; (0,0) é o canto da peça. A saída já vem multiplicada pelo alfa, e
// o que passa do alfa é luz somada. O vidro fosco está em vidro.frag.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;    // tamanho da peça
uniform vec2 uAt;      // onde ela está na tela
uniform vec2 uScreen;  // tamanho da tela
uniform vec2 uTilt;    // inclinação do celular, de -1 a 1
uniform vec4 uShape;   // cantos, grossura, largura do chanfro, 1 pixel em dp
uniform vec4 uKind;    // tipo, força da luz, o que há atrás (0 a paisagem, 1 outra tela, 2 uma janela), quanto a face cobre
uniform vec4 uTint;    // cor da peça; o alfa diz quanto ela pinta o vidro
uniform vec4 uView;    // onde a paisagem está na tela: x, y, largura, altura
uniform vec4 uEdge;    // cor da grossura do vidro na luz de agora
uniform vec4 uSun;     // cor da luz de agora; a = de que lado ela vem (-1 a 1)
uniform vec4 uDeep;    // o escuro do vidro nesta hora; a = 1 com a foto nítida
uniform sampler2D uBack;   // a paisagem desfocada e, ao lado, o véu
uniform sampler2D uSharp;  // a paisagem nítida

out vec4 fragColor;

float box(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - r;
}

// Direção para fora na borda mais próxima.
vec2 outward(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  vec2 s = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
  if (q.x > 0.0 && q.y > 0.0) return s * normalize(q + vec2(1e-4));
  return q.x > q.y ? vec2(s.x, 0.0) : vec2(0.0, s.y);
}

float sq(float x) { return x * x; }
float luma(vec3 c) { return dot(c, vec3(0.30, 0.59, 0.11)); }

// Grão finíssimo: tira as faixas dos degradês.
float grain(vec2 p) {
  return (fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.0;
}

vec2 spot(vec2 at) { return clamp((at - uView.xy) / uView.zw, vec2(0.008, 0.004), vec2(0.992, 0.996)); }

vec3 behind(vec2 at) {
  vec2 u = spot(at);
  return texture(uBack, vec2(u.x * 0.5, u.y)).rgb;
}

vec4 veil(vec2 at) {
  vec2 u = spot(at);
  return texture(uBack, vec2(0.5 + u.x * 0.5, u.y));
}

// Sem a foto (ainda não chegou), a desfocada.
vec3 sharp(vec2 at) { return uDeep.a < 0.5 ? behind(at) : texture(uSharp, spot(at)).rgb; }

// Reflexo em diagonal, preso à tela (continua de uma peça para a outra): uma
// faixa fina e, logo depois, uma larga que começa seca e some devagar.
float ray(vec2 at) {
  float s = dot(at, vec2(0.87, 0.50)) - (uScreen.x * 0.42 + uScreen.y * 0.20 + uTilt.x * 70.0);
  float wide = clamp(s * 0.8, 0.0, 1.0) * clamp(1.0 - s * 0.0085, 0.0, 1.0);
  float thin = clamp((s + 24.0) * 0.8, 0.0, 1.0) * clamp((-13.0 - s) * 0.8, 0.0, 1.0);
  return 0.044 * wide * wide + 0.026 * thin;
}

// Nos cartões o reflexo escorrega um pouco quando a lista rola.
float slide(vec2 p, vec2 at) {
  return ray(vec2(at.x, p.y + uScreen.y * 0.40 - (uAt.y - uScreen.y * 0.4) * 0.30));
}

// Página (6): o véu, de ponta a ponta. Névoa (7): a paisagem outra vez, por cima do
// que rola, para ele se perder nela debaixo do título (desfocada onde a cena também
// passa por ali com o que está escrito nela).
vec4 page(vec2 p, vec2 at, float g) {
  vec4 v = veil(at);
  float light = ray(at) + g;
  if (uKind.x < 6.5) return vec4(v.rgb + light, v.a);
  float t = clamp((p.y - uShape.y) / (uShape.x - uShape.y), 0.0, 1.0);
  float a = t * t * (3.0 - 2.0 * t) * uKind.w;
  vec3 land = uKind.z > 0.5 ? behind(at) : sharp(at);
  return vec4((land * (1.0 - v.a) + v.rgb + light) * a, a);
}

// A luz vem de cima, do lado em que o sol está.
vec3 lamp() { return normalize(vec3(uSun.a * 0.55 + uTilt.x * 0.9, -0.80 + uTilt.y * 0.7, 0.62)); }

// Poço: um rebaixo no vidro (trilhos, campos).
vec4 dent(vec2 c, vec2 half_, float r, float d, float v, float g) {
  float px = uShape.w, e = max(-d, 0.0);
  vec2 n = outward(c, half_, r);
  float top = max(-n.y, 0.0), low = max(n.y, 0.0), side = abs(n.x);
  float a = clamp(mix(0.34, 0.27, v) + 0.27 * exp(-e / 3.6) * (top + 0.35 * side) + 0.16 * exp(-e / 1.3) * (top + 0.4 * side), 0.0, 0.85);
  vec3 dark = mix(uDeep.rgb * 0.55, uTint.rgb * 0.30, clamp(uTint.a * 5.0, 0.0, 0.8));
  vec4 o = vec4(uTint.rgb * uTint.a * (1.0 - a) + dark * a, a + uTint.a * (1.0 - a));
  // Lábio de luz embaixo: a quina do rebaixo pega a claridade.
  float line = exp(-sq((e - 0.6 * px) / (0.9 * px)));
  o.rgb += mix(vec3(1.0), uSun.rgb, 0.25) * line * (0.07 + 0.42 * low + 0.12 * side);
  return (o + vec4(vec3(g), 0.0)) * clamp(0.5 - d / px, 0.0, 1.0);
}

// Gema: cor própria, levemente convexa; a luz entra por cima e se junta embaixo,
// como numa bala de vidro.
vec4 stone(vec2 c, vec2 half_, float r, float d, float v, float g) {
  float thick = uShape.y, bevel = uShape.z, px = uShape.w, power = uKind.y, e = max(-d, 0.0);
  float inside = clamp(0.5 - d / px, 0.0, 1.0);
  float dT = box(c - vec2(0.0, thick), half_, r), wall = clamp(0.5 - dT / px, 0.0, 1.0);
  vec3 tint = uTint.rgb;
  vec4 o = vec4(0.0);
  if (inside < 1.0) {
    float shadow = 0.46 * pow(smoothstep(13.0, -6.0, box(c - vec2(0.0, thick + 5.0), half_ - vec2(3.0), r)), 1.3);
    // A luz atravessa a pedra e cai colorida logo abaixo dela.
    vec3 halo = tint * 0.30 * pow(smoothstep(18.0, -8.0, box(c - vec2(0.0, thick + 7.0), half_ - 6.0, r)), 1.5) * power;
    o = vec4(halo, shadow * 0.80);
    float tw = clamp(d / max(d - dT, 1e-3), 0.0, 1.0);
    o = mix(o, vec4(tint * mix(0.76, 0.50, tw), 1.0), wall);
  }
  if (inside > 0.0) {
    vec2 n = outward(c, half_, r), soft = outward(c, half_, min(half_.x, half_.y)), L = normalize(lamp().xy);
    vec3 f = mix(tint + (1.0 - tint) * 0.24, tint * 0.97, smoothstep(0.0, 0.75, v));
    f += (tint * 0.45 + 0.10) * 0.55 * exp(-e / (bevel * 0.9)) * sq(max(soft.y, 0.0)) * (1.0 - tint * 0.6);
    f += (1.0 - f) * 0.74 * exp(-sq((e - 0.75 * px) / px)) * sq(max(dot(n, L), 0.0));
    f += (1.0 - f) * 0.17 * exp(-e / (bevel * 0.7)) * max(dot(soft, L), 0.0);
    o = mix(o, vec4(f, 1.0), inside);
  }
  return o * uKind.w + vec4(vec3(g), 0.0) * max(inside, wall);
}

// O que fica fora da face: a sombra, a luz que atravessou e a grossura. [leave] diz
// por onde a luz sai.
vec4 around(vec2 c, vec2 half_, float r, float d, float tiny, float leave) {
  float thick = uShape.y, px = uShape.w, power = uKind.y, dT = box(c - vec2(0.0, thick), half_, r);
  vec3 edge = uEdge.rgb;
  float far = smoothstep(mix(30.0, 14.0, tiny), -14.0, box(c - vec2(0.0, thick + mix(13.0, 5.0, tiny)), half_ - vec2(mix(5.0, 2.0, tiny), mix(4.0, 2.0, tiny)), r));
  float near = smoothstep(6.0, -2.0, box(c - vec2(0.0, thick + 2.0), half_ - vec2(0.5), r));
  float s = mix(0.34, 0.26, tiny) * pow(far, 1.4) + 0.15 * near, fall = 0.0;
  if (c.y > 0.0 && dT < 30.0) fall = exp(-max(dT, 0.0) / 6.5) * smoothstep(-0.2, 1.0, outward(c - vec2(0.0, thick), half_, r).y) * leave * min(power, 1.4);
  vec4 o = vec4(uDeep.rgb * 0.30 * s, s) + vec4(mix(edge, uSun.rgb, 0.45) * 0.15 * fall, 0.0);
  float wall = clamp(0.5 - dT / px, 0.0, 1.0);
  if (wall > 0.0) {
    float tw = clamp(d / max(d - dT, 1e-3), 0.0, 1.0);
    vec3 w = mix(mix(edge, vec3(1.0), 0.70), mix(uDeep.rgb, edge, 0.34), pow(tw, 0.70)) + 0.12 * leave * uSun.rgb * (1.0 - tw);
    o = mix(o, vec4(w * 0.86, 0.86), wall);
  }
  return o;
}

// Placa (cartões), folha (o painel grande), botão e flutuante (barra).
vec4 plate(vec2 p, vec2 at, vec2 c, vec2 half_, float r, float d, float v, float g, bool sheet, bool small, bool loose) {
  float px = uShape.w, power = uKind.y, over = uKind.z, e = max(-d, 0.0), inside = clamp(0.5 - d / px, 0.0, 1.0);
  float bevel = uShape.z * (sheet ? 1.9 : (loose ? 0.95 : 1.5)), tiny = small ? 1.0 : 0.0;
  vec4 o = vec4(0.0);

  if (inside < 1.0) {
    if (sheet) {
      // A folha faz sombra na paisagem acima dela.
      float s = 0.30 * pow(smoothstep(26.0, -10.0, d), 1.6) + 0.16 * smoothstep(5.0, -2.0, d);
      o = vec4(vec3(0.01, 0.05, 0.05) * s, s);
    } else {
      float leave = 0.35 + 0.65 * exp(-sq((p.x / uSize.x - 0.5 + 0.16 * uSun.a - uTilt.x * 0.3) / 0.34));
      o = around(c, half_, r, d, tiny, leave);
    }
  }

  if (inside > 0.0) {
    vec4 cover = veil(at), f;
    float up = sheet ? clamp(1.0 - p.y / 85.0, 0.0, 1.0) : 1.0 - v, more = 0.0;
    if (sheet) {
      // Por cima de outra tela não há paisagem limpa atrás, só ela desfocada.
      f = over > 0.5 ? vec4(uDeep.rgb * 0.34, 0.34) : cover;
      f.rgb += 0.016 + 0.085 * up * up + ray(at);
    } else if (small) {
      f = vec4(uDeep.rgb * 0.42, 0.42);
      f.rgb += (0.062 + 0.072 * up * up) * power + slide(p, at) * 0.8;
    } else {
      // Por cima do véu da folha ou da página, o que ainda falta para o texto do cartão.
      float y = luma(behind(at) * (1.0 - cover.a) + cover.rgb), deep = luma(uDeep.rgb);
      more = over > 0.5 ? (over > 1.5 ? 0.10 : 0.34) : clamp((y - 0.235) / max(y - deep, 0.05), 0.20, 0.80);
      if (loose) more = over > 0.5 ? 0.32 : clamp(cover.a + more * (1.0 - cover.a), 0.30, 0.80);
      f = vec4(uDeep.rgb * more, more);
      f.rgb += (loose ? 0.070 : (over > 1.5 ? 0.050 : 0.020)) + (loose ? 0.050 : 0.045) * up * up * up + slide(p, at) * 0.8;
    }
    f = mix(f, vec4(uTint.rgb, 1.0), uTint.a);

    float high = sheet ? smoothstep(75.0, 30.0, p.y) : 1.0; // na folha, o chanfro é só do alto
    // O miolo, que é quase a peça toda, para por aqui.
    if (e < bevel && high > 0.0) {
      float t = clamp(1.0 - e / bevel, 0.0, 1.0) * high;
      vec2 n = outward(c, half_, r);
      vec3 L = lamp(), sun = mix(vec3(1.0), uSun.rgb, 0.30);
      float face = dot(n, normalize(L.xy));
      // Lente: um quarto de círculo na beirada puxa para dentro o que está atrás, e
      // cada cor entorta um tanto. Por cima de outra tela não há foto do que está
      // atrás: a beirada só fica mais limpa.
      if (over > 0.5 && !small && uTint.a < 0.5) {
        f = mix(f, vec4(uDeep.rgb * 0.14 + 0.030, 0.14), smoothstep(0.0, 0.55, t) * (over > 1.5 ? 0.0 : 0.75));
      } else if (!small && uTint.a < 0.5) {
        vec2 bend = n * (sheet ? 26.0 : (loose ? 13.0 : 15.0)) * (1.0 - sqrt(max(1.0 - t * t, 0.0)));
        vec3 s = vec3(sharp(at - bend * 0.93).r, sharp(at - bend).g, sharp(at - bend * 1.07).b);
        float k = loose ? more : cover.a * 0.72 + more * 0.55;
        s = mix(s, uDeep.rgb, k) + 0.045 + (sheet ? 0.085 * up * up : 0.0);
        f = mix(f, vec4(s, 1.0), smoothstep(0.0, 0.42, t));
      }
      float glow = exp(-e / (bevel * 0.42)) * high;
      f.rgb += sun * glow * (0.13 * max(face, 0.0) + 0.030 + 0.085 * max(-face, 0.0)) * (small ? 0.75 : 1.0);
      // Onde a curva acaba: uma sombra mansa e um fio de luz.
      float lip = sheet ? 1.0 : (small ? 0.0 : (loose ? 0.30 : 0.55));
      f.rgb *= 1.0 - 0.20 * lip * exp(-sq((e - bevel * 0.80) / (bevel * 0.22))) * high;
      f.rgb += sun * lip * exp(-sq((e - bevel * 1.02) / 0.75)) * high * (0.20 * max(face, 0.0) + 0.035);
      // Faísca: a quina que olha para a luz.
      vec3 N = vec3(n * t, sqrt(max(1.0 - t * t, 0.0)));
      f.rgb += uSun.rgb * pow(max(dot(N, normalize(L + vec3(0.0, 0.0, 1.0))), 0.0), 90.0) * t * 0.42 * min(power, 1.2);
      // A quina (a folha vai de ponta a ponta: não tem a dos lados).
      float line = exp(-sq((e - 0.60 * px) / (0.85 * px))) * high;
      float bright = clamp(0.26 + 0.70 * pow(max(face, 0.0), 1.3) + 0.36 * sq(max(-face, 0.0)), 0.0, 1.0);
      f = mix(f, vec4(sun, 1.0), clamp(line * bright, 0.0, 1.0));
    }
    f.rgb += g;
    o = o * (1.0 - inside) + f * inside * uKind.w;
  }
  return o;
}

void main() {
  vec2 p = FlutterFragCoord().xy, at = uAt + p;
  float g = grain(p / uShape.w), kind = uKind.x;
  vec2 half_ = uSize * 0.5, c = p - half_;
  float r = min(uShape.x, min(half_.x, half_.y)), d = box(c, half_, r), v = clamp(p.y / uSize.y, 0.0, 1.0);
  vec4 o;
  // Sem "return" no meio: assim a placa de vídeo pula de verdade o que não usa.
  if (kind > 5.5) {
    o = page(p, at, g);
  } else if (kind > 0.5 && kind < 1.5) {
    o = dent(c, half_, r, d, v, g);
  } else if (kind > 1.5 && kind < 2.5) {
    o = stone(c, half_, r, d, v, g);
  } else if (kind > 2.5 && kind < 3.5 && uKind.z < 0.5 && p.y > 88.0 && d < -2.0) {
    // O miolo da folha, que é quase tudo o que se vê, vai por um caminho curto.
    o = veil(at) + vec4(vec3(0.016 + ray(at) + g), 0.0);
  } else {
    o = plate(p, at, c, half_, r, d, v, g, kind > 2.5 && kind < 3.5, kind > 3.5 && kind < 4.5, kind > 4.5);
  }
  fragColor = o;
}
