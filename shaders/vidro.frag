#version 460 core

// O vidro do PACE: uma lâmina clara e grossa entre você e a paisagem. Cada peça
// é desenhada de uma vez: a sombra, a luz que atravessa e cai embaixo, a
// grossura (a borda de baixo), a face, o chanfro que entorta o que está atrás e
// o reflexo que corre pela tela inteira.
//
// A cor não é inventada: vem da paisagem desfocada (uBack), parada atrás de tudo.
// Quando a lista rola, cada peça passa por ela e muda de tom.
//
// Medidas em dp; (0,0) é o canto da peça. A saída já vem multiplicada pelo alfa.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;    // tamanho da peça
uniform vec2 uAt;      // onde ela está na tela
uniform vec2 uScreen;  // tamanho da tela
uniform vec2 uTilt;    // inclinação do celular, de -1 a 1
uniform vec4 uShape;   // cantos, grossura, largura do chanfro, 1 pixel em dp
uniform vec4 uKind;    // tipo, força da luz, noite (0 não, 1 sim, 2 vidro escuro em página clara), quanto a face cobre
uniform vec4 uTint;    // cor da peça; o alfa diz quanto ela pinta o vidro
uniform vec4 uView;    // onde a paisagem desfocada está na tela: x, y, largura, altura
uniform vec4 uEdge;    // cor da grossura do vidro na luz de agora
uniform vec4 uSun;     // cor da luz de agora; a = de que lado ela vem (-1 a 1)
uniform sampler2D uBack;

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

