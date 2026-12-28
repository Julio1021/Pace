import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../domain/dark_test.dart';
import '../../services/phone.dart';
import '../../services/recorder.dart';
import '../../state/app_state.dart';
import '../../state/dark_controller.dart';
import '../widgets/common.dart';
import '../widgets/guara.dart';
import '../widgets/pace_ui.dart';
import '../widgets/phone_checks.dart';
import '../widgets/rec_diag_sheet.dart';
import '../widgets/settings.dart';
import '../widgets/sub_page.dart';

/// Gravação com a tela apagada: o que o celular precisa liberar e o teste de
/// 10 minutos que mostra se ele cumpre.
class DarkScreen extends StatefulWidget {
  /// Só para os prints: situação do celular sem o Android de verdade.
  final PhoneStatus? status;
  const DarkScreen({super.key, this.status});

  @override
  State<DarkScreen> createState() => _DarkScreenState();
}

class _DarkScreenState extends State<DarkScreen> with WidgetsBindingObserver {
  late final DarkController _test = DarkController(context.read<AppState>().db)..load();
  late PhoneStatus? _phone = widget.status;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _read();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _test.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _read();
  }

  Future<void> _read() async {
    if (widget.status != null) return;
    final s = await PhoneStatus.read();
    if (mounted) setState(() => _phone = s);
  }

  Future<void> _start() async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      final ok = perm == LocationPermission.always || perm == LocationPermission.whileInUse;
      if (!ok) {
        if (mounted) showSnack(context, 'O teste precisa da permissão de localização.');
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        await PhoneStatus.open('location');
        return;
      }
      if (!await _test.start() && mounted) showSnack(context, 'O gravador não ligou. Feche e abra o PACE e tente de novo.');
    } catch (_) {
      if (mounted) showSnack(context, 'Não deu para começar o teste neste aparelho.');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = _phone;
    final busy = context.select<Recorder, bool>((r) => r.isActive);
    return SubPage(
      title: 'Gravação com a tela apagada',
      intro: 'Quem grava o GPS é um processo separado, que continua mesmo se o app fechar ou travar.',
      art: const Guara(pose: GuaraPose.sleep, size: 92),
      children: [
        const SectionTitle('Teste de 10 minutos', top: 24),
        ListenableBuilder(
          listenable: _test,
          builder: (context, _) => _TestCard(test: _test, busy: busy, starting: _starting, onStart: _start),
        ),
        const SectionTitle('O que o celular precisa liberar'),
        if (phone != null)
          PhoneCheckList(
            checks: phone.checks,
            onChanged: _read,
            extra: [
              if (phone.duraSpeed)
                SettingRow(
                  leading: Icon(Icons.info_rounded, size: 28, color: Pal.of(context).muted),
                  title: 'DuraSpeed',
                  subtitle: 'Este celular tem um gerenciador que encerra apps em segundo plano. Deixe o PACE liberado nele.',
                  trailing: TextButton(onPressed: () => PhoneStatus.open('duraspeed'), child: const Text('Abrir')),
                ),
            ],
          ),
        const SectionTitle('Nos treinos'),
        SettingGroup(
          children: [
            SettingRow(
              title: 'Diagnóstico da gravação',
              subtitle: 'Quanto do último treino teve GPS e por que faltou',
              opens: true,
              onTap: () => showRecDiag(context),
            ),
          ],
        ),
      ],
    );
  }
}

String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _span(int sec) => sec < 90 ? '$sec segundos' : '${(sec / 60).round()} minutos';

/// O placar do teste, escuro como a tela apagada.
class _TestCard extends StatelessWidget {
  final DarkController test;
  final bool busy, starting;
  final VoidCallback onStart;
  const _TestCard({required this.test, required this.busy, required this.starting, required this.onStart});

  static const _soft = TextStyle(fontSize: 15, height: 1.42, color: Color(0xFFCFE3DA));

  @override
  Widget build(BuildContext context) {
    final t = test.test, r = t?.result;
    return Slab(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (t == null) ...[
            const Text(
              'Comece o teste, apague a tela e guarde o celular no bolso, de preferência ao ar livre. '
              'Em 10 minutos ele vibra e mostra quantas posições do GPS chegaram.',
              style: _soft,
            ),
            const SizedBox(height: 18),
            _button('Começar o teste'),
          ] else if (r == null)
            ..._running(context, t)
          else
            ..._done(t, r),
        ],
      ),
    );
  }

  Widget _button(String text) => FilledButton(
        style: goStyle,
        onPressed: busy || starting ? null : onStart,
        child: Text(busy ? 'Termine o treino primeiro' : text),
      );

  List<Widget> _running(BuildContext context, DarkTest t) {
    final now = DateTime.now();
    final end = now.isAfter(t.to) ? t.to : now;
    final sec = end.difference(t.from).inSeconds.clamp(1, DarkTest.length.inSeconds);
    return [
      _score(test.coveredNow.clamp(0, sec), sec, 'posições até agora'),
      const SizedBox(height: 16),
      _Strip(slices: DarkResult.slicesOf(test.lines, from: t.from, until: end), from: t.from, to: t.to),
      const SizedBox(height: 14),
      Text('Pode apagar a tela e guardar o celular. O teste termina às ${_hm(t.to)}.', style: _soft),
      const SizedBox(height: 6),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: PaceColors.mintBright),
          onPressed: test.cancel,
          child: const Text('Cancelar o teste'),
        ),
      ),
    ];
  }

  List<Widget> _done(DarkTest t, DarkResult r) {
    final (title, body) = darkText(r);
    return [
      Text(title, style: wideStyle(21, color: Colors.white, height: 1.15)),
      const SizedBox(height: 8),
      Text(body, style: _soft),
      const SizedBox(height: 16),
      _score(r.covered, r.expected, 'posições do GPS'),
      const SizedBox(height: 14),
      _Strip(slices: r.slices, from: t.from, to: t.to),
      const SizedBox(height: 18),
      _button('Fazer de novo'),
    ];
  }

  Widget _score(int got, int of, String what) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: Text.rich(
                TextSpan(
                  text: '$got',
                  style: numStyle(58, color: Colors.white, height: 1),
                  children: [TextSpan(text: ' de $of', style: numStyle(30, color: const Color(0xFFA9C0B7), height: 1))],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Text(what, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFFA9C0B7))),
          ),
        ],
      );
}

