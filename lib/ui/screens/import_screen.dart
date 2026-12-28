import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/import_service.dart';
import '../../data/importers.dart';
import '../../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/pace_ui.dart';
import '../widgets/settings.dart';
import '../widgets/sub_page.dart';

/// Importação de histórico: vários .tcx/.gpx de uma vez ou um .zip com eles.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  bool _running = false;
  int _done = 0;
  int _total = 0;
  String _stage = '';
  ImportReport? _report;

  Future<void> _pick() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty || !mounted) return;
    setState(() {
      _running = true;
      _report = null;
      _done = 0;
      _total = 0;
      _stage = 'Lendo ${files.length} ${files.length == 1 ? 'arquivo' : 'arquivos'}…';
    });
    final app = context.read<AppState>();
    final items = <ImportItem>[];
    for (final f in files) {
      try {
        items.add(ImportItem(f.name, await f.readAsBytes()));
      } catch (_) {
        items.add(ImportItem(f.name, const []));
      }
    }
    if (!mounted) return;
    setState(() => _stage = 'Importando corridas…');
    final report = await ImportService.run(
      app.db,
      items,
      weightKg: app.profile.weightForCalc,
      onProgress: (d, t) {
        if (mounted) {
          setState(() {
            _done = d;
            _total = t;
          });
        }
      },
    );
    await app.reload();
    if (!mounted) return;
    setState(() {
      _running = false;
      _report = report;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final r = _report;
    return SubPage(
      title: 'Importar histórico',
      intro: 'Traga as corridas de outros apps. As que já estão aqui são ignoradas.',
      footer: r != null && r.imported > 0
          ? GemButton(onPressed: () => Navigator.pop(context), child: const Text('Ver no histórico'))
          : GemButton(onPressed: _running ? null : _pick, child: Text(_running ? 'Importando' : 'Escolher arquivos')),
      children: [
        const SizedBox(height: 22),
        if (_running)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_stage, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: p.ink)),
                const SizedBox(height: 10),
                if (_total > 0) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(Fmt.integer(_done), style: numStyle(64, color: p.ink, height: 1)),
                      const SizedBox(width: 8),
                      Text('de ${Fmt.integer(_total)}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: p.muted)),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                _total == 0
                    ? ClipRRect(borderRadius: BorderRadius.circular(7), child: const LinearProgressIndicator(minHeight: 14))
                    : LaneBar(progress: _done / _total, animate: false),
              ],
            ),
          )
        else if (r != null) ...[
          Text(r.total == 0 ? 'Nenhum .tcx ou .gpx nesses arquivos' : 'Importação concluída', style: wideStyle(21, color: p.ink)),
          const SizedBox(height: 16),
          if (r.total > 0)
            FigureRow(
              children: [
                Figure(value: Fmt.integer(r.imported), label: r.imported == 1 ? 'treino novo' : 'treinos novos', size: 44),
                Figure(value: Fmt.integer(r.duplicates), label: r.duplicates == 1 ? 'já estava aqui' : 'já estavam aqui', size: 44),
                Figure(value: Fmt.integer(r.errors.length), label: 'com erro', size: 44, color: r.errors.isEmpty ? null : p.bad),
              ],
            ),
          if (r.errors.isNotEmpty) ...[
            const SectionTitle('O que não entrou'),
            SettingGroup(
              children: [
                for (final e in r.errors.take(50)) SettingRow(title: e.file, subtitle: e.reason),
                if (r.errors.length > 50) SettingRow(title: 'E mais ${r.errors.length - 50}'),
              ],
            ),
          ],
          if (r.imported > 0) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _pick, child: const Text('Importar mais'))),
        ] else ...[
          SettingGroup(
            indent: SettingGroup.gems,
            children: const [
              SettingRow(leading: GemIcon(Icons.description_rounded, Bloom.leaf), title: 'Arquivos .tcx e .gpx', subtitle: 'Pode marcar vários de uma vez'),
              SettingRow(leading: GemIcon(Icons.folder_zip_rounded, Bloom.goldIpe), title: 'Uma pasta em .zip', subtitle: 'No gerenciador de arquivos, compacte a pasta com as corridas (do Nike Run Club, por exemplo) e escolha só o .zip'),
            ],
          ),
        ],
      ],
    );
  }
}
