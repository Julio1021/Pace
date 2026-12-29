import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/exporters.dart';
import '../../domain/coach.dart';
import '../../services/pcloud.dart';
import '../../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/finish_picker.dart';
import '../widgets/goals_card.dart';
import '../widgets/pace_ui.dart';
import '../widgets/race_bib.dart';
import '../widgets/rec_diag_sheet.dart';
import '../widgets/scene_scroll.dart';
import '../widgets/settings.dart';
import '../widgets/voice_every.dart';
import '../world/sky_now.dart';
import '../world/trail.dart';
import '../world/trail_scene.dart';
import 'achievements_screen.dart';
import 'cloud_backup_screen.dart';
import 'dark_screen.dart';
import 'import_screen.dart';
import 'plans_screen.dart';
import 'profile_edit_screen.dart';
import 'records_screen.dart';
import 'reminders_screen.dart';

/// Perfil: o seu número de peito e todos os ajustes.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _holder = GlobalKey<BibHolderState>();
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

  void _open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final sky = skyNow(app, DateTime.now()).sky;
    final k = MediaQuery.textScalerOf(context).scale(10) / 10;
    return Scaffold(
      body: LayoutBuilder(builder: (context, c) {
        final top = MediaQuery.paddingOf(context).top;
        final bib = BibLayout(width: c.maxWidth, top: top + 24 + BibLayout.peek, k: k.clamp(1.0, 1.5));
        final ground = bib.bottom + 20, sheetTop = ground + 18;
        final unit = c.maxWidth / 360 * 1.15, street = ground - Trail.feet * unit;
        final base = sheetTop + 46, depth = SceneScroll.depth(context, base);
        return SceneScroll(
          sky: sky,
          sceneHeight: base,
          sheetTop: sheetTop,
          onTapScene: (at) => _holder.currentState?.tapAt(at),
          scene: SizedBox(
            height: depth ?? base,
            child: Stack(
              children: [
                Positioned.fill(
                  child: TrailScene(
                    shallow: depth == null ? null : base,
                    sky: sky,
                    horizon: street - 26,
                    ground: street,
                    scale: unit,
                    cam: () => Trail.ipe - 20,
                    body: Offset(0.44, (top + 62) / (street - 26)),
                    birds: false,
                  ),
                ),
                Positioned(top: 0, left: 0, right: 0, height: base, child: BibHolder(key: _holder, layout: bib, groundY: ground)),
              ],
            ),
          ),
          header: SizedBox(
            width: c.maxWidth,
            child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(left: 20, top: top + 14, child: Text('Perfil', style: wideStyle(25, color: Colors.white))),
              Padding(
                padding: EdgeInsets.only(top: bib.top, left: BibLayout.side),
                child: RaceBib(layout: bib, who: app.profile, runs: app.lifetime.count, since: app.firstRunDate, onTap: () => _open(const ProfileEditScreen())),
              ),
              Positioned(left: 0, top: bib.top, child: BibPaws(layout: bib)),
            ],
          )),
          sheet: _sheet(app),
        );
      }),
    );
  }

  Widget _sheet(AppState app) {
    final p = Pal.of(context);
    final who = app.profile;
    final life = app.lifetime;
    final goals = [
      'Semana ${Fmt.integer(who.weeklyGoalKm)} km',
      if (who.monthlyGoalKm > 0) 'mês ${Fmt.integer(who.monthlyGoalKm)} km',
      if (who.yearlyGoalKm > 0) 'ano ${Fmt.integer(who.yearlyGoalKm)} km',
    ].join(', ');
    final got = app.badges.where((b) => b.unlocked).length;
    final cloud = !PCloudService.configured
        ? 'Aguardando aprovação da pCloud'
        : app.pcloudConnected
            ? (app.cloudWaitingWifi
                ? 'Aguardando Wi-Fi'
                : app.lastCloudBackup == null
                    ? 'Conectado'
                    : 'Último backup ${cloudWhen(app.lastCloudBackup!, sentence: true)}')
            : 'Cópia automática na nuvem';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FigureGrid(
          children: [
            Figure(value: Fmt.integer(life.distanceM / 1000), label: 'km corridos'),
            Figure(value: Fmt.durationLong(life.movingSec), label: 'correndo'),
            Figure(value: Fmt.integer(life.activeDays), label: 'dias de corrida'),
            Figure(value: Fmt.km(life.longestM, decimals: 1), label: 'km na mais longa'),
            Figure(value: Fmt.pace(life.bestPace), label: 'por km, na melhor'),
            Figure(value: Fmt.pace(life.avgPace), label: 'por km, em média'),
          ],
        ),
        if (who.weightKg == null) ...[
          const SizedBox(height: 16),
          Text('Sem peso no perfil, as calorias são estimadas para 70 kg.', style: TextStyle(fontSize: 14, height: 1.4, color: p.muted)),
        ],
        const SectionTitle('Treino'),
        SettingGroup(
          indent: SettingGroup.gems,
          children: [
            SettingRow(leading: const GemIcon(Icons.flag_rounded, Bloom.guara), title: 'Metas', subtitle: goals, opens: true, onTap: () => editGoals(context)),
            SettingRow(leading: const GemIcon(Icons.event_note_rounded, Bloom.leaf), title: 'Plano de treino', subtitle: app.plan?.plan?.name ?? 'Nenhum em andamento', opens: true, onTap: () => _open(const PlansScreen())),
            SettingRow(leading: const GemIcon(Icons.timer_rounded, Bloom.goldIpe), title: 'Recordes', subtitle: 'Melhores tempos e marcas', opens: true, onTap: () => _open(const RecordsScreen())),
            SettingRow(leading: const GemIcon(Icons.military_tech_rounded, Bloom.pinkIpe), title: 'Medalhas', subtitle: '$got de ${app.badges.length}', opens: true, onTap: () => _open(const AchievementsScreen())),
            SettingRow(leading: const GemIcon(Icons.notifications_rounded, Bloom.hydrangea), title: 'Lembretes', subtitle: app.reminders.reminder ? 'Ligados' : 'Desligados', opens: true, onTap: () => _open(const RemindersScreen())),
          ],
        ),
        const SectionTitle('Durante a corrida'),
        SettingGroup(
          indent: SettingGroup.gems,
          children: [
            SettingChoice<int>(
              leading: const GemIcon(Icons.record_voice_over_rounded, Bloom.lake),
              title: 'Avisos de voz',
              value: app.voiceEveryKm,
              options: [
                for (final k in VoiceEveryRow.runOptions) (value: k, label: k == 1 ? 'A cada km' : 'A cada $k km', hint: 'Tempo, distância e ritmo, na voz da Francisca'),
              ],
              onChanged: app.setVoiceEveryKm,
            ),
            SettingChoice<CoachStyle>(
              leading: const GemIcon(Icons.favorite_rounded, Bloom.pinkIpe),
              title: 'Frases de incentivo',
              value: app.coachStyle,
              options: [for (final st in CoachStyle.values) (value: st, label: st.label, hint: st.hint)],
              onChanged: app.setCoachStyle,
            ),
            SettingRow(leading: const GemIcon(Icons.bedtime_rounded, Bloom.jacaranda), title: 'Gravação com a tela apagada', subtitle: 'Ajustes e teste de 10 minutos', opens: true, onTap: () => _open(const DarkScreen())),
          ],
        ),
        const SectionTitle('Aplicativo'),
        SettingGroup(
          indent: SettingGroup.gems,
          children: [
            SettingRow(
              leading: const GemIcon(Icons.water_drop_rounded, Bloom.hydrangea),
              title: 'Vidro das telas',
              end: 12,
              onTap: () => pickFinish(context),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(app.finish.label, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600, color: p.greenText)),
                  const SizedBox(width: 2),
                  Icon(Icons.unfold_more_rounded, size: 20, color: p.muted),
                ],
              ),
            ),
            SettingSwitch(
              leading: GemIcon(Icons.eco_rounded, Greens.lime.vivid, ink: PaceColors.onVivid),
              title: 'Verde-limão',
              subtitle: 'Troca o verde dos gráficos, trajetos e botões',
              value: app.accent == Accent.lime,
              onChanged: (v) {
                HapticFeedback.mediumImpact();
                app.setAccent(v ? Accent.lime : Accent.mint);
              },
            ),
            SettingChoice<IntroMode>(
              leading: const GemIcon(Icons.auto_awesome_rounded, Bloom.goldIpe),
              title: 'Animação de abertura',
              value: app.introMode,
              options: const [
                (value: IntroMode.always, label: 'Sempre', hint: 'Toda vez que você abre o app'),
                (value: IntroMode.daily, label: 'Uma vez por dia', hint: 'Só na primeira abertura do dia'),
                (value: IntroMode.off, label: 'Desligada', hint: 'Abre direto no Início'),
              ],
              onChanged: app.setIntroMode,
            ),
            SettingSwitch(
              leading: const GemIcon(Icons.wb_twilight_rounded, Bloom.lake),
              title: 'Luz acompanha o celular',
              subtitle: 'O brilho do vidro se mexe quando você inclina o aparelho',
              value: app.movingLight,
              onChanged: app.setMovingLight,
            ),
          ],
        ),
        const SectionTitle('Seus dados'),
        if (_busy) const Padding(padding: EdgeInsets.only(bottom: 14), child: LaneBusy()),
        SettingGroup(
          indent: SettingGroup.gems,
          children: [
            SettingRow(leading: const GemIcon(Icons.cloud_rounded, Bloom.hydrangea), title: 'Backup no pCloud', subtitle: cloud, opens: true, onTap: () => _open(const CloudBackupScreen())),
            SettingRow(leading: const GemIcon(Icons.file_download_rounded, Bloom.leaf), title: 'Importar histórico', subtitle: 'Arquivos .tcx, .gpx ou .zip', opens: true, onTap: () => _open(const ImportScreen())),
            SettingRow(leading: const GemIcon(Icons.file_upload_rounded, Bloom.lake), title: 'Exportar backup', subtitle: 'Todos os treinos e o perfil num arquivo .zip', onTap: _busy ? null : _backup),
            SettingRow(leading: const GemIcon(Icons.settings_backup_restore_rounded, Bloom.goldIpe), title: 'Restaurar backup', subtitle: 'De um arquivo .zip, sem duplicar treinos', onTap: _busy ? null : _restore),
            SettingRow(leading: const GemIcon(Icons.monitor_heart_rounded, Bloom.jacaranda), title: 'Diagnóstico da gravação', subtitle: 'O que o GPS registrou no último treino', opens: true, onTap: () => showRecDiag(context)),
          ],
        ),
        const SizedBox(height: 26),
        Text(
          'Seus treinos ficam só neste celular e nos backups que você fizer. '
          'Mapas de colaboradores do OpenStreetMap. As calorias são estimativas e não substituem avaliação profissional.',
          style: TextStyle(fontSize: 13.5, height: 1.45, color: p.muted),
        ),
      ],
    );
  }
}
