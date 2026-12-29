/// O verde do app: dos gráficos, dos trajetos, dos botões e do que está escolhido. O
/// uniforme do Guará, as paisagens, as medalhas e o ícone são sempre os mesmos.
enum Accent { mint, lime }

extension AccentX on Accent {
  String get key => switch (this) { Accent.mint => 'menta', Accent.lime => 'limao' };
  static Accent parse(String? s) => s == 'limao' ? Accent.lime : Accent.mint;
}
