import 'dart:math' as math;

/// Estilo das mensagens durante a corrida.
enum CoachStyle { energetic, gentle, trainer, mixed, discreet, off }

extension CoachStyleX on CoachStyle {
  String get key => name;
  String get label => switch (this) {
        CoachStyle.energetic => 'Energético',
        CoachStyle.gentle => 'Acolhedor',
        CoachStyle.trainer => 'Treinador',
        CoachStyle.mixed => 'Aleatório',
        CoachStyle.discreet => 'Discreto (só números)',
        CoachStyle.off => 'Desligado',
      };
  String get hint => switch (this) {
        CoachStyle.energetic => 'Frases animadas de incentivo',
        CoachStyle.gentle => 'Frases calmas, no seu ritmo',
        CoachStyle.trainer => 'Incentivo com dicas de postura, respiração e passada',
        CoachStyle.mixed => 'Mistura energético, acolhedor e treinador a cada frase',
        CoachStyle.discreet => 'Só tempo, distância e ritmo',
        CoachStyle.off => 'Nenhuma frase',
      };
  bool get speaksPhrases =>
      this == CoachStyle.energetic || this == CoachStyle.gentle || this == CoachStyle.trainer || this == CoachStyle.mixed;

  static CoachStyle parse(String? s) =>
      CoachStyle.values.firstWhere((e) => e.name == s, orElse: () => CoachStyle.energetic);
}

/// Momentos em que o PACE pode incentivar o corredor.
enum CoachMoment {
  start,
  firstKm,
  everyFewKm,
  q25,
  q50,
  q75,
  lastStretch,
  goalReached,
  resume,
  faster,
  finish,
  race,
  // Contexto do treino (escolhidos no início, no lugar da frase comum).
  early,
  night,
  rain,
  hot,
  cold,
  streak,
  // Durante o treino.
  nearLongest,
  newLongest,
  strongFinish,
}

/// Clima na hora do treino, para as frases de contexto.
enum CoachWeather { none, rain, hot, cold }

