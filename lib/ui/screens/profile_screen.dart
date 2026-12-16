import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/exporters.dart';
import '../../domain/coach.dart';
import '../../state/app_state.dart';
import '../widgets/pace_ui.dart';
import '../widgets/common.dart';
import 'achievements_screen.dart';
import 'cloud_backup_screen.dart';
import '../../services/pcloud.dart';
import '../../services/rec_diag.dart';
import 'import_screen.dart';
import 'plans_screen.dart';
import 'records_screen.dart';
import 'reminders_screen.dart';
import '../widgets/goals_card.dart';
import '../widgets/voice_every.dart';
import 'profile_edit_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _busy = false;

  Future<void> _backup() async {
    setState(() => _busy = true);
    try {
      final app = context.read<AppState>();
      final bytes = await BackupCodec.build(app.db);
      final dir = await getTemporaryDirectory();
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final f = File('${dir.path}/pace_backup_${now.year}-${two(now.month)}-${two(now.day)}.zip');
      await f.writeAsBytes(bytes);
      await SharePlus.instance.share(ShareParams(
        files: [XFile(f.path, mimeType: 'application/zip')],
        text: 'Backup do PACE (${app.allActivities.length} treinos). Guarde no Google Drive ou em outro local seguro.',
      ));
    } catch (e) {
      if (mounted) showSnack(context, 'Não foi possível gerar o backup: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showDiag() async {
    final app = context.read<AppState>();
    final d = RecDiag.fromJsonString(await app.db.getKv('rec_diag'));
    if (!mounted) return;
    final text = d?.report() ?? 'Ainda não há gravação com diagnóstico. Ele aparece aqui depois do próximo treino gravado.';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Diagnóstico da gravação', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                if (d != null) ...[
                  const SizedBox(height: 8),
                  Text(d.explain(), style: const TextStyle(fontWeight: FontWeight.w700, height: 1.35)),
                ],
                const SizedBox(height: 10),
                Expanded(
                  child: SingleChildScrollView(
                    child: SelectableText(text, style: const TextStyle(fontSize: 12.5, height: 1.4, fontFamily: 'monospace')),
                  ),
                ),
                if (d != null) ...[
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () => SharePlus.instance.share(ShareParams(text: text, subject: 'Diagnóstico da gravação (PACE)')),
                    icon: const Icon(Icons.share_rounded),
                    label: const Text('Compartilhar'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _restore() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final app = context.read<AppState>();
      final r = await BackupCodec.restore(app.db, await file.readAsBytes());
      app.profile = await app.db.getProfile();
      await app.reload();
      if (mounted) {
        showSnack(context, 'Backup restaurado: ${r.restored} corridas (${r.skipped} já existiam).');
      }
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (mounted) showSnack(context, 'Não foi possível restaurar: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final p = app.profile;
    final life = app.lifetime;
    final cs = glassTheme.colorScheme;
    final t = glassTheme.textTheme;
    final first = app.firstRunDate;
    final details = <String>[
      if (p.age != null) '${p.age} anos',
      if (p.heightCm != null) '${p.heightCm!.round()} cm',
      if (p.weightKg != null) '${p.weightKg!.toStringAsFixed(p.weightKg! % 1 == 0 ? 0 : 1).replaceAll('.', ',')} kg',
      p.level,
    ];

    return Scaffold(
      body: Stack(
        children: [
          const Positioned(top: 0, left: 0, right: 0, child: MeshBackground(height: 560)),
          SafeArea(
            bottom: false,
            child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 130),
        children: [
          const Appear(child: ScreenTitle('Perfil')),
          const SizedBox(height: 14),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(26),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileEditScreen())),
              child: Ink(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    // Tons que garantem 4,5:1 com o texto branco.
                    colors: [PaceColors.mintInk, PaceColors.mintDark],
                  ),
                  boxShadow: [BoxShadow(color: PaceColors.mint.withValues(alpha: 0.3), blurRadius: 22, offset: const Offset(0, 10))],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
                      child: Text(p.initials, style: numStyle(26, color: PaceColors.mintDark)),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: numStyle(22, color: Colors.white)),
                          const SizedBox(height: 2),
                          Text(details.join(' · '),
                              style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.9))),
                          const SizedBox(height: 2),
                          Text('Meta semanal: ${Fmt.integer(p.weeklyGoalKm)} km',
                              style: const TextStyle(fontSize: 13, color: Colors.white, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    const Icon(Icons.edit_outlined, color: Colors.white),
                  ],
                ),
              ),
            ),
          ),
          if (p.weightKg == null) ...[
            const SizedBox(height: 8),
            const Text('Sem peso no perfil, as calorias são estimadas com 70 kg.',
                style: TextStyle(fontSize: 12, color: PaceColors.muted)),
          ],
          const SectionTitle('Seus números'),
          PaceCard(
            child: Column(
              children: [
                StatGrid(columns: 3, children: [
                  StatTile(label: 'Quilômetros', value: Fmt.integer(life.distanceM / 1000)),
                  StatTile(label: 'Corridas', value: Fmt.integer(life.count)),
                  StatTile(label: 'Tempo', value: Fmt.durationLong(life.movingSec)),
                  StatTile(label: 'Maior distância', value: Fmt.km(life.longestM), unit: 'km'),
                  StatTile(label: 'Melhor pace', value: Fmt.pace(life.bestPace), unit: '/km'),
                  StatTile(label: 'Pace médio', value: Fmt.pace(life.avgPace), unit: '/km'),
                ]),
                if (first != null) ...[
                  const Divider(height: 28),
                  Row(
                    children: [
                      Icon(Icons.event, size: 18, color: cs.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Text('Primeira corrida: ${Fmt.date(first)}', style: t.bodyMedium),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SectionTitle('Treino e motivação'),
          PaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, e) in [
                  (Icons.flag_outlined, 'Metas', 'Semana ${Fmt.integer(app.profile.weeklyGoalKm)} km'
                      '${app.profile.monthlyGoalKm > 0 ? ' · mês ${Fmt.integer(app.profile.monthlyGoalKm)} km' : ''}'
                      '${app.profile.yearlyGoalKm > 0 ? ' · ano ${Fmt.integer(app.profile.yearlyGoalKm)} km' : ''}', null),
                  (Icons.event_note_outlined, 'Planos de treino', app.plan?.plan?.name ?? 'Nenhum plano em andamento', const PlansScreen()),
                  (Icons.emoji_events_outlined, 'Recordes pessoais', 'Melhores tempos e marcos', const RecordsScreen()),
                  (Icons.military_tech_outlined, 'Conquistas',
                      '${app.badges.where((b) => b.unlocked).length} de ${app.badges.length} medalhas', const AchievementsScreen()),
                  (Icons.notifications_active_outlined, 'Lembretes',
                      app.reminders.reminder ? 'Ligados' : 'Lembrete para correr desligado', const RemindersScreen()),
                ].indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    leading: Icon(e.$1),
                    title: Text(e.$2),
                    subtitle: Text(e.$3),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => e.$4 == null
                        ? editGoals(context)
                        : Navigator.push(context, MaterialPageRoute(builder: (_) => e.$4!)),
                  ),
                ],
              ],
            ),
          ),
          const SectionTitle('Dados'),
          PaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.upload_file),
                  title: const Text('Importar histórico'),
                  subtitle: const Text('Arquivos .tcx, .gpx ou .zip'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ImportScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.gps_fixed_rounded),
                  title: const Text('Diagnóstico da gravação'),
                  subtitle: const Text('O que o GPS registrou no último treino'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _showDiag,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.cloud_sync_outlined),
                  title: const Text('Backup no pCloud'),
                  subtitle: Text(!PCloudService.configured
                      ? 'Aguardando aprovação da pCloud'
                      : app.pcloudConnected
                          ? (app.cloudWaitingWifi
                              ? 'Aguardando Wi-Fi'
                              : app.lastCloudBackup == null
                                  ? 'Conectado'
                                  : 'Último backup ${cloudWhen(app.lastCloudBackup!, sentence: true)}')
                          : 'Backup automático na nuvem'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CloudBackupScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: const Text('Exportar backup'),
                  subtitle: const Text('Todas as corridas e o perfil em um arquivo .zip'),
                  enabled: !_busy,
                  onTap: _backup,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.settings_backup_restore),
                  title: const Text('Restaurar backup'),
                  subtitle: const Text('Não duplica corridas que já existem'),
                  enabled: !_busy,
                  onTap: _restore,
                ),
                if (_busy) const LinearProgressIndicator(),
              ],
            ),
          ),
          const SectionTitle('Aparência e mensagens'),
          PaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _ChoiceTile<IntroMode>(
                  icon: Icons.auto_awesome_outlined,
                  title: 'Animação de abertura',
                  value: app.introMode,
                  options: const [
                    (IntroMode.always, 'Sempre', 'Toda vez que você abre o app'),
                    (IntroMode.daily, '1× por dia', 'Só na primeira abertura do dia'),
                    (IntroMode.off, 'Desligada', 'Abre direto no Início'),
                  ],
                  onChanged: app.setIntroMode,
                ),
                const Divider(height: 1),
                _ChoiceTile<int>(
                  icon: Icons.record_voice_over_outlined,
                  title: 'Avisos de voz na corrida',
                  value: app.voiceEveryKm,
                  options: [
                    for (final k in VoiceEveryPicker.runOptions)
                      (k, k == 1 ? 'A cada km' : 'A cada $k km', 'Tempo, distância e pace, na voz da Francisca'),
                  ],
                  onChanged: app.setVoiceEveryKm,
                ),
                const Divider(height: 1),
                _ChoiceTile<CoachStyle>(
                  icon: Icons.campaign_outlined,
                  title: 'Mensagens de incentivo',
                  value: app.coachStyle,
                  options: [for (final st in CoachStyle.values) (st, st.label, st.hint)],
                  onChanged: app.setCoachStyle,
                ),
              ],
            ),
          ),
          const SectionTitle('Sobre'),
          PaceCard(
            child: Text(
              'PACE — monitoramento de corrida de rua. Seus dados ficam só neste celular; '
              'faça backups com frequência. Mapas © colaboradores do OpenStreetMap. '
              'Calorias são estimativas e não substituem avaliação profissional.',
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
          ),
        ],
      ),
    );
  }
}

/// Ajuste com várias opções: mostra o valor atual e abre uma lista com explicação.
class _ChoiceTile<T> extends StatelessWidget {
  final IconData icon;
  final String title;
  final T value;
  final List<(T, String, String)> options;
  final ValueChanged<T> onChanged;
  const _ChoiceTile({required this.icon, required this.title, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final current = options.where((o) => o.$1 == value).firstOrNull ?? options.first;
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(current.$2, style: const TextStyle(color: PaceColors.mintBright, fontWeight: FontWeight.w700)),
      trailing: const Icon(Icons.unfold_more_rounded),
      onTap: () async {
        final picked = await showModalBottomSheet<T>(
          context: context,
          showDragHandle: true,
          builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                ),
                for (final o in options)
                  ListTile(
                    leading: Icon(
                      o.$1 == value ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                      color: o.$1 == value ? PaceColors.mint : null,
                    ),
                    title: Text(o.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(o.$3),
                    onTap: () => Navigator.pop(ctx, o.$1),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
        if (picked != null) onChanged(picked);
      },
    );
  }
}
