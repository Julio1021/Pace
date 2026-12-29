import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../widgets/pace_ui.dart';
import 'backdrop.dart';

/// Opção de um [GlassMenuButton]; [danger] é o que não tem volta.
typedef MenuOption<T> = ({T value, IconData icon, String label, bool danger});

/// Três pontinhos que abrem um menu de vidro logo abaixo deles.
class GlassMenuButton<T> extends StatelessWidget {
  final String tooltip;
  final List<MenuOption<T>> options;
  final ValueChanged<T> onSelected;
  final Color? color;
  final bool enabled;
  const GlassMenuButton({super.key, required this.tooltip, required this.options, required this.onSelected, this.color, this.enabled = true});

  Future<void> _open(BuildContext context) async {
    final nav = Navigator.of(context);
    final box = context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset.zero, ancestor: nav.overlay?.context.findRenderObject()) & box.size;
    final v = await nav.push(_MenuRoute<T>(at, options, tooltip, motionOn(context)));
    if (v != null) onSelected(v);
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: enabled ? () => _open(context) : null,
        icon: Icon(Icons.more_vert_rounded, color: color),
      );
}

class _MenuRoute<T> extends PopupRoute<T> {
  final Rect at;
  final List<MenuOption<T>> options;
  final String label;
  final bool motion;
  _MenuRoute(this.at, this.options, this.label, this.motion);

  @override
  Color? get barrierColor => const Color(0x2607140F);
  @override
  bool get barrierDismissible => true;
  @override
  String? get barrierLabel => 'Fechar o menu';
  @override
  Duration get transitionDuration => Duration(milliseconds: motion ? 230 : 0);
  @override
  Duration get reverseTransitionDuration => Duration(milliseconds: motion ? 130 : 0);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) => BackdropScope(
        backdrop: Backdrop.front,
        over: true,
        child: CustomSingleChildLayout(
          delegate: _MenuPlace(at, MediaQuery.paddingOf(context)),
          child: AnimatedBuilder(
            animation: animation,
            builder: (context, child) {
              final v = animation.value, leaving = animation.status == AnimationStatus.reverse;
              return Opacity(
                opacity: Curves.easeOut.transform((v / 0.6).clamp(0.0, 1.0)),
                child: Transform.scale(
                  alignment: Alignment.topRight,
                  scale: leaving ? 0.92 + 0.08 * v : 0.8 + 0.2 * Curves.easeOutBack.transform(v),
                  child: child,
                ),
              );
            },
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: label,
              child: IntrinsicWidth(child: _list(context)),
            ),
          ),
        ),
      );

  Widget _list(BuildContext context) {
    final p = Pal.of(context);
    return GlassPiece(
      spec: GlassSpec(GlassKind.pane, radius: 20, thick: 4, power: 1.5, tone: p.tone, over: true),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, o) in options.indexed) ...[
            if (i > 0) const Groove(indent: 16),
            MergeSemantics(
              child: Semantics(
                button: true,
                child: InkWell(
                  onTap: () => Navigator.pop(context, o.value),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 50, minWidth: 184),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 22, 8),
                      child: Row(
                        children: [
                          Icon(o.icon, size: 22, color: o.danger ? p.bad : p.greenText),
                          const SizedBox(width: 13),
                          Flexible(child: Text(o.label, style: TextStyle(fontSize: 15.5, height: 1.25, fontWeight: FontWeight.w600, color: o.danger ? p.bad : p.ink))),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Abaixo do botão, terminando junto com ele; sem espaço embaixo, por cima.
class _MenuPlace extends SingleChildLayoutDelegate {
  final Rect at;
  final EdgeInsets pad;
  _MenuPlace(this.at, this.pad);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: math.max(0, constraints.maxWidth - 24), maxHeight: math.max(0, constraints.maxHeight - pad.vertical - 16));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final below = at.bottom - 2, low = size.height - pad.bottom - 12 - childSize.height;
    final x = math.min(at.right - 4, size.width - 12) - childSize.width;
    return Offset(math.max(12, x), below <= low ? below : math.max(pad.top + 8, at.top - childSize.height));
  }

  @override
  bool shouldRelayout(_MenuPlace oldDelegate) => oldDelegate.at != at || oldDelegate.pad != pad;
}