/// Frases por momento e estilo (curtas, para ouvir no meio do esforço).
/// Todas são gravadas com a voz da Francisca (tool/vozes/gerar.py lê este arquivo).
class CoachPhrases {
  static const Map<CoachMoment, List<String>> energetic = {
    CoachMoment.start: [
      'Vamos começar! Você consegue!',
      'Bora! Esse treino é seu!',
      'Vamos lá! Um passo de cada vez.',
      'Hora de brilhar! Bora correr!',
      'Tênis no chão, cabeça no objetivo. Vamos!',
      'Mais um treino para a conta. Bora!',
    ],
    CoachMoment.firstKm: [
      'Excelente começo! Continue assim!',
      'Primeiro quilômetro feito. Muito bem!',
      'Aquecimento feito. Agora é com você!',
      'Primeiro quilômetro no bolso!',
    ],
    CoachMoment.everyFewKm: [
      'Você está indo muito bem!',
      'Continue, você está no caminho certo!',
      'Confie no seu ritmo. Você consegue!',
      'Você é mais forte do que imagina.',
      'Seu esforço está fazendo a diferença.',
      'Mantenha o foco. Você está indo muito bem!',
      'Mais um passo, mais uma conquista!',
      'Você está evoluindo!',
      'Força! Está dando certo!',
      'O esforço de agora será o orgulho de depois.',
      'Você está escrevendo sua história, um quilômetro por vez.',
      'Cada passo te deixa mais forte!',
      'Você não chegou até aqui para parar agora!',
      'Ritmo constante, mente forte!',
      'Isso é disciplina em movimento!',
      'Seu corpo agradece cada quilômetro!',
      'Corra com o coração!',
      'Ninguém faz esse treino por você. E você está fazendo!',
      'Sinta o vento e siga em frente!',
      'Você está mais perto do que ontem!',
      'Bora, que o treino está lindo!',
      'Quem treina assim, chega longe!',
      'A vontade de parar passa. O orgulho fica!',
    ],
    CoachMoment.q25: [
      'Você está indo muito bem!',
      'Um quarto do caminho. Continue assim!',
      'Primeiro quarto concluído. Bora para o próximo!',
    ],
    CoachMoment.q50: [
      'Metade do caminho! Olha só até onde você chegou!',
      'Metade feita. Você está fazendo acontecer!',
      'Metade já foi! Agora é só manter!',
    ],
    CoachMoment.q75: [
      'Falta pouco! Você está quase lá!',
      'Continue firme, está quase lá!',
      'Três quartos feitos! A reta final está chegando!',
    ],
    CoachMoment.lastStretch: [
      'Só mais um pouquinho. Você consegue!',
      'Você chegou até aqui. Termine com orgulho!',
      'Mais alguns passos e essa conquista será sua!',
      'Agora é tudo ou nada. Vai!',
      'Esvazie o tanque! Você consegue!',
    ],
    CoachMoment.goalReached: [
      'Você conseguiu! Mais uma conquista para sua história!',
      'Meta concluída! Orgulhe-se do que fez hoje!',
      'Meta batida! Que orgulho!',
      'Missão cumprida! Você é demais!',
    ],
    CoachMoment.resume: [
      'Respire fundo. Bora continuar!',
      'De volta ao ritmo. Você consegue!',
      'Pausa feita, energia renovada. Vamos!',
    ],
    CoachMoment.faster: [
      'Seu ritmo está ótimo!',
      'Que ritmo! Você está mandando muito bem!',
      'Acelerou bonito! Continue assim!',
      'Que perna! Ritmo forte!',
    ],
    CoachMoment.finish: [
      'Você começou. Você continuou. E terminou!',
      'Excelente trabalho! Mais uma corrida para a conta.',
      'Termine sabendo que deu o seu melhor!',
      'Treino concluído com sucesso! Parabéns!',
      'Hoje você venceu! Até a próxima!',
    ],
    CoachMoment.race: [
      'Imagine a sensação de cruzar a linha de chegada!',
      'A linha de chegada está cada vez mais perto!',
      'É dia de prova! Corra com estratégia e coração!',
      'Cada passo te aproxima da medalha!',
    ],
    CoachMoment.early: [
      'Correr antes do sol nascer é para poucos!',
      'Enquanto o mundo dorme, você treina. Isso é atitude!',
    ],
    CoachMoment.night: [
      'Fechando o dia com chave de ouro!',
      'Treino noturno: o dia termina com vitória!',
    ],
    CoachMoment.rain: [
      'Chuva não para quem tem objetivo! Cuidado com o piso.',
      'Correr na chuva também é treino de cabeça. Bora!',
    ],
    CoachMoment.hot: [
      'Dia quente! Hidrate-se e respeite seu corpo.',
      'Calor forte: ritmo inteligente hoje!',
    ],
    CoachMoment.cold: [
      'Friozinho bom para correr! Bora aquecer!',
      'Frio lá fora, fogo no treino!',
    ],
    CoachMoment.streak: [
      'Mais uma semana na sequência. Isso é constância!',
      'Sua sequência de semanas continua firme!',
    ],
    CoachMoment.nearLongest: [
      'Mais um pouco e esta será sua corrida mais longa!',
      'Seu recorde de distância está logo ali!',
    ],
    CoachMoment.newLongest: [
      'Agora sim! Esta já é sua corrida mais longa!',
      'Novo recorde de distância! Que dia!',
    ],
    CoachMoment.strongFinish: [
      'Terminando mais forte do que começou. Isso é técnica!',
      'Acelerando no final! Que treino!',
    ],
  };

