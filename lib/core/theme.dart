import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/glass/glass.dart';
import '../ui/glass/pieces.dart';
import 'accent.dart';

export 'accent.dart';

/// Paleta do PACE: a noite (verde quase preto), o papel (cinza-esverdeado claro) e o
/// laranja do pelo do Guará, usado só para correr e marcar "você, agora": posição no
/// caminho, dia de hoje, pausa. O verde do app está em [Greens].
class PaceColors {
  /// A menta da faixa do Guará, para o que é do mundo dele e não muda de cor: placas da
  /// trilha, papel picado. Nas telas, use [Pal] e [Greens].
  static const mint = Color(0xFF12B886);
  static const mintBright = Color(0xFF3DE0AE);
  static const mintInk = Color(0xFF0B7A57);

  /// O que é correr brilha em laranja (Correr, Iniciar, Fazer este treino, pausar); as
  /// outras ações, no verde do app. Sobre os dois, texto da cor da noite (≥ 7:1).
  static const go = Color(0xFFFF7A1F);
  static const goDeep = Color(0xFFD9560B);
  static const onVivid = bgDark;

  /// "Você, agora".
  static const you = Color(0xFFF0690F);
  static const youBright = Color(0xFFFF9C55);

  static const ink = Color(0xFF10201C);
  static const muted = Color(0xFF51645D);
  static const bgLight = Color(0xFFF2F6F4);

  /// Noite: tela ao vivo, maquete do percurso, painéis sobre o céu.
  static const bgDark = Color(0xFF07140F);
  static const cardDark = Color(0xFF10281F);
  static const lineDark = Color(0xFF234237);

  static const red = Color(0xFFD64545);
  static const gold = Color(0xFFFFC53D);

  // Cores usadas só nas medalhas e nos cartões de compartilhar.
  static const violet = Color(0xFF6D4AE0);
  static const orange = Color(0xFFD9580D);
  static const pink = Color(0xFFC2255C);
  static const teal = Color(0xFF0EA5A4);
}

/// Um tom em cada vidro: no papel (fosco), na noite e no translúcido.
typedef Tones = (int day, int night, int clear);

/// Todos os tons de um verde. O limão é bem mais claro que a menta: por cima dele a letra
/// é escura, e o que precisa ser escuro (links no papel, fundo de letra branca) puxa para
/// o verde de folha, para não virar oliva.
@immutable
class Greens {
  final Accent accent;

  // Mudam com o vidro: ver os nomes em [Pal].
  final Tones main, text, soft, mid, step, pale, bar, chosen, gel, gelPale, onGel, track;

  /// Cheio do que é para tocar, com letra da cor da noite (≥ 7:1).
  final Color vivid;

  /// Sobre o escuro: corrida ao vivo, placares, anel da semana, adesivo. O anel da volta
  /// vai dele até [ring].
  final Color bright, ring;

  /// Traço sobre o mapa (≥ 3:1 no branco) e letra no branco (≥ 4,5:1; [darker] para o que
  /// fica sobre um fundo mais escuro que o papel).
  final Color deep, dark, darker;

  /// Fundo de letra branca (≥ 4,5:1).
  final Color fill;

  /// Chapado grande (cartaz, pódio) e o que se escreve por cima dele; [low] é o degrau
  /// mais escuro.
  final Color solid, onSolid, low;

  /// Tarja do número de peito e a letra dela.
  final Color band, onBand;

  /// A montanha do ano, do alto ao pé: na retrospectiva e, em [ridge], na Evolução.
  /// [ground] é o chão do cartão, abaixo dela; [sink], quanto o reflexo dela no lago se
  /// mistura com a água, para não disputar com o texto da folha.
  final (Color, Color) peak, ridge;
  final Color ground;
  final double sink;

  /// Barra de fundo de uma lista, com letra escura por cima.
  final Color wash;

  /// Esforço médio no desenho do treino.
  final Color level;

  /// A pedra verde dos menus.
  final Color leaf;

  /// Do mais lento ao mais rápido: sobre o escuro e, em [rampDay], sobre o papel.
  final List<Color> ramp, rampDay;

