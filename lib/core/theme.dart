import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/glass/glass.dart';
import '../ui/glass/pieces.dart';

/// Paleta do PACE: a menta da faixa do Guará, a noite (verde quase preto), o
/// papel (cinza-esverdeado claro) e o laranja do pelo dele, usado só para
/// correr e marcar "você, agora": posição no caminho, dia de hoje, pausa.
class PaceColors {
  static const mint = Color(0xFF12B886);

  /// Links e textos em menta sobre o vidro das folhas (≥ 4,5:1 em qualquer hora).
  static const mintDark = Color(0xFF00714B);
  static const mintBright = Color(0xFF3DE0AE);
  static const mintSoft = Color(0xFFCDF4E5);

  /// Botões: o que é para tocar brilha. Menta viva nas ações em geral; o laranja
  /// do Guará só no que é correr (Correr, Iniciar, Fazer este treino, pausar).
  /// Sobre os dois, texto da cor da noite (≥ 7:1).
  static const vivid = Color(0xFF17D79C);
  static const go = Color(0xFFFF7A1F);
  static const goDeep = Color(0xFFD9560B);
  static const onVivid = bgDark;

  /// Menta para gráficos e ícones sobre o papel (≥ 3:1).
  static const mintDeep = Color(0xFF0E9F73);

  /// Menta para fundos com texto branco (≥ 4,5:1).
  static const mintInk = Color(0xFF0B7A57);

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

  // Compatibilidade com nomes antigos.
  static const blue = mint;
  static const blueDark = mintDark;
  static const lime = mintBright;
  static const limeDark = mintDark;
  static const graphite = ink;
  static const grey = muted;
  static const surfaceDark = cardDark;
}

/// De que vidro são as peças de uma tela (ver [GlassTone]).
class PaceLook extends ThemeExtension<PaceLook> {
  final GlassTone tone;
  const PaceLook(this.tone);

  @override
  PaceLook copyWith({GlassTone? tone}) => PaceLook(tone ?? this.tone);
  @override
  PaceLook lerp(PaceLook? other, double t) => t < 0.5 ? this : other ?? this;
}

/// Cores que mudam entre o vidro fosco (papel, letra escura), a noite e o vidro
/// translúcido (letra clara sobre a paisagem).
class Pal {
  final GlassTone tone;
  const Pal(this.tone);

  static Pal of(BuildContext context) => Pal(Theme.of(context).extension<PaceLook>()?.tone ?? GlassTone.day);

  /// Letra clara sobre fundo escuro.
  bool get dark => tone != GlassTone.day;

  /// Vidro translúcido.
  bool get clear => tone == GlassTone.clear;

  Color _c(int day, int night, int clear) => Color(switch (tone) { GlassTone.day => day, GlassTone.clear => clear, _ => night });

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
  Color get mint => _c(0xFF12B886, 0xFF3DE0AE, 0xFF22CF98);
  Color get mintText => _c(0xFF00714B, 0xFF3DE0AE, 0xFFA8F5D4);
  Color get mintSoft => _c(0xFFCDF4E5, 0xFF16402F, 0xFF1C5B4D);
  Color get mintMid => _c(0xFFA9DEC9, 0xFF1F6A50, 0xFF4FA88C);

  /// O degrau entre [mintMid] e [mint], nos mosaicos.
  Color get mintStep => _c(0xFF5ED0A5, 0xFF2BAE82, 0xFF36BE92);

  /// Barras apagadas de um gráfico: existem, mas não são a escolhida.
  Color get mintPale => _c(0xFFA6DCC7, 0xFF1F6A50, 0xFF62AF97);

  /// Barras e linhas de gráfico (≥ 3:1 sobre o fundo).
  Color get mintBar => _c(0xFF0E9F73, 0xFF2FB98C, 0xFF7DEBC3);

  /// Cor cheia de quem está escolhido.
  Color get chosen => tone == GlassTone.day || tone == GlassTone.clear ? PaceColors.vivid : PaceColors.mintBright;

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
ThemeData buildTheme(GlassTone tone) {
  final pal = Pal(tone), dark = pal.dark, clear = pal.clear, b = dark ? Brightness.dark : Brightness.light;
  final action = pal.chosen;
  final onPrimary = dark ? PaceColors.bgDark : Colors.white;
  final scheme = ColorScheme.fromSeed(seedColor: PaceColors.mint, brightness: b).copyWith(
    primary: pal.mintText,
    onPrimary: onPrimary,
    primaryContainer: pal.mintSoft,
    onPrimaryContainer: pal.mintText,
    secondary: pal.mintText,
    onSecondary: onPrimary,
    secondaryContainer: pal.mintSoft,
    onSecondaryContainer: pal.mintText,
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
    extensions: [PaceLook(tone)],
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
        foregroundColor: pal.mintText,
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
      floatingLabelStyle: body(15, c: pal.mintText, w: FontWeight.w600),
      hintStyle: body(15, c: pal.muted),
      helperStyle: body(13, c: pal.muted),
      border: WellBorder(tone: tone),
      enabledBorder: WellBorder(tone: tone),
      disabledBorder: WellBorder(tone: tone),
      focusedBorder: WellBorder(tone: tone, borderSide: BorderSide(color: pal.mintText, width: 2)),
      errorBorder: WellBorder(tone: tone, borderSide: BorderSide(color: pal.bad, width: 1.4)),
      focusedErrorBorder: WellBorder(tone: tone, borderSide: BorderSide(color: pal.bad, width: 2)),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.transparent,
      selectedColor: pal.mintSoft,
      labelStyle: body(14, w: FontWeight.w600, h: 1.2),
      secondaryLabelStyle: body(14, w: FontWeight.w700, h: 1.2, c: pal.mintText),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      shape: const StadiumBorder(),
      side: BorderSide(color: clear ? const Color(0x66FFFFFF) : (dark ? const Color(0xFF48695D) : const Color(0xFFC3D2CC))),
      showCheckmark: false,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) && dark ? PaceColors.bgDark : Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? (dark ? PaceColors.mintBright : const Color(0xFF12C28C)) : (dark ? const Color(0xFF3A5A4E) : const Color(0xFFAEBFB8))),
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
      actionTextColor: clear ? pal.mintText : PaceColors.mintDark,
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
    progressIndicatorTheme: ProgressIndicatorThemeData(color: pal.mint, linearTrackColor: pal.faint, circularTrackColor: Colors.transparent),
    sliderTheme: base.sliderTheme.copyWith(activeTrackColor: pal.mintBar, thumbColor: pal.mintBar, inactiveTrackColor: pal.faint),
  );
}
