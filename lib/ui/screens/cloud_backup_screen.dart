import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../services/pcloud.dart';
import '../../state/app_state.dart';
import '../glass/menu.dart';
import '../widgets/cloud_scene.dart';
import '../widgets/common.dart';
import '../widgets/pace_ui.dart';
import '../widgets/scene_scroll.dart';
import '../widgets/settings.dart';
import '../world/sky_now.dart';

const _months = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

/// "hoje às 16:28", "ontem às 07:12" ou "20 nov, 07:12".
String cloudWhen(DateTime local, {DateTime? now, bool sentence = false}) {
  final n = now ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final hm = '${two(local.hour)}:${two(local.minute)}';
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(local.year, local.month, local.day)).inDays;
  if (days == 0) return 'hoje às $hm';
  if (days == 1) return 'ontem às $hm';
  final y = local.year == n.year ? '' : ' ${local.year}';
  return '${local.day} ${_months[local.month - 1]}$y${sentence ? ' às ' : ', '}$hm';
}

String cloudSize(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

/// Backup automático no pCloud: conectar, enviar agora, opções, restaurar e desconectar.
class CloudBackupScreen extends StatefulWidget {
  const CloudBackupScreen({super.key});

  @override
  State<CloudBackupScreen> createState() => _CloudBackupScreenState();
}

class _CloudBackupScreenState extends State<CloudBackupScreen> {
  List<CloudBackup>? _list;
  bool _loadingList = false;
  String? _listError;
  Object? _seen = const Object();

  Future<void> _refresh() async {
    final c = context.read<AppState>().pcloud;
    if (c == null) return;
    setState(() {
      _loadingList = true;
      _listError = null;
    });
    try {
      final l = await c.list();
      if (mounted) setState(() => _list = l);
    } catch (e) {
      if (mounted) setState(() => _listError = '$e');
    } finally {
      if (mounted) setState(() => _loadingList = false);
    }
  }

  Future<void> _restore(CloudBackup b) async {
    final ok = await confirmDialog(
      context,
      title: 'Restaurar este backup?',
      message: 'Backup de ${cloudWhen(b.created, sentence: true)}. '
          'Corridas que já estão no celular não são duplicadas.',
      confirm: 'Restaurar',
    );
    if (!ok || !mounted) return;
    try {
      final r = await context.read<AppState>().restoreFromCloud(b.fileId);
      if (mounted) showSnack(context, 'Backup restaurado: ${r.restored} corridas (${r.skipped} já existiam).');
    } catch (e) {
      if (mounted) showSnack(context, 'Não foi possível restaurar: $e');
    }
  }

  Future<void> _delete(CloudBackup b) async {
    final ok = await confirmDialog(
      context,
      title: 'Excluir este backup?',
      message: 'O backup de ${cloudWhen(b.created, sentence: true)} será apagado do seu pCloud.',
      confirm: 'Excluir',
    );
    if (!ok || !mounted) return;
    try {
      await context.read<AppState>().pcloud!.delete(b.fileId);
      if (mounted) showSnack(context, 'Backup excluído.');
      _refresh();
    } catch (e) {
      if (mounted) showSnack(context, 'Não foi possível excluir: $e');
    }
  }

  Future<void> _disconnect() async {
    final ok = await confirmDialog(
      context,
      title: 'Desconectar o pCloud?',
      message: 'O backup automático para. Os backups já enviados continuam na pasta “PACE Backups”.',
      confirm: 'Desconectar',
    );
    if (ok && mounted) await context.read<AppState>().disconnectPCloud();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final key = app.pcloudConnected ? app.lastCloudBackup : null;
    if (key != _seen && !app.cloudBusy) {
      _seen = key;
      if (app.pcloudConnected) WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    }
    final sky = skyNow(app, DateTime.now()).sky;
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    final on = app.pcloudConnected;
    final last = app.lastCloudBackup;
    final (title, detail) = !PCloudService.configured
        ? ('Ainda não disponível', 'Aguardando a pCloud aprovar o app')
        : !on
            ? (app.cloudBusy ? 'Esperando você entrar' : 'Só neste celular', app.cloudBusy ? 'Termine o login no navegador' : 'Nada foi guardado na nuvem ainda')
            : app.cloudBusy
                ? ('Enviando', '${_countRuns(app)} a caminho')
                : app.cloudWaitingWifi
                    ? ('Falta o Wi-Fi', 'O treino novo sobe quando houver Wi-Fi')
                    : last == null
                        ? ('Conectado', 'Nenhum backup enviado ainda')
                        : ('Tudo guardado', '${cloudWhen(last, sentence: true).replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase())}\n${_countRuns(app)}${app.lastCloudSize == null ? '' : ', ${cloudSize(app.lastCloudSize!)}'}');
    final top = MediaQuery.paddingOf(context).top;
    final sheetTop = CloudScene.cloudTop(top) + CloudScene.cloudHeight(k) + 34, base = sheetTop + 46;
    return Scaffold(
      body: SceneScroll(
        sky: sky,
        sceneHeight: base,
        sheetTop: sheetTop,
        bar: (context, paper) => Row(
          children: [
            IconButton(tooltip: 'Voltar', onPressed: () => Navigator.maybePop(context), icon: Icon(Icons.arrow_back_rounded, color: paper ? Pal.of(context).ink : Colors.white)),
            const SizedBox(width: 2),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text('Backup no pCloud', style: wideStyle(paper ? 18 : 23, color: paper ? Pal.of(context).ink : Colors.white)),
              ),
            ),
          ],
        ),
        scene: CloudScene(sky: sky, height: base, depth: SceneScroll.depth(context, base), topPad: top, title: title, detail: detail, safe: on && last != null && !app.cloudWaitingWifi, busy: on && app.cloudBusy),
        header: const SizedBox(),
        sheet: _sheet(app),
      ),
    );
  }

  static String _countRuns(AppState app) {
    final n = app.allActivities.length;
    return '${Fmt.integer(n)} ${n == 1 ? 'treino' : 'treinos'}';
  }

  Widget _sheet(AppState app) {
    final p = Pal.of(context);
    final small = TextStyle(fontSize: 14.5, height: 1.42, color: p.muted);
    final list = _list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (app.cloudError != null) ...[
          Text(app.cloudError!, style: TextStyle(fontSize: 15.5, height: 1.4, fontWeight: FontWeight.w600, color: p.bad)),
          const SizedBox(height: 16),
        ],
        if (!PCloudService.configured)
          Text('Quando a pCloud liberar, dá para conectar a sua conta por aqui. Enquanto isso, use Perfil, Exportar backup.', style: TextStyle(fontSize: 16, height: 1.45, color: p.ink))
        else if (!app.pcloudConnected) ...[
          Text(
            'Conecte a sua conta e cada treino passa a ter uma cópia fora do celular, na pasta “PACE Backups”.',
            style: TextStyle(fontSize: 16.5, height: 1.45, color: p.ink),
          ),
          const SizedBox(height: 18),
          GemButton(
            onPressed: app.cloudBusy ? null : () => context.read<AppState>().connectPCloud(),
            child: Text(app.cloudBusy ? 'Aguardando o navegador' : 'Conectar o pCloud'),
          ),
          if (app.cloudBusy) TextButton(onPressed: PCloudService.cancelLogin, child: const Text('Cancelar')),
          const SizedBox(height: 14),
          Text('Você entra na página da própria pCloud. O PACE não vê a sua senha e só mexe na pasta dele.', style: small),
        ] else ...[
          GemButton(
            onPressed: app.cloudBusy
                ? null
                : () async {
                    final ok = await context.read<AppState>().backupToCloud();
                    if (mounted) showSnack(context, ok ? 'Backup enviado para o pCloud' : 'Não foi possível enviar');
                  },
            child: Text(app.cloudBusy ? 'Enviando' : 'Fazer backup agora'),
          ),
          if (app.cloudBusy) const Padding(padding: EdgeInsets.only(top: 16), child: LaneBusy()),
          const SizedBox(height: 22),
          SettingGroup(
            indent: SettingGroup.gems,
            children: [
              SettingSwitch(
                leading: const GemIcon(Icons.autorenew_rounded, Bloom.hydrangea),
                title: 'Backup automático',
                subtitle: 'Depois de cada treino e uma vez por semana',
                value: app.cloudAuto,
                onChanged: (v) => context.read<AppState>().setCloudOptions(auto: v),
              ),
              SettingSwitch(
                leading: const GemIcon(Icons.wifi_rounded, Bloom.lake),
                title: 'Só no Wi-Fi',
                subtitle: 'Não gasta os seus dados móveis',
                value: app.cloudWifiOnly,
                onChanged: app.cloudAuto ? (v) => context.read<AppState>().setCloudOptions(wifiOnly: v) : null,
              ),
            ],
          ),
          const SectionTitle('Cópias guardadas'),
          if (_loadingList && list == null)
            const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
          else if (_listError != null)
            SettingGroup(
              children: [
                SettingRow(
                  title: 'Não foi possível ver as cópias',
                  subtitle: _listError,
                  trailing: IconButton(tooltip: 'Tentar de novo', onPressed: _refresh, icon: const Icon(Icons.refresh_rounded)),
                ),
              ],
            )
          else if (list == null || list.isEmpty)
            Text('Nenhuma cópia no pCloud ainda.', style: small)
          else
            SettingGroup(
              children: [
                for (final (i, b) in list.indexed)
                  SettingRow(
                    title: cloudWhen(b.created, sentence: true).replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase()),
                    subtitle: [
                      if (b.runs != null) '${Fmt.integer(b.runs!)} ${b.runs == 1 ? 'treino' : 'treinos'}',
                      cloudSize(b.size),
                      if (i == 0) 'a mais recente',
                    ].join(', '),
                    trailing: GlassMenuButton<int>(
                      tooltip: 'Opções desta cópia',
                      enabled: !app.cloudBusy,
                      color: p.muted,
                      onSelected: (v) => v == 0 ? _restore(b) : _delete(b),
                      options: const [
                        (value: 0, icon: Icons.settings_backup_restore_rounded, label: 'Restaurar', danger: false),
                        (value: 1, icon: Icons.delete_outline_rounded, label: 'Excluir', danger: true),
                      ],
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          Text('Ficam sempre as 3 cópias mais recentes.', style: small),
          const SectionTitle('Conta'),
          SettingGroup(
            indent: SettingGroup.gems,
            children: [
              SettingRow(leading: const GemIcon(Icons.person_rounded, Bloom.leaf), title: 'pCloud', subtitle: app.pcloudEmail?.isNotEmpty == true ? app.pcloudEmail : 'Conectado'),
              SettingRow(leading: const GemIcon(Icons.logout_rounded, Color(0xFFD8473C)), title: 'Desconectar', color: p.bad, onTap: app.cloudBusy ? null : _disconnect),
            ],
          ),
        ],
      ],
    );
  }
}