  const Greens._({
    required this.accent,
    required this.main,
    required this.text,
    required this.soft,
    required this.mid,
    required this.step,
    required this.pale,
    required this.bar,
    required this.chosen,
    required this.gel,
    required this.gelPale,
    required this.onGel,
    required this.track,
    required this.vivid,
    required this.bright,
    required this.ring,
    required this.deep,
    required this.dark,
    required this.darker,
    required this.fill,
    required this.solid,
    required this.onSolid,
    required this.low,
    required this.band,
    required this.onBand,
    required this.peak,
    required this.ridge,
    required this.ground,
    required this.sink,
    required this.wash,
    required this.level,
    required this.leaf,
    required this.ramp,
    required this.rampDay,
  });

  static Greens of(Accent a) => a == Accent.lime ? lime : mint;

  static const mint = Greens._(
    accent: Accent.mint,
    main: (0xFF12B886, 0xFF3DE0AE, 0xFF22CF98),
    text: (0xFF00714B, 0xFF3DE0AE, 0xFFA8F5D4),
    soft: (0xFFCDF4E5, 0xFF16402F, 0xFF1C5B4D),
    mid: (0xFFA9DEC9, 0xFF1F6A50, 0xFF4FA88C),
    step: (0xFF5ED0A5, 0xFF2BAE82, 0xFF36BE92),
    pale: (0xFFA6DCC7, 0xFF1F6A50, 0xFF62AF97),
    bar: (0xFF0E9F73, 0xFF2FB98C, 0xFF7DEBC3),
    chosen: (0xFF17D79C, 0xFF3DE0AE, 0xFF17D79C),
    gel: (0xFF12B886, 0xFF12B886, 0xFF12B886),
    gelPale: (0xFFA9DEC9, 0xFFA9DEC9, 0xFFA9DEC9),
    onGel: (0xFF10201C, 0xFFF2FAF6, 0xFFFBFFFE),
    track: (0xFF14C790, 0xFF3DE0AE, 0xFF14C790),
    vivid: Color(0xFF17D79C),
    bright: PaceColors.mintBright,
    ring: PaceColors.mint,
    deep: Color(0xFF0E9F73),
    dark: Color(0xFF00714B),
    darker: Color(0xFF005C3C),
    fill: PaceColors.mintInk,
    solid: PaceColors.mint,
    onSolid: Colors.white,
    low: Color(0xFF0F8F69),
    band: PaceColors.mintInk,
    onBand: Colors.white,
    peak: (Color(0xFF4BE8B8), Color(0xFF0B7A57)),
    ridge: (Color(0xFF4BE8B8), Color(0xFF0C8A66)),
    ground: Color(0xFF0B5B43),
    sink: 0,
    wash: Color(0xFFBCE6D5),
    level: Color(0xFF86DBBE),
    leaf: Color(0xFF12B07F),
    ramp: [Color(0xFFFF8A3D), Color(0xFFFFC46B), Color(0xFF8FE3BE), Color(0xFF24CE9A), Color(0xFF0EA377)],
    rampDay: [Color(0xFFFF8A3D), Color(0xFFFFC46B), Color(0xFF8FE3BE), Color(0xFF24CE9A), Color(0xFF0EA377)],
  );

