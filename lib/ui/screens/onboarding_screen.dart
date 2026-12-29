import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/exporters.dart';
import '../../domain/models.dart';
import '../../services/pcloud.dart';
import '../../state/app_state.dart';
import '../glass/backdrop.dart';
import '../widgets/common.dart';
import '../widgets/goal_editor.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import '../widgets/pickers.dart';
import '../widgets/scene_scroll.dart';
import '../widgets/settings.dart';
import '../world/journey.dart';
import '../world/sky_now.dart';

/// Primeira abertura: o cadastro é a primeira corrida. O Guará larga na tela
/// de boas-vindas, passa por uma placa a cada resposta e chega no fim. Também
/// permite restaurar um backup (pCloud ou arquivo) para quem troca de celular.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

const _levels = [
  (name: 'Iniciante', desc: 'Estou começando ou voltando a correr', goal: 10.0),
  (name: 'Intermediário', desc: 'Corro com frequência, até uns 10 km', goal: 20.0),
  (name: 'Avançado', desc: 'Treino forte e faço provas de 21 km ou mais', goal: 35.0),
];

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _page = 0; // 0 boas-vindas, 1 nome, 2 você, 3 experiência, 4 meta, 5 pronto
  static const _last = 5;

  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  DateTime? _birth;
  double? _height;
  double? _weight;
  String? _sex;
  String _level = 'Iniciante';
  double _goal = 10;
  bool _goalTouched = false;
  bool _busy = false;

  String get _first => _name.text.trim().split(RegExp(r'\s+')).first;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _go(int p) {
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    setState(() => _page = p);
    if (p == 1) {
      // O teclado sobe quando o Guará chega à placa.
      Future<void>.delayed(const Duration(milliseconds: 1050), () {
        if (mounted && _page == 1) _nameFocus.requestFocus();
      });
    }
  }

  Future<void> _finish() async {
    setState(() => _busy = true);
    final app = context.read<AppState>();
    await app.saveProfile(UserProfile(
      name: _name.text.trim(),
      birthDate: _birth,
      heightCm: _height,
      weightKg: _weight,
      sex: _sex,
      level: _level,
      weeklyGoalKm: _goal,
    ));
    // A RootGate troca para o app assim que o perfil fica completo.
  }

  // ---------------- Restaurar backup ----------------

  Future<void> _restoreSheet() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SheetBody(
        title: 'Trazer meus treinos',
        child: SettingGroup(
          indent: SettingGroup.gems,
          children: [
            if (PCloudService.configured)
              SettingRow(leading: const GemIcon(Icons.cloud_rounded, Bloom.hydrangea), title: 'Do pCloud', subtitle: 'Conecta e restaura a cópia mais recente', opens: true, onTap: () => Navigator.pop(ctx, 0)),
            SettingRow(leading: const GemIcon(Icons.folder_zip_rounded, Bloom.goldIpe), title: 'De um arquivo de backup', subtitle: 'O .zip exportado pelo PACE', opens: true, onTap: () => Navigator.pop(ctx, 1)),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final app = context.read<AppState>();
    setState(() => _busy = true);
    try {
      ({int restored, int skipped}) r;
      if (choice == 0) {
        await app.connectPCloud(backupNow: false);
        final c = app.pcloud;
        if (c == null) throw PCloudException(app.cloudError ?? 'A conexão com o pCloud não foi concluída.');
        final list = await c.list();
        if (list.isEmpty) throw const PCloudException('Nenhum backup do PACE encontrado no seu pCloud.');
        r = await app.restoreFromCloud(list.first.fileId);
      } else {
        final file = await FilePicker.pickFile(type: FileType.any);
        if (file == null) return;
        r = await BackupCodec.restore(app.db, await file.readAsBytes());
        app.profile = await app.db.getProfile();
        await app.reload();
      }
      if (!mounted) return;
      showSnack(context, 'Bem-vindo de volta! ${r.restored} treinos restaurados.');
      if (!app.profile.isComplete) _go(1); // backup sem perfil: segue o cadastro
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (mounted) showSnack(context, 'Não foi possível restaurar: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBirth() async {
    final now = DateTime.now();
    final d = await pickDate(context, title: 'Data de nascimento', start: _birth ?? DateTime(now.year - 30), firstYear: 1920, last: now);
    if (d != null) setState(() => _birth = d);
  }

  Future<void> _typeNumber({required String title, required String unit, double? value, required double min, required double max, required ValueChanged<double> onOk}) async {
    final c = TextEditingController(text: value == null ? '' : Fmt.km(value * 1000, decimals: value % 1 == 0 ? 0 : 1));
    String? error;
    final v = await showGlass<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => GlassDialog(
          title: Text(title),
          content: TextField(
            controller: c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            decoration: InputDecoration(suffixText: unit, error: fieldError(ctx, error)),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            GemButton(
              onPressed: () {
                final n = double.tryParse(c.text.trim().replaceAll(',', '.'));
                if (n == null || n < min || n > max) {
                  set(() => error = 'Entre ${min.round()} e ${max.round()} $unit');
                  return;
                }
                Navigator.pop(ctx, n);
              },
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
    if (v != null) onOk(v);
  }

  // ---------------- Interface ----------------

  static GuaraPose _pose(int stop) => switch (stop) {
        0 => GuaraPose.wave,
        1 => GuaraPose.idle,
        2 => GuaraPose.wave,
        3 => GuaraPose.stretch,
        4 => GuaraPose.ready,
        _ => GuaraPose.celebrate,
      };

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final pad = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final sky = skyNow(app, DateTime.now()).sky, p = Pal.of(context);
    final move = motionOn(context) ? const Duration(milliseconds: 420) : Duration.zero;
    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _page > 0 && _page < _last) _go(_page - 1);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBars(lightStatus: true, nav: p.bg),
        child: SceneGlass(
          sky: sky,
          builder: (context, scene) => Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: p.bg,
            body: LayoutBuilder(builder: (context, c) {
              // A trilha termina onde o papel começa; se o papel cresce (ou o
              // teclado sobe), a paisagem sobe junto.
              final anchor = c.maxHeight - 190;
              return Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    child: CustomMultiChildLayout(
                      delegate: SceneOverSheet(anchor, through: p.clear),
                      children: [
                        LayoutId(
                          id: 'scene',
                          child: scene(JourneyScene(
                            sky: sky,
                            stop: _page,
                            stops: _last,
                            pose: _pose,
                            anchor: anchor,
                            shallow: p.clear ? c.maxHeight : null,
                            // O nome do app, mais o quanto a cena sobe com o papel da largada.
                            clear: _page == 0 ? pad.top + 275 : 0,
                          )),
                        ),
                        LayoutId(
                          id: 'sheet',
                          child: AnimatedPadding(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOut,
                            padding: EdgeInsets.only(bottom: keyboard),
                            child: GlassSheet(
                              child: _Resize(
                                duration: move,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(maxHeight: (c.maxHeight - keyboard) * 0.72),
                                  child: SingleChildScrollView(
                                    key: ValueKey(_page),
                                    padding: EdgeInsets.fromLTRB(20, 24, 20, 16 + (keyboard > 0 ? 0 : pad.bottom)),
                                    child: _step(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _sceneText(pad.top, roomy: (c.maxHeight - pad.bottom) / (MediaQuery.textScalerOf(context).scale(10) / 10) > 690),
                  if (_busy) const Positioned.fill(child: ColoredBox(color: Color(0x5907140F), child: Center(child: CircularProgressIndicator(color: Colors.white)))),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  /// O que vai escrito no céu: o nome do app na largada, a volta nas paradas.
  Widget _sceneText(double top, {required bool roomy}) {
    if (_page > 0 && _page < _last) {
      return Positioned(
        top: top + 6,
        left: 6,
        child: IconButton(tooltip: 'Voltar', onPressed: () => _go(_page - 1), icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
      );
    }
    if (_page == _last) return const SizedBox();
    return Positioned(
      top: top + 34,
      left: 20,
      right: 20,
      child: IgnorePointer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text('PACE', textScaler: TextScaler.noScaling, style: wideStyle(roomy ? 84 : 50, color: Colors.white, height: 1))),
            if (roomy) ...[
              const SizedBox(height: 6),
              const Text('Cada corrida, bem guardada.', style: TextStyle(fontSize: 19, height: 1.3, fontWeight: FontWeight.w600, color: Colors.white)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _step() => switch (_page) {
        0 => _welcome(),
        1 => _nameStep(),
        2 => _aboutStep(),
        3 => _levelStep(),
        4 => _goalStep(),
        _ => _doneStep(),
      };

  Widget _layout({required String title, String? text, List<Widget> children = const [], required List<Widget> actions}) {
    final p = Pal.of(context);
    final style = wideStyle(24, color: p.ink);
    final lines = balanceLines(title, style, MediaQuery.sizeOf(context).width - 40, MediaQuery.textScalerOf(context));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(lines, style: style)),
        if (text != null) ...[
          const SizedBox(height: 6),
          Text(text, style: TextStyle(fontSize: 16, height: 1.42, color: p.muted)),
        ],
        const SizedBox(height: 18),
        ...children,
        if (children.isNotEmpty) const SizedBox(height: 18),
        ...actions,
      ],
    );
  }

  Widget _welcome() => _layout(
        title: 'Oi! Eu sou o Guará.',
        text: 'Corro do seu lado: marco o caminho, aviso o ritmo e comemoro cada quilômetro. Vamos nos conhecer em quatro paradas?',
        actions: [
          GemButton(onPressed: () => _go(1), child: const Text('Vamos começar')),
          const SizedBox(height: 4),
          TextButton(onPressed: _busy ? null : _restoreSheet, child: const Text('Já uso o PACE: trazer meus treinos', textAlign: TextAlign.center)),
        ],
      );

  Widget _nameStep() {
    final ok = _name.text.trim().isNotEmpty;
    return _layout(
      title: 'Como posso te chamar?',
      children: [
        TextField(
          controller: _name,
          focusNode: _nameFocus,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => ok ? _go(2) : null,
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: Pal.of(context).ink),
          decoration: const InputDecoration(hintText: 'Seu nome'),
        ),
      ],
      actions: [GemButton(onPressed: ok ? () => _go(2) : null, child: const Text('Continuar'))],
    );
  }

  Widget _aboutStep() {
    final p = Pal.of(context);
    String num(double v) => (v % 1 == 0 ? v.round().toString() : v.toStringAsFixed(1)).replaceAll('.', ',');
    Widget value(String? v, String unit) => v == null
        ? Text('Informar', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.greenText))
        : Text.rich(numSpan('$v$unit', 24, color: p.ink, unit: 0.6));
    final empty = _birth == null && _height == null && _weight == null;
    return _layout(
      title: _first.isEmpty ? 'Prazer!' : 'Prazer, $_first!',
      text: 'Isto entra só na conta das calorias. Se preferir, deixe para depois.',
      children: [
        SettingGroup(
          children: [
            SettingRow(title: 'Nascimento', onTap: _pickBirth, trailing: value(_birth == null ? null : Fmt.date(_birth!), '')),
            SettingRow(
              title: 'Altura',
              trailing: value(_height == null ? null : '${_height!.round()}', ' cm'),
              onTap: () => _typeNumber(title: 'Altura', unit: 'cm', value: _height, min: 100, max: 250, onOk: (v) => setState(() => _height = v)),
            ),
            SettingRow(
              title: 'Peso',
              trailing: value(_weight == null ? null : num(_weight!), ' kg'),
              onTap: () => _typeNumber(title: 'Peso', unit: 'kg', value: _weight, min: 25, max: 250, onOk: (v) => setState(() => _weight = v)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Sexo', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 11,
          children: [
            for (final (v, l) in const [('Feminino', 'Feminino'), ('Masculino', 'Masculino'), (null, 'Prefiro não dizer')])
              PickPill(text: l, selected: _sex == v, onTap: () => setState(() => _sex = v)),
          ],
        ),
      ],
      actions: [GemButton(onPressed: () => _go(3), child: Text(empty ? 'Pular por enquanto' : 'Continuar'))],
    );
  }

  Widget _levelStep() {
    return _layout(
      title: 'Como estão suas corridas?',
      children: [
        SettingGroup(
          children: [
            for (final l in _levels)
              Semantics(
                selected: _level == l.name,
                child: SettingRow(
                  title: l.name,
                  subtitle: l.desc,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _level = l.name;
                      if (!_goalTouched) _goal = l.goal;
                    });
                  },
                  trailing: CheckGem(on: _level == l.name, size: 27),
                ),
              ),
          ],
        ),
      ],
      actions: [GemButton(onPressed: () => _go(4), child: const Text('Continuar'))],
    );
  }

  Widget _goalStep() {
    final p = Pal.of(context);
    final runs = _goal <= 10 ? 2 : (_goal <= 25 ? 3 : 4);
    final each = _goal / runs;
    return _layout(
      title: 'Quanto quer correr por semana?',
      children: [
        GoalEditor(
          byTime: false,
          presets: const [10, 15, 20, 25, 30, 40, 50],
          value: _goal,
          onChanged: (v) => setState(() {
            _goal = v;
            _goalTouched = true;
          }),
        ),
        const SizedBox(height: 14),
        Text(
          'Por exemplo, ${Fmt.countWord(runs)} corridas de ${Fmt.km(each * 1000, decimals: each % 1 == 0 ? 0 : 1)} km. Dá para mudar quando quiser.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15.5, height: 1.4, color: p.muted),
        ),
      ],
      actions: [GemButton(onPressed: () => _go(_last), child: const Text('Concluir'))],
    );
  }

  Widget _doneStep() {
    final g = Fmt.km(_goal * 1000, decimals: _goal % 1 == 0 ? 0 : 1);
    return _layout(
      title: _first.isEmpty ? 'Tudo pronto!' : 'Tudo pronto, $_first!',
      text: 'Sua meta é de $g km por semana. Se você já corre com outro app, traga o histórico em Perfil, Importar histórico.',
      actions: [GemButton(style: goStyle, onPressed: _busy ? null : _finish, child: const Text('Bora correr'))],
    );
  }
}

/// Muda de altura aos poucos quando o conteúdo troca (parado sem animações).
class _Resize extends StatelessWidget {
  final Duration duration;
  final Widget child;
  const _Resize({required this.duration, required this.child});

  @override
  Widget build(BuildContext context) => duration == Duration.zero
      ? child
      : AnimatedSize(duration: duration, curve: Curves.easeInOutCubic, alignment: Alignment.topCenter, child: child);
}
