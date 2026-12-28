import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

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

  Future<void> _share() async {
    final text = await _test.report(_phone?.summary ?? '');
    await SharePlus.instance.share(ShareParams(text: text, subject: 'Teste da tela apagada (PACE)'));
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
          builder: (context, _) => _TestCard(test: _test, busy: busy, starting: _starting, onStart: _start, onShare: _share),
        ),
        const SectionTitle('O que o celular precisa liberar'),
        if (phone != null)
          PhoneCheckList(
            checks: phone.checks,
            onChanged: _read,
            extra: [
              if (phone.duraSpeed)
                SettingRow(
                  leading: const Center(widthFactor: 1, heightFactor: 1, child: GemIcon(Icons.info_outline_rounded, Bloom.lake, size: 28, round: true)),
                  title: 'DuraSpeed',
                  subtitle: 'Este celular tem um gerenciador que encerra apps em segundo plano. Deixe o PACE liberado nele.',
                  trailing: TextButton(onPressed: () => PhoneStatus.open('duraspeed'), child: const Text('Abrir')),
                ),
            ],
          ),
        const SectionTitle('Nos treinos'),
        SettingGroup(
          indent: SettingGroup.gems,
          children: [
            SettingRow(
              leading: const GemIcon(Icons.monitor_heart_rounded, Bloom.jacaranda),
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
  final VoidCallback onStart, onShare;
  const _TestCard({required this.test, required this.busy, required this.starting, required this.onStart, required this.onShare});

  static const _soft = TextStyle(fontSize: 15, height: 1.42, color: Color(0xFFCFE3DA));

  @override
  Widget build(BuildContext context) {
    final t = test.test, r = t?.result;
    return Slab(
      // O botão de texto do fim já tem folga embaixo.
      padding: EdgeInsets.fromLTRB(20, 20, 20, t == null ? 22 : 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (t == null) ...[
            const Text(
              'Faça ao ar livre: dentro de casa o GPS não vê os satélites. Comece o teste, apague a tela e guarde o celular no bolso. '
              'Em 10 minutos ele vibra e mostra quantas posições chegaram.',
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

  Widget _button(String text) => GemButton(
        style: goStyle,
        onPressed: busy || starting ? null : onStart,
        child: Text(busy ? 'Termine o treino primeiro' : text),
      );

  List<Widget> _running(BuildContext context, DarkTest t) {
    final now = DateTime.now();
    final end = now.isAfter(t.to) ? t.to : now;
    final sec = end.difference(t.from).inSeconds.clamp(1, DarkTest.length.inSeconds);
    final blind = sec >= 40 && (test.usedNow ?? 4) < 4 && test.satNow < sec * 0.5;
    return [
      _score(test.satNow.clamp(0, sec), sec, 'posições do\nsatélite até agora'),
      const SizedBox(height: 16),
      _Strip(
        sat: DarkResult.slicesOf(test.lines, from: t.from, until: end, satOnly: true),
        all: DarkResult.slicesOf(test.lines, from: t.from, until: end),
        from: t.from,
        to: t.to,
      ),
      const SizedBox(height: 14),
      if (blind)
        Text('O GPS quase não vê satélites daqui. Vá para um lugar aberto, senão o teste não vale.', style: _soft.copyWith(color: PaceColors.youBright))
      else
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
      _score(r.sat, r.expected, 'posições\ndo satélite'),
      const SizedBox(height: 14),
      _Strip(sat: r.satSlices, all: r.slices, from: t.from, to: t.to),
      if (r.other > 0) ...[const SizedBox(height: 12), _Legend(r)],
      if (r.facts.isNotEmpty) ...[const SizedBox(height: 12), _Facts(r.facts)],
      const SizedBox(height: 18),
      _button('Fazer de novo'),
      const SizedBox(height: 4),
      TextButton(
        style: TextButton.styleFrom(foregroundColor: PaceColors.mintBright),
        onPressed: onShare,
        child: const Text('Enviar os detalhes'),
      ),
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
                  children: [TextSpan(text: ' de $of', style: numStyle(30, color: _dim, height: 1))],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Text(what, style: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w600, color: _dim)),
          ),
        ],
      );
}

/// O resultado em palavras: o que aconteceu e o que fazer.
(String, String) darkText(DarkResult r) {
  const redo = 'Veja os ajustes abaixo e refaça o teste.';
  // Feito antes de o gravador pedir força total ao GPS.
  final before = r.full == null;
  return switch (r.verdict) {
    DarkVerdict.perfect when r.pocket => (
        'Passou, com a tela acesa bem fraca',
        'Este celular desliga o GPS quando a tela apaga, e o PACE contornou: ela fica acesa no mínimo e, no bolso, o sensor de proximidade a apaga.'
            '${r.saver ? ' Com a economia de bateria desligada isso não é preciso.' : ''}',
      ),
    DarkVerdict.perfect when r.force > 0 => (
        'Passou no teste',
        'O celular tentou deixar o GPS mais lento e o PACE trouxe ele de volta. Pode guardar o celular no bolso e correr.',
      ),
    DarkVerdict.perfect => ('Passou no teste', 'Com a tela apagada o GPS mandou uma posição por segundo. Pode guardar o celular no bolso e correr.'),
    DarkVerdict.weak when r.version < DarkResult.current => (
        'A gravação não parou, mas faltou sinal',
        'O GPS não mandou todas as posições. Refaça ao ar livre: agora o teste mostra o motivo.',
      ),
    DarkVerdict.weak when r.sat < 60 => (
        'A gravação não parou, mas faltou satélite',
        'O GPS ficou ligado, procurando, e quase não achou satélites, como acontece em lugar fechado. '
            '${r.other > 0 ? 'As outras posições vieram do Wi-Fi. ' : ''}Refaça ao ar livre.',
      ),
    DarkVerdict.weak => (
        'A gravação não parou, mas faltou sinal',
        'O GPS ficou ligado o tempo todo e perdeu os satélites em parte do teste: a maior falha durou ${_span(r.longestSec)}. Refaça em um lugar aberto.',
      ),
    DarkVerdict.slow => (
        'O celular deixou o\u00A0GPS\u00A0lento',
        'Havia sinal bom e mesmo assim chegou uma posição a cada ${r.everySec} segundos. '
            '${before ? 'Este teste é de antes da força total do GPS: refaça ao ar livre para ver a diferença.' : 'O PACE insistiu e não adiantou. Seus treinos são gravados, com a distância um pouco menor nas curvas.'}',
      ),
    DarkVerdict.gpsCut => (
        'O celular desligou o\u00A0GPS',
        'Com a tela apagada ele ficou ${_span(r.offSec)} desligado${r.other > 0 ? ', e só o Wi-Fi mandou posições' : ''}. '
            '${r.saver ? 'É a economia de bateria que faz isso: deixe ela desligada nos treinos.' : before ? 'O PACE agora reage a isso: refaça o teste.' : redo}',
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

/// Cinza-esverdeado dos rótulos no cartão escuro, e a cor do que veio do Wi-Fi.
const _dim = Color(0xFFA9C0B7);
const _wifi = Color(0xFF8DB4FF);

/// Os 10 minutos em barras de 10 s: cheia = chegou posição em todos os segundos.
/// Embaixo o que veio do satélite; em cima, em azul, o que só o Wi-Fi e as torres deram.
class _Strip extends StatelessWidget {
  final List<double> sat, all;
  final DateTime from, to;
  const _Strip({required this.sat, required this.all, required this.from, required this.to});

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(fontSize: 13, color: _dim);
    final full = sat.where((s) => s >= 0.8).length;
    return Semantics(
      label: 'Satélite completo em $full de ${sat.length} trechos de 10 segundos',
      excludeSemantics: true,
      child: Column(
        children: [
          SizedBox(
            height: 34,
            width: double.infinity,
            child: CustomPaint(painter: _StripPainter(sat, all, to.difference(from).inSeconds ~/ DarkResult.slice.inSeconds)),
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
  final List<double> sat, all;
  final int count;
  const _StripPainter(this.sat, this.all, this.count);

  @override
  void paint(Canvas canvas, Size size) {
    if (count <= 0) return;
    final step = size.width / count, w = step * 0.62;
    final rail = Paint()..color = const Color(0xFF1D4034);
    final good = Paint()..color = PaceColors.mintBright;
    final poor = Paint()..color = PaceColors.youBright;
    final other = Paint()..color = _wifi;
    for (var i = 0; i < count; i++) {
      final x = i * step + (step - w) / 2;
      void bar(double h, Paint p) => canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, w, h), Radius.circular(w / 2)),
            p,
          );
      double high(double v) => (size.height * v).clamp(w, size.height);
      if (i >= all.length) {
        bar(5, rail);
        continue;
      }
      final s = i < sat.length ? sat[i] : 0.0;
      bar(size.height, rail);
      if (all[i] > s) bar(high(all[i]), other);
      if (s > 0) bar(high(s), s >= 0.8 ? good : poor);
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) => old.count != count || !identical(old.all, all) || !identical(old.sat, sat);
}

/// De onde veio cada posição.
class _Legend extends StatelessWidget {
  final DarkResult r;
  const _Legend(this.r);

  @override
  Widget build(BuildContext context) {
    // A cor que a maioria das barras do satélite tem.
    final some = r.satSlices.where((s) => s > 0);
    final good = some.where((s) => s >= 0.8).length * 2 >= some.length;
    Widget item(Color c, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(decoration: BoxDecoration(color: c, shape: BoxShape.circle), child: const SizedBox(width: 9, height: 9)),
            const SizedBox(width: 7),
            Flexible(child: Text(text, style: const TextStyle(fontSize: 14, height: 1.25, color: Color(0xFFCFE3DA)))),
          ],
        );
    return Wrap(
      spacing: 18,
      runSpacing: 6,
      children: [
        item(good ? PaceColors.mintBright : PaceColors.youBright, 'Satélite: ${r.sat}'),
        item(_wifi, 'Wi-Fi e torres: ${r.other}'),
      ],
    );
  }
}

/// O que foi medido, linha por linha.
class _Facts extends StatelessWidget {
  final List<(String, String)> rows;
  const _Facts(this.rows);

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (final (name, value) in rows)
            Container(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: PaceColors.lineDark))),
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: const TextStyle(fontSize: 14, height: 1.25, color: _dim)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 14, height: 1.25, fontWeight: FontWeight.w600, color: Color(0xFFF2FAF6)),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
}