  static const lime = Greens._(
    accent: Accent.lime,
    main: (0xFF7DC71F, 0xFFB4FF52, 0xFFA3F331),
    text: (0xFF326C10, 0xFFB4FF52, 0xFFCFFE8D),
    soft: (0xFFE7F8C8, 0xFF253F14, 0xFF345820),
    mid: (0xFFC5E599, 0xFF416B20, 0xFF7FB04A),
    step: (0xFF9AD454, 0xFF76B331, 0xFF93D63E),
    pale: (0xFFC3E29A, 0xFF416B20, 0xFF7FAB5E),
    bar: (0xFF559B1B, 0xFF89CB3A, 0xFFB9FC5B),
    chosen: (0xFF9EE82E, 0xFFB4FF52, 0xFFA4FC29),
    gel: (0xFF84CC1F, 0xFF8CDB24, 0xFF8CDB24),
    gelPale: (0xFFC9E898, 0xFFC9E898, 0xFFC9E898),
    onGel: (0xFF10201C, 0xFF07140F, 0xFF07140F),
    track: (0xFF8FDC22, 0xFFB4FF52, 0xFF9EFF3C),
    vivid: Color(0xFFA4FC29),
    bright: Color(0xFFB4FF52),
    ring: Color(0xFF7FCF1F),
    deep: Color(0xFF569D1A),
    dark: Color(0xFF346E12),
    darker: Color(0xFF265A0E),
    fill: Color(0xFF3E8315),
    solid: Color(0xFF9EE832),
    onSolid: PaceColors.ink,
    low: Color(0xFF6CB125),
    band: Color(0xFFA4EC33),
    onBand: PaceColors.ink,
    peak: (Color(0xFFBFFA54), Color(0xFF3F8A18)),
    ridge: (Color(0xFFBFFA54), Color(0xFF62AF1D)),
    ground: Color(0xFF357015),
    sink: 0.42,
    wash: Color(0xFFDAF1B2),
    level: Color(0xFFBDEA78),
    leaf: Color(0xFF5BAB27),
    ramp: [Color(0xFFFF8A3D), Color(0xFFFFC04D), Color(0xFFDDE85A), Color(0xFFA9EA2C), Color(0xFF58B818)],
    rampDay: [Color(0xFFF0762A), Color(0xFFEDA52B), Color(0xFFB9C42E), Color(0xFF82BE1F), Color(0xFF3C8412)],
  );
}

/// De que vidro são as peças de uma tela (ver [GlassTone]) e qual é o verde dela.
class PaceLook extends ThemeExtension<PaceLook> {
  final GlassTone tone;
  final Greens greens;
  const PaceLook(this.tone, [this.greens = Greens.mint]);

  @override
  PaceLook copyWith({GlassTone? tone, Greens? greens}) => PaceLook(tone ?? this.tone, greens ?? this.greens);
  @override
  PaceLook lerp(PaceLook? other, double t) => t < 0.5 ? this : other ?? this;
}

/// Cores que mudam entre o vidro fosco (papel, letra escura), a noite e o vidro
/// translúcido (letra clara sobre a paisagem), no verde escolhido.
@immutable
class Pal {
  final GlassTone tone;
  final Greens greens;
  const Pal(this.tone, [this.greens = Greens.mint]);

  static Pal of(BuildContext context) {
    final look = Theme.of(context).extension<PaceLook>();
    return Pal(look?.tone ?? GlassTone.day, look?.greens ?? Greens.mint);
  }

  @override
  bool operator ==(Object other) => other is Pal && other.tone == tone && other.greens == greens;
  @override
  int get hashCode => Object.hash(tone, greens);

  /// Letra clara sobre fundo escuro.
  bool get dark => tone != GlassTone.day;

  /// Vidro translúcido.
  bool get clear => tone == GlassTone.clear;

  Color _c(int day, int night, int clear) => Color(switch (tone) { GlassTone.day => day, GlassTone.clear => clear, _ => night });
  Color _t(Tones t) => _c(t.$1, t.$2, t.$3);

  Color get bg => _c(0xFFF2F6F4, 0xFF07140F, 0xFF0B2830);
  Color get card => _c(0xFFFFFFFF, 0xFF10281F, 0xFF17383F);
  Color get border => _c(0x240B3A2C, 0xFF234237, 0x33FFFFFF);
  Color get ink => _c(0xFF10201C, 0xFFF2FAF6, 0xFFFBFFFE);
  Color get muted => _c(0xFF51645D, 0xFFA9C0B7, 0xFFD6E5E2);

  /// Trilhos, fundos de campo e separações discretas. No claro é uma sombra, para
  /// pegar a cor do vidro que está embaixo; no translúcido, um véu de luz.
  Color get faint => _c(0x1C0B3A2C, 0xFF183A2E, 0x2EFFFFFF);

