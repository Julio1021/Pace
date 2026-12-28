import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/phone.dart';
import 'settings.dart';

/// O que o celular precisa liberar para gravar até o fim, com o atalho de cada ajuste.
class PhoneCheckList extends StatelessWidget {
  final List<PhoneCheck> checks;

  /// Chamado depois de cada ajuste, para conferir de novo.
  final VoidCallback onChanged;

  /// Linhas a mais no fim do grupo.
  final List<Widget> extra;
  const PhoneCheckList({super.key, required this.checks, required this.onChanged, this.extra = const []});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return SettingGroup(
      children: [
        for (final c in checks)
          SettingRow(
            leading: Icon(
              c.ok ? Icons.check_circle_rounded : (c.critical ? Icons.error_rounded : Icons.info_rounded),
              size: 28,
              color: c.ok ? p.mintBar : (c.critical ? p.you : p.muted),
              semanticLabel: c.ok ? 'Certo' : (c.critical ? 'Precisa de ajuste' : 'Recomendado'),
            ),
            title: c.title,
            subtitle: c.detail,
            trailing: c.ok
                ? null
                : TextButton(
                    onPressed: () async {
                      await c.fix();
                      // Volta dos ajustes do sistema: confere de novo.
                      await Future<void>.delayed(const Duration(milliseconds: 400));
                      onChanged();
                    },
                    child: Text(c.fixLabel),
                  ),
          ),
        ...extra,
      ],
    );
  }
}