// Grão finíssimo: tira as faixas dos degradês.
float grain(vec2 p) {
  return (fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.0;
}

// A imagem de trás tem duas metades: a paisagem desfocada e, ao lado, a mesma já
// leitosa (Backdrop.milky, em backdrop.dart), pronta para folhas, páginas e cartões.
vec2 spot(vec2 at) {
  return clamp((at + uTilt * vec2(16.0, 12.0) - uView.xy) / uView.zw, vec2(0.008, 0.004), vec2(0.992, 0.996));
}

vec3 behind(vec2 at) {
  vec2 u = spot(at);
  return texture(uBack, vec2(u.x * 0.5, u.y)).rgb;
}

vec3 paper(vec2 at) {
  vec2 u = spot(at);
  return texture(uBack, vec2(0.5 + u.x * 0.5, u.y)).rgb;
}

// Reflexo em diagonal, preso à tela (continua de uma peça para a outra): uma
// faixa fina e, logo depois, uma larga que começa seca e some devagar.
float ray(vec2 at) {
  float s = dot(at, vec2(0.87, 0.50)) - (uScreen.x * 0.42 + uScreen.y * 0.20 + uTilt.x * 70.0);
  float wide = clamp(s * 0.8, 0.0, 1.0) * clamp(1.0 - s * 0.0085, 0.0, 1.0);
  float thin = clamp((s + 24.0) * 0.8, 0.0, 1.0) * clamp((-13.0 - s) * 0.8, 0.0, 1.0);
  return 0.030 * wide * wide + 0.0165 * thin;
}

// Página (6): só o vidro leitoso, de ponta a ponta. Névoa (7): o mesmo, sumindo
// de radius até thick, para o que rola se perder debaixo do título.
vec4 page(vec2 p, vec2 at, float g) {
  float a = 1.0;
  if (uKind.x > 6.5) {
    float t = clamp((p.y - uShape.y) / (uShape.x - uShape.y), 0.0, 1.0);
    a = t * t * (3.0 - 2.0 * t) * uKind.w;
  }
  return vec4((paper(at) + ray(at) + g) * a, a);
}

// O corpo de uma placa: branco (ou noite), a cor dela e um pouco do que está atrás.
vec3 slab(vec2 at, float v, float tiny, float night, float smoked) {
  float t = v * v * (3.0 - 2.0 * v), power = uKind.y;
  vec3 f;
  if (night > 0.5) {
    f = mix(mix(vec3(0.090, 0.180, 0.146), vec3(0.050, 0.110, 0.088), t), uTint.rgb, uTint.a);
    f += behind(at) * mix(0.06, 0.10, smoked) * power;
  } else {
    // Do leitoso das folhas, só um terço do tom.
    f = mix(mix(vec3(1.0), vec3(0.975, 0.980, 0.978), t), uTint.rgb, uTint.a);
    f += (paper(at) - vec3(0.984, 0.988, 0.986)) * mix(0.37, 0.25, tiny) * power;
    // Solta sobre o cenário (avisos e trilhos do Correr): deixa ver a paisagem
    // desfocada, com o mesmo tratamento que a barra dá ao que passa atrás dela.
    if (uKind.x > 4.5 && uKind.w > 0.995) {
      vec3 b = behind(at);
      vec3 clear = 0.549 + vec3(dot(b, vec3(0.64, -0.14, -0.05)), dot(b, vec3(-0.08, 0.58, -0.05)), dot(b, vec3(-0.08, -0.14, 0.67)));
      f = mix(clear, f, 0.70);
    }
  }
  return f;
}

// Nos cartões o reflexo escorrega um pouco quando a lista rola.
float slide(vec2 p, vec2 at) {
  return ray(vec2(at.x, p.y + uScreen.y * 0.40 - (uAt.y - uScreen.y * 0.4) * 0.30));
}

// Poço: um rebaixo no vidro (trilhos, campos).
vec4 dent(vec2 c, vec2 half_, float r, float d, float v, float g) {
  float px = uShape.w, night = min(uKind.z, 1.0), e = max(-d, 0.0);
  vec2 n = outward(c, half_, r);
  float top = max(-n.y, 0.0), low = max(n.y, 0.0), side = abs(n.x);
  float day = 0.055 + 0.15 * exp(-e / 4.5) * (top + 0.35 * side) + 0.11 * exp(-e / 1.3) * (top + 0.4 * side);
  float dark = clamp(mix(0.34, 0.24, v) + 0.42 * exp(-e / 5.0) * (top + 0.35 * side) + 0.22 * exp(-e / 1.6) * (top + 0.5 * side), 0.0, 0.85);
  float a = mix(day, dark, night);
  // A sombra do rebaixo puxa para a cor de quem o pinta (senão fica encardida).
  vec3 shadow = mix(vec3(0.04, 0.16, 0.13), uTint.rgb * 0.62, clamp(uTint.a * 6.0, 0.0, 0.85));
  vec4 o = vec4(uTint.rgb * uTint.a * (1.0 - a) + shadow * a * (1.0 - night), a + uTint.a * (1.0 - a));
  // Lábio de luz embaixo: a quina do rebaixo pega a claridade.
  float line = exp(-sq((e - 0.6 * px) / (0.9 * px)));
  float lip = line * mix(0.95 * low + 0.30 * side, 0.20 * low + 0.05 * side, night);
  o = mix(o, vec4(1.0), lip * (1.0 - night));
  o.rgb += vec3(0.90, 1.0, 0.96) * lip * night;
  return (o + vec4(vec3(g), 0.0)) * clamp(0.5 - d / px, 0.0, 1.0);
}

// A luz vem de cima, do lado em que o sol está.
vec3 lamp() { return normalize(vec3(uSun.a * 0.55 + uTilt.x * 0.9, -0.80 + uTilt.y * 0.7, 0.62)); }

// Gema: cor própria, levemente convexa; a luz entra por cima e se junta embaixo,
// como numa bala de vidro.
vec4 stone(vec2 c, vec2 half_, float r, float d, float v, float g) {
  float thick = uShape.y, bevel = uShape.z, px = uShape.w, power = uKind.y, night = min(uKind.z, 1.0), e = max(-d, 0.0);
  float inside = clamp(0.5 - d / px, 0.0, 1.0);
  float dT = box(c - vec2(0.0, thick), half_, r), wall = clamp(0.5 - dT / px, 0.0, 1.0);
  vec3 tint = uTint.rgb;
  vec4 o = vec4(0.0);
  if (inside < 1.0) {
    float shadow = 0.46 * pow(smoothstep(13.0, -6.0, box(c - vec2(0.0, thick + 5.0), half_ - vec2(3.0), r)), 1.3);
    vec3 halo = tint * 0.34 * mix(0.55, 1.0, night) * pow(smoothstep(18.0, -8.0, box(c - vec2(0.0, thick + 7.0), half_ - 6.0, r)), 1.5) * power;
    float hm = max(halo.r, max(halo.g, halo.b));
    o = vec4(halo, max(shadow * mix(0.42, 1.0, night), hm * (1.0 - night)));
    float tw = clamp(d / max(d - dT, 1e-3), 0.0, 1.0);
    o = mix(o, vec4(tint * mix(0.76, 0.50, tw), 1.0), wall);
  }
  if (inside > 0.0) {
    // O volume usa um contorno mais redondo que o da peça: sem isso, barras de
    // cantos pequenos ganham um vinco em cada quina.
    vec2 n = outward(c, half_, r), soft = outward(c, half_, min(half_.x, half_.y)), L = normalize(lamp().xy);
    vec3 f = mix(tint + (1.0 - tint) * 0.22, tint * 0.96, smoothstep(0.0, 0.75, v));
    f += (tint * 0.45 + 0.10) * 0.55 * exp(-e / (bevel * 0.9)) * sq(max(soft.y, 0.0)) * (1.0 - tint * 0.6);
    f += (1.0 - f) * 0.66 * exp(-sq((e - 0.75 * px) / px)) * sq(max(dot(n, L), 0.0));
    f += (1.0 - f) * 0.16 * exp(-e / (bevel * 0.7)) * max(dot(soft, L), 0.0);
    o = mix(o, vec4(f, 1.0), inside);
  }
  return o * uKind.w + vec4(vec3(g), 0.0) * max(inside, wall);
}

// O que fica fora da face de uma placa: a sombra, a luz que atravessou e a
// grossura. [leave] diz por onde a luz sai.
vec4 around(vec2 c, vec2 half_, float r, float d, float tiny, float night, float smoked, float leave) {
  float thick = uShape.y, px = uShape.w, power = uKind.y, dT = box(c - vec2(0.0, thick), half_, r);
  vec3 edge = uEdge.rgb;
  float far = smoothstep(mix(30.0, 14.0, tiny), -14.0, box(c - vec2(0.0, thick + mix(15.0, 5.0, tiny)), half_ - vec2(mix(5.0, 2.0, tiny), mix(4.0, 2.0, tiny)), r));
  float near = smoothstep(6.0, -2.0, box(c - vec2(0.0, thick + 2.5), half_ - vec2(0.5), r));
  float s = 0.18 * pow(far, 1.4) + 0.10 * near, fall = 0.0;
  if (c.y > 0.0 && dT < 32.0) fall = exp(-max(dT, 0.0) / 7.0) * smoothstep(-0.2, 1.0, outward(c - vec2(0.0, thick), half_, r).y) * leave * power;
  vec4 day = vec4(vec3(0.05, 0.13, 0.12) * s, s) + vec4(mix(edge, uSun.rgb, 0.35), 1.0) * 0.16 * fall;
  // Na página clara a sombra do vidro escuro é leve, como a das outras peças.
  vec4 dark = mix(vec4(edge * 0.16 * fall, clamp(0.50 * pow(far, 1.5) + 0.34 * near, 0.0, 0.9)), vec4(vec3(0.02, 0.09, 0.07) * s * 1.35, s * 1.35), smoked);
  vec4 o = mix(day, dark, night);
  float wall = clamp(0.5 - dT / px, 0.0, 1.0);
  if (wall > 0.0) {
    float tw = clamp(d / max(d - dT, 1e-3), 0.0, 1.0);
    vec3 wd = mix(mix(edge, vec3(1.0), 0.46), edge * 0.80, pow(tw, 0.8)) + 0.10 * leave * uSun.rgb;
    vec3 wn = mix(edge * 0.62, edge * mix(0.20, 0.30, smoked), pow(tw, 0.7)) * (0.40 + 0.95 * leave) * power;
    wn += mix(edge, vec3(1.0), 0.5) * 0.35 * leave * exp(-sq(d / (0.9 * px)));
    o = mix(o, vec4(mix(wd, wn, night), 1.0), wall);
  }
  return o;
}

// Placa (cartões), folha (o painel grande), botão e flutuante (barra), perto da
// beirada: o chanfro entorta o que está atrás e a quina brilha.
vec4 plate(vec2 p, vec2 at, vec2 c, vec2 half_, float r, float d, float v, float g, bool sheet, bool small) {
  float bevel = uShape.z, px = uShape.w, power = uKind.y, night = min(uKind.z, 1.0), smoked = max(uKind.z - 1.0, 0.0);
  float tiny = small ? 1.0 : 0.0, e = max(-d, 0.0), inside = clamp(0.5 - d / px, 0.0, 1.0), solid = inside;
  float leave = 0.35 + 0.65 * exp(-sq((p.x / uSize.x - 0.5 + 0.16 * uSun.a - uTilt.x * 0.3) / 0.34)); // por onde a luz sai
  vec3 edge = uEdge.rgb;
  vec4 o = vec4(0.0);

  if (inside < 1.0) {
    if (sheet) {
      // A folha faz sombra na paisagem acima dela.
      float s = 0.30 * pow(smoothstep(26.0, -10.0, d), 1.6) + 0.16 * smoothstep(5.0, -2.0, d);
      o = vec4(vec3(0.01, 0.05, 0.05) * s, s);
    } else {
      o = around(c, half_, r, d, tiny, night, smoked, leave);
      solid = max(inside, clamp(0.5 - box(c - vec2(0.0, uShape.y), half_, r) / px, 0.0, 1.0));
    }
  }

  if (inside > 0.0) {
    vec2 n = outward(c, half_, r);
    vec3 L = lamp();
    float high = sheet ? smoothstep(71.0, 40.0, p.y) : 1.0; // na folha, o chanfro é só do alto
    float x = (1.0 - clamp(e / bevel, 0.0, 1.0)) * high; // chanfro: um quarto de círculo na beirada
    vec3 N = vec3(n * x, sqrt(max(1.0 - x * x, 0.0)));
    vec2 bent = at - N.xy * 46.0;
    vec3 f;

    if (sheet) {
      // A beirada da folha é vidro limpo: um lábio curvo em que a paisagem aparece,
      // com um fio de luz por dentro, onde começa o leitoso.
      f = paper(bent);
      float up = smoothstep(0.0, 0.70, -n.y); // some na curva dos cantos
      float lip = 1.0 - smoothstep(bevel - 1.5, bevel + 1.5, e);
      f -= vec3(0.10, 0.07, 0.075) * exp(-max(e - bevel, 0.0) / 9.0) * up;
      f = mix(f, mix(mix(behind(bent), edge, 0.42), vec3(1.0), 0.22 + 0.26 * x), lip * up);
      f = mix(f, vec3(1.0), 0.62 * exp(-sq((e - bevel - 0.4) / 0.9)) * up);
    } else {
      f = slab(bent, v, tiny, night, smoked);
    }

    float to = dot(n, normalize(L.xy)), b1 = 0.0;
    if (x > 0.0) b1 = pow(max(dot(N, normalize(L + vec3(0.0, 0.0, 1.0))), 0.0), 90.0) * x;
    float line = exp(-sq((e - 0.55 * px) / (0.85 * px))) * high;
    float top = max(-n.y, 0.0) * (0.55 + 0.45 * exp(-sq((p.x / uSize.x - 0.5 - 0.22 * uSun.a - uTilt.x * 0.4) / 0.36)));
    if (night > 0.5) {
      f += vec3(0.80, 0.95, 0.88) * 0.085 * exp(-e / 13.0) * max(to, 0.0);
      f += edge * 0.060 * exp(-e / 10.0) * max(-to, 0.0) * leave;
      f += vec3(1.0, 1.0, 0.97) * b1 * 0.55 * power;
      f += vec3(0.85, 0.95, 0.90) * sq(x * x) * (0.05 + 0.20 * max(to, 0.0));
      f += vec3(1.0) * line * (0.10 + 0.34 * top);
    } else {
      // A beirada escurece de leve (é ela que desenha o vidro no branco) e a
      // quina brilha.
      if (!sheet) f -= (vec3(1.0) - edge * 0.55) * (0.105 * exp(-e / 5.0) * max(-to, 0.0) + 0.030 * exp(-e / 7.0));
      f = mix(f, vec3(1.0), clamp(b1 * 0.9 + line * (0.35 + 0.65 * top), 0.0, 1.0));
    }

    if (sheet) {
      f += ray(at);
    } else if (!small) {
      f += slide(p, at) * mix(1.0, 0.85, night);
    }
    o = mix(o, vec4(f, 1.0) * uKind.w, inside);
  }
  return o + vec4(vec3(g), 0.0) * solid;
}

vec4 piece(vec2 p, vec2 at, float g) {
  float kind = uKind.x, night = min(uKind.z, 1.0);
  bool well = kind > 0.5 && kind < 1.5, gem = kind > 1.5 && kind < 2.5, sheet = kind > 2.5 && kind < 3.5, small = kind > 3.5 && kind < 4.5;
  vec2 half_ = uSize * 0.5, c = p - half_;
  float r = min(uShape.x, min(half_.x, half_.y)), d = box(c, half_, r), v = clamp(p.y / uSize.y, 0.0, 1.0);
  vec4 o;
  // Sem "return" no meio: assim a placa de vídeo pula de verdade o que não usa.
  if (well) {
    o = dent(c, half_, r, d, v, g);
  } else if (gem) {
    o = stone(c, half_, r, d, v, g);
  } else if (sheet && p.y > 72.0 && d < -2.0) {
    // O miolo de folhas e cartões, que é quase tudo o que se vê, vai por um caminho
    // curto: longe da beirada não há chanfro, brilho nem sombra.
    o = vec4(paper(at) + ray(at) + g, 1.0) * uKind.w;
  } else if (!sheet && d < (night > 0.5 ? -64.0 : -26.0)) {
    vec3 f = slab(at, v, small ? 1.0 : 0.0, night, max(uKind.z - 1.0, 0.0));
    if (!small) f += slide(p, at) * mix(1.0, 0.85, night);
    o = vec4(f + g, 1.0) * uKind.w;
  } else {
    o = plate(p, at, c, half_, r, d, v, g, sheet, small);
  }
  return o;
}

void main() {
  vec2 p = FlutterFragCoord().xy, at = uAt + p;
  float g = grain(p / uShape.w);
  if (uKind.x > 5.5) {
    fragColor = page(p, at, g);
  } else {
    fragColor = piece(p, at, g);
  }
}