  static const Map<CoachMoment, List<String>> gentle = {
    CoachMoment.start: [
      'Vamos começar, no seu tempo.',
      'Bom treino. Respire e aproveite.',
      'Começando com calma. Aproveite o caminho.',
      'Um treino de cada vez, um passo de cada vez.',
    ],
    CoachMoment.firstKm: [
      'Bom começo. Siga assim, com calma.',
      'Primeiro quilômetro feito. Tudo no seu ritmo.',
      'Corpo aquecido. Siga no seu ritmo.',
    ],
    CoachMoment.everyFewKm: [
      'Confie no seu ritmo.',
      'Um passo de cada vez, sem pressa.',
      'Você está indo bem.',
      'Respire fundo e siga tranquilo.',
      'Cada quilômetro conta.',
      'Não importa a velocidade. Importa continuar.',
      'Esse momento é seu. Aproveite cada passo.',
      'Faça por você, no seu tempo.',
      'Solte os ombros e respire.',
      'Você está cuidando de si. Isso é bonito.',
      'Sem comparação. Só você e o caminho.',
      'Respire fundo e sinta o momento.',
      'Devagar também se vai longe.',
      'Seu ritmo é o ritmo certo.',
      'Escute seu corpo. Ele sabe o caminho.',
      'Siga em frente, com leveza.',
    ],
    CoachMoment.q25: ['Um quarto do caminho. Siga no seu ritmo.', 'Um quarto feito. Tudo bem por aqui.'],
    CoachMoment.q50: ['Metade do caminho. Você está indo bem.', 'Metade do caminho. Respire e siga.'],
    CoachMoment.q75: ['Falta pouco. Continue tranquilo.', 'Três quartos feitos. Com calma até o fim.'],
    CoachMoment.lastStretch: [
      'Só mais um pouco. Aproveite esses últimos passos.',
      'Últimos passos. Aproveite essa sensação.',
    ],
    CoachMoment.goalReached: [
      'Meta concluída. Que bom treino!',
      'Você conseguiu. Aproveite a sensação.',
      'Meta cumprida, com carinho por você.',
    ],
    CoachMoment.resume: ['Retomando com calma.', 'Respire e volte no seu ritmo.'],
    CoachMoment.faster: ['Ritmo bonito. Siga assim.', 'Leve e mais rápido. Que bom.'],
    CoachMoment.finish: [
      'Treino concluído. Cuide-se e hidrate-se.',
      'Mais uma corrida feita. Parabéns pelo cuidado com você.',
      'Treino feito. Respire e se alongue.',
    ],
    CoachMoment.race: ['A chegada está perto. Aproveite.', 'Corra a sua prova, no seu ritmo.'],
    CoachMoment.early: ['Bom dia. Que bonito começar o dia assim.'],
    CoachMoment.night: ['Treino da noite. Uma ótima forma de fechar o dia.'],
    CoachMoment.rain: ['Chuva no caminho. Passos firmes e atenção ao piso.'],
    CoachMoment.hot: ['Está quente. Vá com calma e beba água.'],
    CoachMoment.cold: ['Está frio. Comece devagar e deixe o corpo aquecer.'],
    CoachMoment.streak: ['Mais uma semana cuidando de você. Que bom.'],
    CoachMoment.nearLongest: ['Falta pouco para a sua corrida mais longa. Com calma.'],
    CoachMoment.newLongest: ['Esta já é sua corrida mais longa. Que conquista.'],
    CoachMoment.strongFinish: ['Terminando mais leve do que começou. Muito bem.'],
  };