  /// Texto sobre vidro menos branco: a barra de baixo, com a paisagem passando
  /// atrás, e os trilhos cavados.
  Color get onFloat => _c(0xFF3B4E47, 0xFFD5E6DE, 0xFFEDF6F4);

  /// O verde do app, cheio: progresso, mosaicos, desenho dos treinos.
  Color get green => _t(greens.main);

  /// Links, valores escolhidos e ganhos, em letra (≥ 4,5:1).
  Color get greenText => _t(greens.text);
  Color get greenSoft => _t(greens.soft);
  Color get greenMid => _t(greens.mid);

  /// O degrau entre [greenMid] e [green], nos mosaicos.
  Color get greenStep => _t(greens.step);

  /// Barras apagadas de um gráfico: existem, mas não são a escolhida.
  Color get greenPale => _t(greens.pale);

  /// Traços finos de gráfico e de trajeto (≥ 3:1 sobre o fundo).
  Color get greenBar => _t(greens.bar);

  /// Cor cheia de quem está escolhido.
  Color get chosen => _t(greens.chosen);

  /// Barras de gel dos gráficos e dias do calendário: o mais forte, o mais fraco e o que
  /// se escreve por cima.
  Color get gel => _t(greens.gel);
  Color get gelPale => _t(greens.gelPale);
  Color get onGel => _t(greens.onGel);

  /// Chave ligada.
  Color get track => _t(greens.track);

  /// Cor do ritmo, do mais lento ao mais rápido.
  List<Color> get ramp => tone == GlassTone.day ? greens.rampDay : greens.ramp;

  /// "Você, agora" em desenho e em texto.
  Color get you => _c(0xFFF0690F, 0xFFFF9C55, 0xFFFF9C55);
  Color get youText => _c(0xFFA8470B, 0xFFFF9C55, 0xFFFFD2A6);
  Color get youSoft => _c(0xFFFCE9DC, 0xFF3A2413, 0x3DFF9C55);

  /// Valor pior/negativo em texto (≥ 4,5:1 no tema).
  Color get bad => _c(0xFFB3261E, 0xFFFF9B8F, 0xFFFFCFC6);
  Color get warn => youText;
  Color get warnSoft => youSoft;

  // Nomes antigos, hoje sem cor própria: cada medida deixou de ter uma cor.
  Color get violet => ink;
  Color get orange => youText;
  Color get pink => ink;
  Color get violetSoft => faint;
  Color get orangeSoft => youSoft;
  Color get pinkSoft => faint;

  List<BoxShadow> get shadow => const [];
}

/// Texto corrido.
const kTextFont = 'Archivo';

/// Títulos: a mesma letra, na largura expandida.
const kWideFont = 'ArchivoWide';

/// Números: a mesma letra, na largura condensada (placar).
const kNumFont = 'ArchivoNum';

/// Números de placar.
TextStyle numStyle(double size, {Color? color, FontWeight weight = FontWeight.w700, double? height}) => TextStyle(
      fontFamily: kNumFont,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: size >= 40 ? -size * 0.014 : -0.1,
      fontFeatures: const [FontFeature.tabularFigures(), FontFeature.liningFigures()],
    );

/// Títulos de tela e de seção.
TextStyle wideStyle(double size, {Color? color, FontWeight weight = FontWeight.w700, double height = 1.14}) => TextStyle(
      fontFamily: kWideFont,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: -size * 0.02,
    );

/// Raios por hierarquia: quanto maior a peça, mais aberta a curva.
class Radii {
  static const sheet = 28.0;
  static const panel = 22.0;
  static const tile = 14.0;
  static const small = 9.0;
}

