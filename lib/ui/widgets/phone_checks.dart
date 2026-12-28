import 'package:flutter/material.dart';

import '../../core/format.dart';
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
    return SettingGroup(
      indent: 60,
      children: [
        for (final c in checks)
          SettingRow(
            leading: Semantics(
              label: c.ok ? 'Certo' : (c.critical ? 'Precisa de ajuste' : 'Recomendado'),
              child: GemIcon(
                c.ok ? Icons.check_rounded : (c.critical ? Icons.priority_high_rounded : Icons.info_outline_rounded),
                c.ok ? Bloom.leaf : (c.critical ? Bloom.guara : Bloom.lake),
                size: 28,
                round: true,
              ),
            ),
            title: Fmt.tie(c.title),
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