  static const Map<CoachMoment, List<String>> trainer = {
    CoachMoment.start: [
      'Comece leve. Os primeiros minutos são de aquecimento.',
      'Postura alta, olhar à frente. Bom treino!',
      'Comece mais devagar do que gostaria. Você agradece no final.',
    ],
    CoachMoment.firstKm: [
      'Primeiro quilômetro feito. Agora encontre seu ritmo.',
      'Aquecido? Solte os braços e siga firme.',
    ],
    CoachMoment.everyFewKm: [
      'Ombros soltos, braços leves.',
      'Respire pelo nariz e solte pela boca.',
      'Passos curtos e rápidos gastam menos energia.',
      'Olhar à frente, não para o chão.',
      'Pise abaixo do corpo, não lá na frente.',
      'Mãos relaxadas, sem apertar.',
      'Cotovelos perto do corpo, em noventa graus.',
      'Contraia levemente o abdômen. Ele estabiliza a passada.',
      'Se der para conversar, o ritmo está bom para treino leve.',
      'Subida: encurte a passada e use os braços.',
      'Descida: deixe a gravidade ajudar, sem frear.',
      'Mantenha a cadência constante.',
      'Relaxe o rosto e a mandíbula.',
      'Tronco levemente inclinado para frente, a partir do tornozelo.',
    ],
    CoachMoment.q25: ['Um quarto feito. Confira a respiração.'],
    CoachMoment.q50: ['Metade. Se sobrar energia, a segunda metade pode ser mais rápida.'],
    CoachMoment.q75: ['Três quartos. Mantenha a técnica mesmo com o cansaço.'],
    CoachMoment.lastStretch: [
      'Reta final. Braços mais fortes puxam as pernas.',
      'Agora pode soltar o ritmo, se o corpo deixar.',
    ],
    CoachMoment.goalReached: ['Meta cumprida. Treino bem executado!'],
    CoachMoment.resume: ['Retome devagar e volte ao ritmo aos poucos.'],
    CoachMoment.faster: ['Ritmo subiu. Veja se a respiração acompanha.', 'Mais rápido e com controle. Ótimo!'],
    CoachMoment.finish: [
      'Treino feito. Caminhe alguns minutos antes de parar.',
      'Fim de treino. Hidrate-se e alongue as pernas.',
    ],
    CoachMoment.race: ['Dia de prova: não saia rápido demais.', 'Na prova, guarde energia para o final.'],
    CoachMoment.early: ['Corpo frio de manhã: aqueça com calma antes de acelerar.'],
    CoachMoment.night: ['À noite, prefira ruas iluminadas e roupa clara.'],
    CoachMoment.rain: ['Piso molhado: passadas mais curtas e cuidado nas curvas.'],
    CoachMoment.hot: ['Calor: reduza o ritmo e beba água aos poucos.'],
    CoachMoment.cold: ['Frio: os primeiros minutos são mais lentos mesmo. É normal.'],
    CoachMoment.streak: ['Constância é o que mais faz evoluir. Mais uma semana!'],
    CoachMoment.nearLongest: ['Distância nova chegando. Mantenha o ritmo confortável.'],
    CoachMoment.newLongest: ['Nova distância máxima! Seu corpo está se adaptando. Ótimo!'],
    CoachMoment.strongFinish: ['Segunda metade mais rápida que a primeira. Execução perfeita!'],
  };

  /// Todos os bancos (para conferir que tudo está gravado).
  static const all = [energetic, gentle, trainer];

  /// Total de frases diferentes.
  static int get count => {for (final m in all) for (final l in m.values) ...l}.length;

  /// Frases do Guará para a abertura do app e o resultado da corrida.
  static const daily = [
    'Seu ritmo, sua jornada, sua conquista.',
    'Hoje é mais um dia para superar seus limites.',
    'Não importa a velocidade. Importa não parar de evoluir.',
    'Você está escrevendo sua própria história, um quilômetro por vez.',
    'O importante não é chegar primeiro, é continuar avançando.',
    'Cada quilômetro percorrido é uma prova da sua dedicação.',
    'O seu único concorrente é quem você era ontem.',
    'Constância vence pressa.',
  ];

  static const resultTitles = ['Mandou bem!', 'Excelente trabalho!', 'Mais uma conquista!', 'Você conseguiu!'];
  static const resultLines = [
    'Termine sabendo que deu o seu melhor.',
    'Cada corrida é uma conquista pessoal.',
    'Você está mais perto do seu objetivo do que ontem.',
    'O resultado vem de pequenas escolhas como essa.',
    'Orgulhe-se do que fez hoje.',
  ];
}

/// Decide quando e o que falar durante a corrida.
///  - no máximo uma frase por km e nunca duas em menos de 60 s;
///  - a mesma frase não se repete na mesma corrida, e as usadas nas últimas
///    corridas ([recent]) só voltam depois que as outras forem ouvidas;
///  - percentuais (25/50/75/90%) só com meta de distância ou tempo;
///  - corrida livre: 1º km e depois a cada 2 km;
///  - no início, uma frase do momento (madrugada, noite, chuva, calor, frio,
///    semanas seguidas) quando houver; durante, recorde de distância à vista e
///    segunda metade mais rápida.
class Coach {
  final CoachStyle style;
  final bool hasGoal;
  final bool isRace;