/// O resultado em palavras: o que aconteceu e o que fazer.
(String, String) darkText(DarkResult r) {
  const redo = 'Veja os ajustes abaixo e refaça o teste.';
  return switch (r.verdict) {
    DarkVerdict.perfect => ('Passou no teste', 'O GPS ficou ligado o tempo todo com a tela apagada. Pode guardar o celular no bolso e correr.'),
    DarkVerdict.weak => (
        'A gravação não parou, mas faltou sinal',
        'O PACE ficou ligado o tempo todo. O GPS é que não achou satélites suficientes: refaça ao ar livre.',
      ),
    DarkVerdict.gpsCut => (
        'O celular desligou o GPS',
        'Com a tela apagada ele ficou ${_span(r.offSec)} desligado. '
            '${r.saver ? 'É a economia de bateria que faz isso: deixe ela desligada nos treinos.' : redo}',
      ),
    DarkVerdict.revived => (
        'O celular encerrou a gravação, e ela voltou',
        'Ela voltou sozinha${r.restarts > 1 ? ' nas ${r.restarts} vezes' : ''}, mas ficou ${_span(r.downSec)} fora do ar. $redo',
      ),
    DarkVerdict.died => (
        'O celular encerrou a gravação',
        r.stoppedAt == null
            ? 'Ela ficou ${_span(r.downSec)} fora do ar. $redo'
            : 'Ela parou às ${_hm(r.stoppedAt!)} e não voltou. $redo',
      ),
    DarkVerdict.lit => ('Refaça com a tela apagada', 'O GPS funcionou, mas a tela ficou acesa boa parte do tempo, e é com ela apagada que alguns celulares cortam a gravação.'),
    DarkVerdict.unlocated => ('A localização foi desligada', 'Alguém ou alguma economia desligou a localização do celular no meio do teste. Ligue de novo e refaça.'),
    DarkVerdict.cancelled => ('Teste interrompido', 'Outra gravação começou antes do fim. Refaça quando puder deixar o celular quieto por 10 minutos.'),
  };
}

/// Os 10 minutos em barras de 10 s: cheia = chegou posição em todos os segundos.
class _Strip extends StatelessWidget {
  final List<double> slices;
  final DateTime from, to;
  const _Strip({required this.slices, required this.from, required this.to});

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(fontSize: 13, color: Color(0xFFA9C0B7));
    final full = slices.where((s) => s >= 0.8).length;
    return Semantics(
      label: 'GPS completo em $full de ${slices.length} trechos de 10 segundos',
      excludeSemantics: true,
      child: Column(
        children: [
          SizedBox(
            height: 34,
            width: double.infinity,
            child: CustomPaint(painter: _StripPainter(slices, to.difference(from).inSeconds ~/ DarkResult.slice.inSeconds)),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [Text(_hm(from), style: label), Text(_hm(to), style: label)],
          ),
        ],
      ),
    );
  }
}

class _StripPainter extends CustomPainter {
  final List<double> slices;
  final int count;
  const _StripPainter(this.slices, this.count);

  @override
  void paint(Canvas canvas, Size size) {
    if (count <= 0) return;
    final step = size.width / count, w = step * 0.62;
    final rail = Paint()..color = const Color(0xFF1D4034);
    final good = Paint()..color = PaceColors.mintBright;
    final poor = Paint()..color = PaceColors.youBright;
    for (var i = 0; i < count; i++) {
      final x = i * step + (step - w) / 2;
      RRect bar(double h) => RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, w, h), Radius.circular(w / 2));
      if (i >= slices.length) {
        canvas.drawRRect(bar(5), rail);
        continue;
      }
      final v = slices[i];
      canvas.drawRRect(bar(size.height), rail);
      if (v > 0) canvas.drawRRect(bar((size.height * v).clamp(w, size.height)), v >= 0.8 ? good : poor);
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) => old.slices.length != slices.length || old.count != count || !identical(old.slices, slices);
}
