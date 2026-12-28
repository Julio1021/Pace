import 'package:flutter/material.dart';

import 'settings.dart';

/// Escolha de "a cada quantos km" os avisos de voz acontecem.
class VoiceEveryRow extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  final List<int> options;
  final String title;
  final Widget? leading;
  const VoiceEveryRow({super.key, required this.value, required this.onChanged, this.options = runOptions, this.title = 'Avisar a cada', this.leading});

  static const runOptions = [1, 2, 3, 5];
  static const bikeOptions = [1, 2, 5, 10];

  @override
  Widget build(BuildContext context) => SettingChoice<int>(
        title: title,
        leading: leading,
        value: options.contains(value) ? value : options.first,
        options: [for (final o in options) (value: o, label: '$o km', hint: null)],
        onChanged: onChanged,
      );
}
