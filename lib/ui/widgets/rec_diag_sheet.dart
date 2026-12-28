import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../services/rec_diag.dart';
import '../../state/app_state.dart';
import 'pace_ui.dart';
import 'settings.dart';

/// O que o GPS registrou no último treino, para ler ou enviar.
Future<void> showRecDiag(BuildContext context) async {
  final d = RecDiag.fromJsonString(await context.read<AppState>().db.getKv('rec_diag'));
  if (!context.mounted) return;
  final text = d?.report() ?? 'Ainda não há gravação com diagnóstico. Ele aparece aqui depois do próximo treino gravado.';
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final p = Pal.of(ctx);
      return SheetBody(
        title: 'Diagnóstico da gravação',
        subtitle: d?.explain(),
        footer: d == null
            ? null
            : FilledButton(
                onPressed: () => SharePlus.instance.share(ShareParams(text: text, subject: 'Diagnóstico da gravação (PACE)')),
                child: const Text('Compartilhar'),
              ),
        child: d == null
            ? Text(text, style: TextStyle(fontSize: 15.5, height: 1.45, color: p.ink))
            : Panel(child: SelectableText(text, style: TextStyle(fontSize: 13, height: 1.5, color: p.ink))),
      );
    },
  );
}
