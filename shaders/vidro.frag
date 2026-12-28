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
uniform vec4 uEdge;    // cor da grossura do vidro na luz de agora; a = força do tom na folha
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

// A paisagem desfocada num ponto da tela.
vec3 behind(vec2 at) {
  vec2 uv = (at + uTilt * vec2(16.0, 12.0) - uView.xy) / uView.zw;
  return texture(uBack, clamp(uv, vec2(0.004), vec2(0.996))).rgb;
}

// O branco do vidro com a cor do que está atrás: só o tom passa, então o texto
// por cima lê bem a qualquer hora, até de noite.
vec3 milk(vec3 b, float tone, float shade) {
  float m = max(b.r, max(b.g, b.b));
  vec3 lost = (vec3(m) - b) / (m + 0.32);
  // Cor muito viva não pesa mais que as outras.
  lost /= 1.0 + 0.8 * max(lost.r, max(lost.g, lost.b));
  float dim = 1.0 - dot(b, vec3(0.30, 0.59, 0.11));
  return -lost * tone - vec3(0.95, 0.72, 0.80) * dim * shade;
}

// Vidro leitoso das folhas e das páginas. Nunca escurece a ponto de atrapalhar a
// leitura: o texto mais claro do app ainda tem contraste de 4,5 por 1 sobre ele.
vec3 paper(vec3 b) {
  vec3 f = vec3(0.984, 0.988, 0.986) + milk(b, uEdge.a, 0.055);
  return f + max(0.0, 0.893 - dot(f, vec3(0.24, 0.69, 0.07)));
}

// Reflexo em diagonal, preso à tela (continua de uma peça para a outra): uma
// faixa fina e, logo depois, uma larga que começa seca e some devagar.
float ray(vec2 at) {
  float s = dot(at, vec2(0.87, 0.50)) - (uScreen.x * 0.42 + uScreen.y * 0.20 + uTilt.x * 70.0);
  return 0.030 * (smoothstep(0.0, 1.5, s) * smoothstep(130.0, 0.0, s) + 0.55 * smoothstep(-24.0, -22.5, s) * smoothstep(-13.0, -14.5, s));
}

// Página (6): só o vidro leitoso, de ponta a ponta. Névoa (7): o mesmo, sumindo
// de radius até thick, para o que rola se perder debaixo do título.
vec4 page(vec2 p, vec2 at, float g) {
  float a = 1.0;
  if (uKind.x > 6.5) {
    float t = clamp((p.y - uShape.y) / (uShape.x - uShape.y), 0.0, 1.0);
    a = t * t * (3.0 - 2.0 * t) * uKind.w;
  }
  return vec4((paper(behind(at)) + ray(at) + g) * a, a);
}

// O corpo de uma placa: branco (ou noite), a cor dela e um pouco do que está atrás.
vec3 slab(vec3 b, float v, float tiny, float night, float smoked) {
  float t = v * v * (3.0 - 2.0 * v), power = uKind.y;
  vec3 body = mix(mix(vec3(1.0), vec3(0.975, 0.980, 0.978), t), mix(vec3(0.090, 0.180, 0.146), vec3(0.050, 0.110, 0.088), t), night);
  body = mix(body, uTint.rgb, uTint.a);
  vec3 f = body + mix(milk(b, mix(0.15, 0.10, tiny) * power, 0.018), b * mix(0.06, 0.10, smoked) * power, night);
  // Solta sobre o cenário (avisos e trilhos do Correr): deixa ver a paisagem
  // desfocada, com o mesmo tratamento que a barra dá ao que passa atrás dela.
  if (uKind.x > 4.5 && uKind.w > 0.995 && night < 0.5) {
    vec3 clear = 0.549 + vec3(dot(b, vec3(0.64, -0.14, -0.05)), dot(b, vec3(-0.08, 0.58, -0.05)), dot(b, vec3(-0.08, -0.14, 0.67)));
    f = mix(clear, f, 0.70);
  }
  return f;
}

// Nos cartões o reflexo escorrega um pouco quando a lista rola.
float slide(vec2 p, vec2 at) {
  return ray(vec2(at.x, p.y + uScreen.y * 0.40 - (uAt.y - uScreen.y * 0.4) * 0.30));
}

