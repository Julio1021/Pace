import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../domain/reminders.dart';
import '../../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/guara.dart';
import '../widgets/pickers.dart';
import '../widgets/settings.dart';
import '../widgets/sub_page.dart';

/// Lembretes: hora de correr, meta quase batida e resumo da semana.
class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});

  static const _days = [
    (DateTime.monday, 'seg', 'segunda'),
    (DateTime.tuesday, 'ter', 'terça'),
    (DateTime.wednesday, 'qua', 'quarta'),
    (DateTime.thursday, 'qui', 'quinta'),
    (DateTime.friday, 'sex', 'sexta'),
    (DateTime.saturday, 'sáb', 'sábado'),
    (DateTime.sunday, 'dom', 'domingo'),
  ];

  static String _hm(int h, int m) => '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

  Future<void> _set(BuildContext context, ReminderSettings r) async {
    if (r.reminder || r.goalNudge || r.weeklySummary) {
      try {
        await ph.Permission.notification.request();
      } catch (_) {}
    }
    if (context.mounted) await context.read<AppState>().setReminders(r);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final r = app.reminders;
    final p = Pal.of(context);
    final sug = ReminderSettings.suggested(app.activities, DateTime.now());
    final habit = app.activities.length >= 3 && (sug.hour != r.hour || sug.minute != r.minute || sug.days.length != r.days.length || !sug.days.containsAll(r.days));
    return SubPage(
      title: 'Lembretes',
      intro: 'O Guará chama na hora certa, no máximo uma vez por dia.',
      art: const Guara(pose: GuaraPose.wave, size: 92, waves: 2),
      children: [
        const SectionTitle('Hora de correr', top: 24),
        SettingGroup(
          children: [
            SettingSwitch(
              leading: const GemIcon(Icons.directions_run_rounded, Bloom.guara),
              title: 'Lembrete para correr',
              subtitle: app.plan != null ? 'Mostra o treino do seu plano' : 'Nos dias e no horário escolhidos',
              value: r.reminder,
              onChanged: (v) => _set(context, r.copyWith(reminder: v)),
            ),
            if (r.reminder) ...[
              Semantics(
                button: true,
                label: 'Horário, ${_hm(r.hour, r.minute)}. Tocar para mudar.',
                excludeSemantics: true,
                child: InkWell(
                  onTap: () async {
                    final t = await pickTime(context, title: 'Hora do lembrete', start: TimeOfDay(hour: r.hour, minute: r.minute));
                    if (t != null && context.mounted) await _set(context, r.copyWith(hour: t.hour, minute: t.minute));
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(_hm(r.hour, r.minute), style: numStyle(78, color: p.ink, height: 1)),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 13),
                          child: Text('Mudar', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.mintText)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                child: Row(
                  children: [
                    for (final (d, short, name) in _days)
                      Expanded(
                        child: _Day(
                          text: short,
                          name: name,
                          on: r.days.contains(d),
                          onTap: () {
                            final s = {...r.days};
                            s.contains(d) ? s.remove(d) : s.add(d);
                            _set(context, r.copyWith(days: s));
                          },
                        ),
                      ),
                  ],
                ),
              ),
              if (habit)
                SettingRow(
                  leading: const GemIcon(Icons.schedule_rounded, Bloom.lake),
                  title: 'Usar o meu costume',
                  subtitle: 'Você tem corrido ${[
                    for (final (d, short, _) in _days)
                      if (sug.days.contains(d)) short
                  ].join(', ')}, às ${_hm(sug.hour, sug.minute)}',
                  opens: true,
                  onTap: () => _set(context, r.copyWith(hour: sug.hour, minute: sug.minute, days: sug.days)),
                ),
            ],
          ],
        ),
        const SectionTitle('Avisos da semana'),
        SettingGroup(
          indent: SettingGroup.gems,
          children: [
            SettingSwitch(
              leading: const GemIcon(Icons.flag_rounded, Bloom.leaf),
              title: 'Meta quase batida',
              subtitle: 'Sexta às 18h e domingo às 9h, quando faltar pouco',
              value: r.goalNudge,
              onChanged: (v) => _set(context, r.copyWith(goalNudge: v)),
            ),
            SettingSwitch(
              leading: const GemIcon(Icons.insights_rounded, Bloom.hydrangea),
              title: 'Resumo da semana',
              subtitle: 'Domingo às 20h: corridas, quilômetros, ritmo e meta',
              value: r.weeklySummary,
              onChanged: (v) => _set(context, r.copyWith(weeklySummary: v)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text('O Android pode atrasar um lembrete em alguns minutos para economizar bateria.', style: TextStyle(fontSize: 14, height: 1.4, color: p.muted)),
      ],
    );
  }
}

class _Day extends StatelessWidget {
  final String text, name;
  final bool on;
  final VoidCallback onTap;
  const _Day({required this.text, required this.name, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Semantics(
      label: name,
      selected: on,
      button: true,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(2.5),
        child: AspectRatio(
          aspectRatio: 1,
          child: GlassTap(
            spec: on ? GlassSpec.gem(PaceColors.vivid, thick: 2.5, tone: p.tone) : GlassSpec.blade(tone: p.tone),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(text, style: TextStyle(fontSize: 13.5, height: 1.1, fontWeight: on ? FontWeight.w700 : FontWeight.w600, color: on ? PaceColors.onVivid : (p.clear ? p.ink : p.muted))),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