  /// Hora local do início (frases de madrugada e noite).
  final DateTime? startedAt;
  final CoachWeather weather;

  /// Semanas seguidas com treino antes de hoje (frase de sequência a partir de 2).
  final int streakWeeks;

  /// Maior distância já feita neste esporte, em metros (0 = sem histórico).
  final double longestM;

  /// Frases ouvidas nas últimas corridas.
  final Set<String> recent;

  final math.Random _rnd;
  final _used = <String>{};
  final _firedPct = <int>{};
  double? _lastSpokeMov;
  int _lastKmSpoken = -1;
  bool _nearSaid = false;
  bool _newSaid = false;
  bool _strongSaid = false;

  Coach({
    required this.style,
    this.hasGoal = false,
    this.isRace = false,
    this.startedAt,
    this.weather = CoachWeather.none,
    this.streakWeeks = 0,
    this.longestM = 0,
    Set<String>? recent,
    math.Random? random,
  })  : recent = recent ?? const {},
        _rnd = random ?? math.Random();

  static const minGapSec = 60.0;

  /// Frases ditas nesta corrida (para guardar como "recentes").
  Set<String> get used => Set.unmodifiable(_used);

  /// O que já foi dito, para não repetir se o app for reaberto no meio do treino.
  Map<String, Object?> toJson() => {
        'used': [..._used],
        'pct': [..._firedPct],
        'spoke': _lastSpokeMov,
        'km': _lastKmSpoken,
        'near': _nearSaid,
        'new': _newSaid,
        'strong': _strongSaid,
      };

  void restore(Object? json) {
    if (json is! Map) return;
    _used.addAll([for (final e in (json['used'] as List? ?? const [])) '$e']);
    _firedPct.addAll([for (final e in (json['pct'] as List? ?? const [])) (e as num).toInt()]);
    _lastSpokeMov = (json['spoke'] as num?)?.toDouble();
    _lastKmSpoken = (json['km'] as num?)?.toInt() ?? -1;
    _nearSaid = json['near'] == true;
    _newSaid = json['new'] == true;
    _strongSaid = json['strong'] == true;
  }

  List<String> _list(CoachMoment m) {
    switch (style) {
      case CoachStyle.gentle:
        return CoachPhrases.gentle[m] ?? const [];
      case CoachStyle.trainer:
        return CoachPhrases.trainer[m] ?? const [];
      case CoachStyle.mixed:
        // Sorteia o estilo a cada frase; se o sorteado não tiver frase livre, usa os outros.
        final order = [...CoachPhrases.all]..shuffle(_rnd);
        for (final bank in order) {
          final l = bank[m] ?? const <String>[];
          if (l.any((p) => !_used.contains(p))) return l;
        }
        return const [];
      default:
        return CoachPhrases.energetic[m] ?? const [];
    }
  }

  String? _pick(CoachMoment m, double mov, {bool force = false}) {
    if (!style.speaksPhrases) return null;
    if (!force && _lastSpokeMov != null && mov - _lastSpokeMov! < minGapSec) return null;
    final free = _list(m).where((p) => !_used.contains(p)).toList();
    if (free.isEmpty) return null;
    final fresh = free.where((p) => !recent.contains(p)).toList();
    final from = fresh.isNotEmpty ? fresh : free;
    final p = from[_rnd.nextInt(from.length)];
    _used.add(p);
    _lastSpokeMov = mov;
    return p;
  }

  /// O que torna este treino especial, em ordem de prioridade.
  List<CoachMoment> get _context {
    final out = <CoachMoment>[];
    if (weather == CoachWeather.rain) out.add(CoachMoment.rain);
    if (weather == CoachWeather.hot) out.add(CoachMoment.hot);
    if (weather == CoachWeather.cold) out.add(CoachMoment.cold);
    final h = startedAt?.hour;
    if (h != null && h < 6) out.add(CoachMoment.early);
    if (h != null && h >= 19) out.add(CoachMoment.night);
    if (streakWeeks >= 2) out.add(CoachMoment.streak);
    return out;
  }