vec4 piece(vec2 p, vec2 at, float g) {
  float radius = uShape.x, thick = uShape.y, bevel = uShape.z, px = uShape.w;
  float kind = uKind.x, power = uKind.y, night = min(uKind.z, 1.0), smoked = max(uKind.z - 1.0, 0.0), cover = uKind.w;
  bool well = kind > 0.5 && kind < 1.5, gem = kind > 1.5 && kind < 2.5, sheet = kind > 2.5 && kind < 3.5, small = kind > 3.5 && kind < 4.5;
  float tiny = small ? 1.0 : 0.0;
  vec2 half_ = uSize * 0.5, c = p - half_;
  float r = min(radius, min(half_.x, half_.y));
  float d = box(c, half_, r);
  float v = clamp(p.y / uSize.y, 0.0, 1.0);
  vec4 o = vec4(0.0);

  if (!well && !gem && (sheet ? p.y > 72.0 && d < -2.0 : d < (night > 0.5 ? -64.0 : -26.0))) {
    // ---- o miolo de cartões e folhas, que é quase tudo o que se vê, sai por um
    // caminho curto: longe da beirada não há chanfro, brilho nem sombra
    vec3 b = behind(at);
    vec3 f = sheet ? paper(b) + ray(at) : slab(b, v, tiny, night, smoked) + (small ? 0.0 : slide(p, at) * mix(1.0, 0.85, night));
    return vec4(f + g, 1.0) * cover;
  }

  float inside = clamp(0.5 - d / px, 0.0, 1.0);
  float e = max(-d, 0.0); // distância até a borda, por dentro

  if (well) {
    // ---- poço: um rebaixo no vidro (trilhos, campos)
    vec2 n = outward(c, half_, r);
    float top = max(-n.y, 0.0), low = max(n.y, 0.0), side = abs(n.x);
    float day = 0.055 + 0.15 * exp(-e / 4.5) * (top + 0.35 * side) + 0.11 * exp(-e / 1.3) * (top + 0.4 * side);
    float dark = clamp(mix(0.34, 0.24, v) + 0.42 * exp(-e / 5.0) * (top + 0.35 * side) + 0.22 * exp(-e / 1.6) * (top + 0.5 * side), 0.0, 0.85);
    float a = mix(day, dark, night);
    // A sombra do rebaixo puxa para a cor de quem o pinta (senão fica encardida).
    vec3 shadow = mix(vec3(0.04, 0.16, 0.13), uTint.rgb * 0.62, clamp(uTint.a * 6.0, 0.0, 0.85));
    o = vec4(uTint.rgb * uTint.a * (1.0 - a) + shadow * a * (1.0 - night), a + uTint.a * (1.0 - a));
    // Lábio de luz embaixo: a quina do rebaixo pega a claridade.
    float line = exp(-sq((e - 0.6 * px) / (0.9 * px)));
    float lip = line * mix(0.95 * low + 0.30 * side, 0.20 * low + 0.05 * side, night);
    o = mix(o, vec4(1.0), lip * (1.0 - night));
    o.rgb += vec3(0.90, 1.0, 0.96) * lip * night;
    return (o + vec4(vec3(g), 0.0)) * inside;
  }

  // A grossura: a mesma forma, um pouco mais para baixo.
  vec2 drop = vec2(0.0, thick);
  float dT = box(c - drop, half_, r);
  float wall = clamp(0.5 - dT / px, 0.0, 1.0);
  float tw = clamp(d / max(d - dT, 1e-3), 0.0, 1.0);

  // A luz vem de cima, do lado em que o sol está.
  vec3 L = normalize(vec3(uSun.a * 0.55 + uTilt.x * 0.9, -0.80 + uTilt.y * 0.7, 0.62));

  if (gem) {
    // ---- gema: cor própria, levemente convexa; a luz entra por cima e se junta
    // embaixo, como numa bala de vidro
    vec3 tint = uTint.rgb;
    // O volume usa um contorno mais redondo que o da peça: sem isso, barras de
    // cantos pequenos ganham um vinco em cada quina.
    vec2 n = outward(c, half_, r), soft = outward(c, half_, min(half_.x, half_.y));
    if (inside < 1.0) {
      float shadow = 0.46 * pow(smoothstep(13.0, -6.0, box(c - vec2(0.0, thick + 5.0), half_ - vec2(3.0), r)), 1.3);
      vec3 halo = tint * 0.34 * mix(0.55, 1.0, night) * pow(smoothstep(18.0, -8.0, box(c - vec2(0.0, thick + 7.0), half_ - 6.0, r)), 1.5) * power;
      float hm = max(halo.r, max(halo.g, halo.b));
      o = vec4(halo, max(shadow * mix(0.42, 1.0, night), hm * (1.0 - night)));
      o = mix(o, vec4(tint * mix(0.76, 0.50, tw), 1.0), wall);
    }
    vec3 f = mix(tint + (1.0 - tint) * 0.22, tint * 0.96, smoothstep(0.0, 0.75, v));
    f += (tint * 0.45 + 0.10) * 0.55 * exp(-e / (bevel * 0.9)) * sq(max(soft.y, 0.0)) * (1.0 - tint * 0.6);
    float lit = max(dot(n, normalize(L.xy)), 0.0), wash = max(dot(soft, normalize(L.xy)), 0.0);
    f += (1.0 - f) * 0.66 * exp(-sq((e - 0.75 * px) / px)) * lit * lit;
    f += (1.0 - f) * 0.16 * exp(-e / (bevel * 0.7)) * wash;
    return mix(o, vec4(f, 1.0), inside) * cover + vec4(vec3(g), 0.0) * max(inside, wall);
  }

  // ---- placa (cartões), folha (o painel grande), botão e flutuante (barra)
  float leave = 0.35 + 0.65 * exp(-sq((p.x / uSize.x - 0.5 + 0.16 * uSun.a - uTilt.x * 0.3) / 0.34)); // por onde a luz sai
  vec3 edge = uEdge.rgb;

  if (inside < 1.0) {
    if (sheet) {
      // A folha faz sombra na paisagem acima dela.
      float s = 0.30 * pow(smoothstep(26.0, -10.0, d), 1.6) + 0.16 * smoothstep(5.0, -2.0, d);
      o = vec4(vec3(0.01, 0.05, 0.05) * s, s);
    } else {
      float soft = mix(30.0, 14.0, tiny);
      float far = smoothstep(soft, -14.0, box(c - vec2(0.0, thick + mix(15.0, 5.0, tiny)), half_ - vec2(mix(5.0, 2.0, tiny), mix(4.0, 2.0, tiny)), r));
      float near = smoothstep(6.0, -2.0, box(c - vec2(0.0, thick + 2.5), half_ - vec2(0.5), r));
      // A luz que atravessou a peça e caiu logo abaixo dela.
      float fall = c.y > 0.0 && dT < 32.0 ? exp(-max(dT, 0.0) / 7.0) * smoothstep(-0.2, 1.0, outward(c - drop, half_, r).y) * leave * power : 0.0;
      float s = 0.18 * pow(far, 1.4) + 0.10 * near;
      vec4 day = vec4(vec3(0.05, 0.13, 0.12) * s, s) + vec4(mix(edge, uSun.rgb, 0.35), 1.0) * 0.16 * fall;
      // Na página clara a sombra do vidro escuro é leve, como a das outras peças.
      vec4 dark = mix(vec4(edge * 0.16 * fall, clamp(0.50 * pow(far, 1.5) + 0.34 * near, 0.0, 0.9)), vec4(vec3(0.02, 0.09, 0.07) * s * 1.35, s * 1.35), smoked);
      o = mix(day, dark, night);

      if (wall > 0.0) {
        vec3 wd = mix(mix(edge, vec3(1.0), 0.46), edge * 0.80, pow(tw, 0.8)) + 0.10 * leave * uSun.rgb;
        vec3 wn = mix(edge * 0.62, edge * mix(0.20, 0.30, smoked), pow(tw, 0.7)) * (0.40 + 0.95 * leave) * power;
        wn += mix(edge, vec3(1.0), 0.5) * 0.35 * leave * exp(-sq(d / (0.9 * px)));
        o = mix(o, vec4(mix(wd, wn, night), 1.0), wall);
      }
    }
  }

  if (inside > 0.0) {
    vec2 n = outward(c, half_, r);
    float alto = sheet ? smoothstep(71.0, 40.0, p.y) : 1.0; // na folha, o chanfro é só do alto
    float x = (1.0 - clamp(e / bevel, 0.0, 1.0)) * alto; // chanfro: um quarto de círculo na beirada
    vec3 N = vec3(n * x, sqrt(max(1.0 - x * x, 0.0)));
    vec3 b = behind(at - N.xy * 46.0); // o chanfro entorta o que está atrás
    vec3 f = sheet ? paper(b) : slab(b, v, tiny, night, smoked);

    // A beirada da folha é vidro limpo: um lábio curvo em que a paisagem aparece,
    // com um fio de luz por dentro, onde começa o leitoso.
    if (sheet) {
      float up = smoothstep(0.0, 0.70, -n.y); // some na curva dos cantos
      float lip = 1.0 - smoothstep(bevel - 1.5, bevel + 1.5, e);
      f -= vec3(0.10, 0.07, 0.075) * exp(-max(e - bevel, 0.0) / 9.0) * up;
      f = mix(f, mix(mix(b, edge, 0.42), vec3(1.0), 0.22 + 0.26 * x), lip * up);
      f = mix(f, vec3(1.0), 0.62 * exp(-sq((e - bevel - 0.4) / 0.9)) * up);
    }

    float to = dot(n, normalize(L.xy));
    float b1 = x > 0.0 ? pow(max(dot(N, normalize(L + vec3(0.0, 0.0, 1.0))), 0.0), 90.0) * x : 0.0;
    float line = exp(-sq((e - 0.55 * px) / (0.85 * px))) * alto;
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
    o = mix(o, vec4(f, 1.0) * cover, inside);
  }
  return o + vec4(vec3(g), 0.0) * max(inside, sheet ? 0.0 : wall);
}

void main() {
  vec2 p = FlutterFragCoord().xy, at = uAt + p;
  float g = grain(p / uShape.w);
  fragColor = uKind.x > 5.5 ? page(p, at, g) : piece(p, at, g);
}
