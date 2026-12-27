import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import 'settings.dart';

/// Editor da meta: número de placar (toque para digitar), botões − e +
/// (segurar repete) e atalhos.
class GoalEditor extends StatelessWidget {
  final bool byTime;
  final double value; // km ou minutos
  final ValueChanged<double> onChanged;

  /// Atalhos no lugar dos de um treino (ex.: meta da semana).
  final List<double>? presets;

  const GoalEditor({super.key, required this.byTime, required this.value, required this.onChanged, this.presets});

  double get _min => byTime ? 5 : 0.5;
  double get _max => byTime ? 600 : 100;

  String _fmt(double v) => byTime
      ? '${v.round()}'
      : (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)).replaceAll('.', ',');

  void _step(int dir) {
    double next;
    if (byTime) {
      next = ((value / 5).round() * 5 + dir * 5).toDouble();
    } else {
      // De 1 em 1 km; se estiver quebrado (7,5), vai para o inteiro mais próximo na direção.
      next = dir > 0 ? (value.floorToDouble() + 1) : (value.ceilToDouble() - 1);
    }
    next = next.clamp(_min, _max);
    if (next != value) {
      HapticFeedback.selectionClick();
      onChanged(next);
    }
  }

  Future<void> _type(BuildContext context) async {
    final ctrl = TextEditingController(text: _fmt(value));
    String? error;
    final v = await showDialog<double>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          void submit() {
            final n = double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
            if (n == null || n < _min || n > _max) {
              set(() => error = byTime ? 'Digite de 5 a 600 minutos' : 'Digite de 0,5 a 100 km');
              return;
            }
            Navigator.pop(c, byTime ? n.roundToDouble() : (n * 10).round() / 10);
          }

          return AlertDialog(
            title: Text(byTime ? 'Meta de tempo' : 'Meta de distância'),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.numberWithOptions(decimal: !byTime),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              textAlign: TextAlign.center,
              style: numStyle(34, color: Theme.of(c).colorScheme.onSurface),
              decoration: InputDecoration(
                suffixText: byTime ? 'min' : 'km',
                errorText: error,
                hintText: byTime ? '45' : '7,5',
              ),
              onChanged: (_) {
                if (error != null) set(() => error = null);
              },
              onSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
              FilledButton(onPressed: submit, child: const Text('Definir')),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
    if (v != null) onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final quick = presets ?? (byTime ? const [20.0, 30.0, 45.0, 60.0, 90.0] : const [3.0, 5.0, 8.0, 10.0, 15.0, 21.1, 42.2]);
    return Column(
      children: [
        const SizedBox(height: 10),
        Row(
          children: [
            _StepButton(icon: Icons.remove_rounded, label: 'Menos', onStep: value > _min ? () => _step(-1) : null),
            Expanded(
              child: Semantics(
                button: true,
                label: 'Meta ${_fmt(value)} ${byTime ? 'minutos' : 'quilômetros'}, toque para digitar',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _type(context),
                  child: Column(
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: _fmt(value), style: numStyle(76, color: p.ink, height: 1)),
                          TextSpan(text: byTime ? ' min' : ' km', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: p.muted)),
                        ])),
                      ),
                      Text('Toque para digitar', style: TextStyle(fontSize: 13.5, height: 1.2, color: p.muted)),
                    ],
                  ),
                ),
              ),
            ),
            _StepButton(icon: Icons.add_rounded, label: 'Mais', onStep: value < _max ? () => _step(1) : null),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final q in quick)
              PickPill(
                text: byTime ? '${q.round()} min' : '${_fmt(q)} km',
                selected: (q - value).abs() < 0.01,
                onTap: () => onChanged(q),
              ),
          ],
        ),
      ],
    );
  }
}

/// Botão redondo de passo; segurar repete.
class _StepButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onStep;
  const _StepButton({required this.icon, required this.label, this.onStep});

  @override
  State<_StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<_StepButton> {
  Timer? _repeat;
  bool _down = false;

  void _stop() {
    _repeat?.cancel();
    _repeat = null;
    if (_down) setState(() => _down = false);
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final on = widget.onStep != null;
    return Semantics(
      button: true,
      enabled: on,
      label: widget.label,
      child: GestureDetector(
        onTapDown: on ? (_) => setState(() => _down = true) : null,
        onTapUp: on ? (_) => _stop() : null,
        onTapCancel: _stop,
        onTap: widget.onStep,
        onLongPressStart: on
            ? (_) {
                setState(() => _down = true);
                _repeat = Timer.periodic(const Duration(milliseconds: 120), (_) => widget.onStep?.call());
              }
            : null,
        onLongPressEnd: (_) => _stop(),
        child: AnimatedScale(
          scale: _down ? 0.92 : 1,
          duration: const Duration(milliseconds: 100),
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(shape: BoxShape.circle, color: on ? p.mintSoft : p.faint),
            child: Icon(widget.icon, color: on ? p.mintText : p.muted.withValues(alpha: 0.5), size: 28),
          ),
        ),
      ),
    );
  }
}