  /// Frase de início: às vezes uma do momento (chuva, madrugada…), senão uma comum.
  String? onStart() {
    final ctx = _context;
    // Avisos de clima sempre; o resto, em metade dos treinos (para não ficar previsível).
    if (ctx.isNotEmpty) {
      final first = ctx.first;
      final weatherNote = first == CoachMoment.rain || first == CoachMoment.hot || first == CoachMoment.cold;
      if (weatherNote || _rnd.nextBool()) {
        final p = _pick(weatherNote ? first : ctx[_rnd.nextInt(ctx.length)], 0, force: true);
        if (p != null) return p;
      }
    }
    return _pick(CoachMoment.start, 0, force: true);
  }

  String? onResume(double mov) => _pick(CoachMoment.resume, mov);

  /// Distância atual: avisa quando o recorde de distância está perto e quando é batido.
  String? onDistance(double distM, double mov) {
    if (longestM < 3000) return null;
    if (!_newSaid && distM > longestM + 20) {
      _newSaid = true;
      _nearSaid = true;
      return _pick(CoachMoment.newLongest, mov, force: true);
    }
    if (!_nearSaid && distM >= longestM - 500 && distM < longestM) {
      _nearSaid = true;
      return _pick(CoachMoment.nearLongest, mov);
    }
    return null;
  }

  /// Ao completar o km [km]. [splitSec] é o tempo deste km e [avgPrevSec] a
  /// média dos kms anteriores (nulo no 1º km). [splits] (opcional): todos os kms
  /// até aqui, para notar a segunda metade mais rápida.
  /// [every]: avisos a cada N km — com N ≥ 2 a frase vem em todo aviso.
  String? onKm(int km, double mov, {required double splitSec, double? avgPrevSec, int every = 1, List<double>? splits}) {
    if (_lastKmSpoken == km) return null;
    String? p;
    if (km == every) {
      p = _pick(CoachMoment.firstKm, mov);
    } else if (!_strongSaid && splits != null && splits.length >= 4 && _secondHalfFaster(splits)) {
      _strongSaid = true;
      p = _pick(CoachMoment.strongFinish, mov);
    } else if (!hasGoal && (every > 1 || km.isOdd)) {
      final faster = avgPrevSec != null && splitSec < avgPrevSec * 0.97;
      p = _pick(faster ? CoachMoment.faster : CoachMoment.everyFewKm, mov);
    }
    if (p != null) _lastKmSpoken = km;
    return p;
  }

  /// Os 2 últimos kms bem mais rápidos que a média da primeira metade.
  static bool _secondHalfFaster(List<double> s) {
    final half = s.length ~/ 2;
    final first = s.take(half).fold<double>(0, (t, x) => t + x) / half;
    final last2 = (s[s.length - 1] + s[s.length - 2]) / 2;
    return last2 < first * 0.97;
  }

  /// Progresso da meta (0..1). Fala em 25, 50, 75 e 90%.
  String? onProgress(double progress, double mov) {
    if (!hasGoal) return null;
    for (final (pct, m) in [
      (90, isRace ? CoachMoment.race : CoachMoment.lastStretch),
      (75, CoachMoment.q75),
      (50, CoachMoment.q50),
      (25, CoachMoment.q25),
    ]) {
      if (progress * 100 >= pct && !_firedPct.contains(pct)) {
        // Marca este e os anteriores, para não falar marcos atrasados em sequência.
        _firedPct.addAll([25, 50, 75, 90].where((x) => x <= pct));
        return _pick(m, mov, force: pct == 90);
      }
    }
    return null;
  }

  String? onGoalReached(double mov) => _pick(CoachMoment.goalReached, mov, force: true);

  String? onFinish(double mov) => _pick(CoachMoment.finish, mov, force: true);
}