/// Barras do sistema de uma tela. A de navegação (os botões do Android) fica por
/// cima do app, transparente; [nav] é a cor do que está atrás dela, e diz se os
/// botões são claros ou escuros. Nos Androids em que ela não pode ficar por cima
/// (9 ou mais antigo), recebe essa cor.
SystemUiOverlayStyle systemBars({required bool lightStatus, required Color nav}) {
  final darkNav = ThemeData.estimateBrightnessForColor(nav) == Brightness.dark;
  final views = WidgetsBinding.instance.platformDispatcher.views;
  final over = views.isNotEmpty && views.first.viewPadding.bottom > 0;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: lightStatus ? Brightness.light : Brightness.dark,
    statusBarBrightness: lightStatus ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: over ? Colors.transparent : nav,
    systemNavigationBarDividerColor: over ? Colors.transparent : nav,
    systemNavigationBarIconBrightness: darkNav ? Brightness.light : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );
}

/// Um tema para cada vidro: fosco ([GlassTone.day]), noite e translúcido.
ThemeData buildTheme(GlassTone tone, [Greens greens = Greens.mint]) {
  final pal = Pal(tone, greens), dark = pal.dark, clear = pal.clear, b = dark ? Brightness.dark : Brightness.light;
  final action = pal.chosen;
  final onPrimary = dark ? PaceColors.bgDark : Colors.white;
  final scheme = ColorScheme.fromSeed(seedColor: greens.solid, brightness: b).copyWith(
    primary: pal.greenText,
    onPrimary: onPrimary,
    primaryContainer: pal.greenSoft,
    onPrimaryContainer: pal.greenText,
    secondary: pal.greenText,
    onSecondary: onPrimary,
    secondaryContainer: pal.greenSoft,
    onSecondaryContainer: pal.greenText,
    tertiary: pal.youText,
    surface: pal.card,
    surfaceContainerLowest: pal.card,
    surfaceContainerLow: pal.card,
    surfaceContainer: pal.card,
    surfaceContainerHigh: pal.card,
    surfaceContainerHighest: pal.faint,
    surfaceTint: Colors.transparent,
    onSurface: pal.ink,
    onSurfaceVariant: pal.muted,
    error: pal.bad,
    outline: clear ? const Color(0x66FFFFFF) : (dark ? const Color(0xFF48695D) : const Color(0xFFB9C9C3)),
    outlineVariant: pal.border,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: b,
    fontFamily: kTextFont,
    scaffoldBackgroundColor: pal.bg,
  );
  TextStyle body(double size, {FontWeight w = FontWeight.w400, double h = 1.4, Color? c, double ls = 0}) => TextStyle(
        fontFamily: kTextFont,
        fontSize: size,
        fontWeight: w,
        height: h,
        color: c ?? pal.ink,
        letterSpacing: ls,
      );
  final text = TextTheme(
    displayLarge: numStyle(72, color: pal.ink, height: 1),
    displayMedium: numStyle(56, color: pal.ink, height: 1),
    displaySmall: numStyle(40, color: pal.ink, height: 1),
    headlineLarge: wideStyle(30, color: pal.ink),
    headlineMedium: wideStyle(26, color: pal.ink),
    headlineSmall: wideStyle(22, color: pal.ink),
    titleLarge: wideStyle(20, color: pal.ink, weight: FontWeight.w600),
    titleMedium: body(16, w: FontWeight.w600, h: 1.3),
    titleSmall: body(14, w: FontWeight.w600, h: 1.3),
    bodyLarge: body(16),
    bodyMedium: body(15),
    bodySmall: body(13, c: pal.muted, h: 1.35),
    labelLarge: body(15, w: FontWeight.w600, h: 1.2),
    labelMedium: body(13, w: FontWeight.w600, h: 1.2),
    labelSmall: body(12, w: FontWeight.w600, h: 1.2),
  );
  return base.copyWith(
    extensions: [PaceLook(tone, greens)],
    textTheme: text,
    primaryTextTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: pal.bg,
      foregroundColor: pal.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 4,
      titleTextStyle: wideStyle(21, color: pal.ink),
      systemOverlayStyle: systemBars(lightStatus: dark, nav: pal.bg),
    ),
    cardTheme: CardThemeData(
      color: pal.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.panel)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: PaceColors.onVivid,
        disabledBackgroundColor: Colors.transparent,
        disabledForegroundColor: pal.muted,
        minimumSize: const Size(64, 54),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        shape: const StadiumBorder(),
        textStyle: body(16, w: FontWeight.w700, h: 1.15),
        backgroundBuilder: gemBack(action, tone: tone),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      // Ação de apoio: uma lâmina clara.
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.transparent,
        disabledBackgroundColor: Colors.transparent,
        foregroundColor: pal.ink,
        disabledForegroundColor: pal.muted,
        minimumSize: const Size(64, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        side: BorderSide.none,
        shape: const StadiumBorder(),
        textStyle: body(15, w: FontWeight.w600, h: 1.15),
        backgroundBuilder: bladeBack(tone: tone),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: pal.greenText,
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: body(15, w: FontWeight.w700, h: 1.15),
      ),
    ),
    iconTheme: IconThemeData(color: pal.ink, size: 24),
    inputDecorationTheme: InputDecorationTheme(
      // Campo: um rebaixo no vidro.
      filled: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      labelStyle: body(15, c: pal.muted),
      floatingLabelStyle: body(15, c: pal.greenText, w: FontWeight.w600),
      hintStyle: body(15, c: pal.muted),
      helperStyle: body(13, c: pal.muted),
      border: WellBorder(tone: tone),
      enabledBorder: WellBorder(tone: tone),
      disabledBorder: WellBorder(tone: tone),
      focusedBorder: WellBorder(tone: tone, borderSide: BorderSide(color: pal.greenText, width: 2)),
      errorBorder: WellBorder(tone: tone, borderSide: BorderSide(color: pal.bad, width: 1.4)),
      focusedErrorBorder: WellBorder(tone: tone, borderSide: BorderSide(color: pal.bad, width: 2)),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.transparent,
      selectedColor: pal.greenSoft,
      labelStyle: body(14, w: FontWeight.w600, h: 1.2),
      secondaryLabelStyle: body(14, w: FontWeight.w700, h: 1.2, c: pal.greenText),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      shape: const StadiumBorder(),
      side: BorderSide(color: clear ? const Color(0x66FFFFFF) : (dark ? const Color(0xFF48695D) : const Color(0xFFC3D2CC))),
      showCheckmark: false,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) && dark ? PaceColors.bgDark : Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? pal.track : (dark ? const Color(0xFF3A5A4E) : const Color(0xFFAEBFB8))),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      thumbIcon: WidgetStateProperty.all(const Icon(Icons.circle, color: Colors.transparent)),
    ),
    dividerTheme: DividerThemeData(color: pal.border, space: 1, thickness: 1),
    listTileTheme: ListTileThemeData(iconColor: pal.muted, textColor: pal.ink),
    dialogTheme: DialogThemeData(
      backgroundColor: pal.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      barrierColor: glassBarrier,
      shape: GlassShape(night: dark),
      titleTextStyle: wideStyle(20, color: pal.ink, weight: FontWeight.w600),
      contentTextStyle: body(15, c: pal.muted),
    ),
    // As folhas desenham o próprio vidro (SheetBody).
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: Colors.transparent,
      modalBackgroundColor: Colors.transparent,
      modalBarrierColor: glassBarrier,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.sheet))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: clear ? const Color(0xFF17383F) : Colors.white,
      contentTextStyle: body(15, c: clear ? pal.ink : PaceColors.ink, w: FontWeight.w600),
      actionTextColor: clear ? pal.greenText : greens.dark,
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
      shape: GlassShape(borderRadius: BorderRadius.circular(20), night: clear),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: clear ? const GlassDeco(GlassSpec.blade(radius: 16, thick: 3, tone: GlassTone.clear, tint: Color(0xEB17383F))) : const GlassDeco(GlassSpec.blade(radius: 16, thick: 3)),
      textStyle: body(14, c: clear ? pal.ink : PaceColors.ink, w: FontWeight.w600, h: 1.3),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      margin: const EdgeInsets.symmetric(horizontal: 20),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: pal.green, linearTrackColor: pal.faint, circularTrackColor: Colors.transparent),
    sliderTheme: base.sliderTheme.copyWith(activeTrackColor: pal.greenBar, thumbColor: pal.greenBar, inactiveTrackColor: pal.faint),
  );
}
