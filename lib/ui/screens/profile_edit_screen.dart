import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';
import '../../state/app_state.dart';
import '../widgets/settings.dart';
import '../widgets/sub_page.dart';

/// Edição do perfil do corredor.
class ProfileEditScreen extends StatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  State<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends State<ProfileEditScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _height;
  late final TextEditingController _weight;
  late final TextEditingController _goal;
  DateTime? _birth;
  String? _sex;
  late String _level;
  bool _saving = false;

  static const levels = ['Iniciante', 'Intermediário', 'Avançado'];

  @override
  void initState() {
    super.initState();
    final p = context.read<AppState>().profile;
    _name = TextEditingController(text: p.name);
    _height = TextEditingController(text: p.heightCm?.round().toString() ?? '');
    _weight = TextEditingController(text: p.weightKg == null ? '' : _num(p.weightKg!));
    _goal = TextEditingController(text: _num(p.weeklyGoalKm));
    _birth = p.birthDate;
    _sex = p.sex;
    _level = levels.contains(p.level) ? p.level : levels.first;
  }

  static String _num(double v) => v == v.roundToDouble() ? v.round().toString() : v.toString().replaceAll('.', ',');

  static double? _parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  @override
  void dispose() {
    _name.dispose();
    _height.dispose();
    _weight.dispose();
    _goal.dispose();
    super.dispose();
  }

  Future<void> _pickBirth() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _birth ?? DateTime(now.year - 30),
      firstDate: DateTime(1920),
      lastDate: now,
      helpText: 'Data de nascimento',
    );
    if (d != null) setState(() => _birth = d);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final app = context.read<AppState>();
    final h = _parse(_height.text);
    final w = _parse(_weight.text);
    final old = app.profile;
    final p = UserProfile(
      name: _name.text.trim(),
      birthDate: _birth,
      heightCm: h,
      weightKg: w,
      sex: _sex,
      level: _level,
      weeklyGoalKm: _parse(_goal.text) ?? 15,
      // As metas do mês e do ano são editadas em Metas; aqui só passam adiante.
      monthlyGoalKm: old.monthlyGoalKm,
      yearlyGoalKm: old.yearlyGoalKm,
    );
    await app.saveProfile(p);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final numFmt = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    Widget field(String label, Widget child) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Text(label, style: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600, color: p.ink)),
              ),
              child,
            ],
          ),
        );
    Widget pills<T>(List<(T, String)> all, T value, ValueChanged<T> set) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final (v, l) in all) PickPill(text: l, selected: v == value, onTap: () => setState(() => set(v)))],
        );
    return Form(
      key: _form,
      child: SubPage(
        title: 'Meu perfil',
        footer: FilledButton(onPressed: _saving ? null : _save, child: const Text('Salvar')),
        children: [
          const SizedBox(height: 22),
          field(
            'Nome',
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: p.ink),
              decoration: const InputDecoration(hintText: 'Seu nome'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe seu nome' : null,
            ),
          ),
          field(
            'Nascimento',
            Semantics(
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.tile),
                onTap: _pickBirth,
                child: InputDecorator(
                  decoration: const InputDecoration(suffixIcon: Icon(Icons.edit_calendar_rounded)),
                  child: Text(_birth == null ? 'Escolher a data' : Fmt.date(_birth!), style: TextStyle(fontSize: 17, height: 1.3, color: _birth == null ? p.muted : p.ink)),
                ),
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: field(
                  'Altura',
                  TextFormField(
                    controller: _height,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: numFmt,
                    decoration: const InputDecoration(suffixText: 'cm'),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final h = _parse(v);
                      return (h == null || h < 100 || h > 250) ? 'Entre 100 e 250' : null;
                    },
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: field(
                  'Peso',
                  TextFormField(
                    controller: _weight,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: numFmt,
                    decoration: const InputDecoration(suffixText: 'kg'),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final w = _parse(v);
                      return (w == null || w < 25 || w > 250) ? 'Entre 25 e 250' : null;
                    },
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Text('O peso entra só na conta das calorias.', style: TextStyle(fontSize: 14, height: 1.3, color: p.muted)),
          ),
          field(
            'Sexo',
            pills<String?>(const [('Feminino', 'Feminino'), ('Masculino', 'Masculino'), (null, 'Prefiro não informar')], _sex, (v) => _sex = v),
          ),
          field('Experiência', pills<String>([for (final l in levels) (l, l)], _level, (v) => _level = v)),
          field(
            'Meta por semana',
            TextFormField(
              controller: _goal,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: numFmt,
              decoration: const InputDecoration(suffixText: 'km'),
              validator: (v) {
                final g = _parse(v ?? '');
                return (g == null || g <= 0 || g > 500) ? 'Informe uma meta entre 1 e 500 km' : null;
              },
            ),
          ),
        ],
      ),
    );
  }
}
