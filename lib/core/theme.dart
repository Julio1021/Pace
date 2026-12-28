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

/// Cores que mudam entre o papel (claro) e a noite (escuro).
class Pal {
  final bool dark;
  const Pal(this.dark);

  static Pal of(BuildContext context) => Pal(Theme.of(context).brightness == Brightness.dark);

  Color get bg => dark ? PaceColors.bgDark : PaceColors.bgLight;
  Color get card => dark ? PaceColors.cardDark : Colors.white;
  Color get border => dark ? PaceColors.lineDark : const Color(0x240B3A2C);
  Color get ink => dark ? const Color(0xFFF2FAF6) : PaceColors.ink;
  Color get muted => dark ? const Color(0xFFA9C0B7) : PaceColors.muted;

  /// Trilhos, fundos de campo e separações discretas. No claro é uma sombra, para
  /// pegar a cor do vidro que está embaixo.
  Color get faint => dark ? const Color(0xFF183A2E) : const Color(0x1C0B3A2C);

  /// Nomes dos lugares na barra de baixo, que tem a paisagem passando atrás.
  Color get onFloat => dark ? const Color(0xFFD5E6DE) : const Color(0xFF3B4E47);
  Color get mint => dark ? PaceColors.mintBright : PaceColors.mint;
  Color get mintText => dark ? PaceColors.mintBright : PaceColors.mintDark;
  Color get mintSoft => dark ? const Color(0xFF16402F) : PaceColors.mintSoft;
  Color get mintMid => dark ? const Color(0xFF1F6A50) : const Color(0xFFA9DEC9);

  /// Barras e linhas de gráfico (≥ 3:1 sobre o fundo).
  Color get mintBar => dark ? const Color(0xFF2FB98C) : PaceColors.mintDeep;

  /// "Você, agora" em desenho e em texto.
  Color get you => dark ? PaceColors.youBright : PaceColors.you;
  Color get youText => dark ? PaceColors.youBright : const Color(0xFFA8470B);
  Color get youSoft => dark ? const Color(0xFF3A2413) : const Color(0xFFFCE9DC);

  /// Valor pior/negativo em texto (≥ 4,5:1 no tema).
  Color get bad => dark ? const Color(0xFFFF9B8F) : const Color(0xFFB3261E);
  Color get warn => dark ? PaceColors.youBright : const Color(0xFFA8470B);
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

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final pal = Pal(dark);
  final action = dark ? PaceColors.mintBright : PaceColors.vivid;
  final onPrimary = dark ? PaceColors.bgDark : Colors.white;
  final scheme = ColorScheme.fromSeed(seedColor: PaceColors.mint, brightness: b).copyWith(
    primary: dark ? PaceColors.mintBright : PaceColors.mintDark,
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
    outline: dark ? const Color(0xFF48695D) : const Color(0xFFB9C9C3),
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
  final field = BorderRadius.circular(Radii.tile);
  return base.copyWith(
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
        backgroundBuilder: gemBack(action, night: dark),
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
        backgroundBuilder: bladeBack(night: dark),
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
      border: WellBorder(night: dark),
      enabledBorder: WellBorder(night: dark),
      disabledBorder: WellBorder(night: dark),
      focusedBorder: WellBorder(night: dark, borderSide: BorderSide(color: pal.mintText, width: 2)),
      errorBorder: WellBorder(night: dark, borderSide: BorderSide(color: pal.bad, width: 1.4)),
      focusedErrorBorder: WellBorder(night: dark, borderSide: BorderSide(color: pal.bad, width: 2)),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.transparent,
      selectedColor: pal.mintSoft,
      labelStyle: body(14, w: FontWeight.w600, h: 1.2),
      secondaryLabelStyle: body(14, w: FontWeight.w700, h: 1.2, c: pal.mintText),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      shape: const StadiumBorder(),
      side: BorderSide(color: dark ? const Color(0xFF48695D) : const Color(0xFFC3D2CC)),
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
    popupMenuTheme: PopupMenuThemeData(
      color: dark ? pal.card : const Color(0xFAFFFFFF),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: GlassShape(borderRadius: BorderRadius.circular(20), night: dark),
      textStyle: body(15, w: FontWeight.w500),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFAFFFFFF),
      contentTextStyle: body(15, c: PaceColors.ink, w: FontWeight.w600),
      actionTextColor: PaceColors.mintDark,
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
      shape: GlassShape(borderRadius: BorderRadius.circular(20)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: const GlassDeco(GlassSpec.blade(radius: 16, thick: 3)),
      textStyle: body(14, c: PaceColors.ink, w: FontWeight.w600, h: 1.3),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      margin: const EdgeInsets.symmetric(horizontal: 20),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: pal.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: GlassShape(night: dark),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: pal.card,
      elevation: 0,
      shape: GlassShape(night: dark),
      dialBackgroundColor: pal.faint,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: pal.mint, linearTrackColor: pal.faint, circularTrackColor: Colors.transparent),
    sliderTheme: base.sliderTheme.copyWith(activeTrackColor: pal.mintBar, thumbColor: pal.mintBar, inactiveTrackColor: pal.faint),
  );
}
