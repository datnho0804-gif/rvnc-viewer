import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../data/services/rfb/rfb_protocol.dart';
import '../../view_models/viewer_view_model.dart';
import 'remote_view.dart';

/// A laptop touchpad: a surface, a scroll strip on its right edge and two
/// buttons that can be held down while another finger moves.
class Touchpad extends StatefulWidget {
  const Touchpad({super.key, required this.viewModel});

  final ViewerViewModel viewModel;

  @override
  State<Touchpad> createState() => _TouchpadState();
}

class _TouchpadState extends State<Touchpad> {
  static const int _touchesBeforeHintHides = 6;

  /// Kept between sessions, so the hint is only for the first minutes of use.
  static int _touches = 0;

  void _countTouch() {
    if (_touches > _touchesBeforeHintHides) return;
    _touches++;
    if (_touches > _touchesBeforeHintHides) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Bàn di chuột',
      child: Material(
        color: colors.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: colors.outlineVariant),
        ),
        child: Column(
          children: <Widget>[
            Expanded(
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TouchSurface(
                      controller: widget.viewModel.pad,
                      onTouched: _countTouch,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 300),
                        opacity: _touches > _touchesBeforeHintHides ? 0 : 1,
                        child: const _GestureHint(),
                      ),
                    ),
                  ),
                  _ScrollStrip(viewModel: widget.viewModel),
                ],
              ),
            ),
            Divider(height: 1, color: colors.outlineVariant),
            SizedBox(
              height: 60,
              child: Row(
                children: <Widget>[
                  Expanded(
                    flex: 3,
                    child: _MouseButton(
                      label: 'Chuột trái',
                      onDown: () => widget.viewModel
                          .pressButton(RfbConstants.buttonLeft),
                      onUp: () => widget.viewModel
                          .releaseButton(RfbConstants.buttonLeft),
                    ),
                  ),
                  VerticalDivider(width: 1, color: colors.outlineVariant),
                  Expanded(
                    flex: 2,
                    child: _MouseButton(
                      label: 'Chuột phải',
                      onDown: () => widget.viewModel
                          .pressButton(RfbConstants.buttonRight),
                      onUp: () => widget.viewModel
                          .releaseButton(RfbConstants.buttonRight),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GestureHint extends StatelessWidget {
  const _GestureHint();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxHeight < 150
          ? const SizedBox.expand()
          : Center(
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.only(left: 44),
                child: const GestureList(gestures: GestureList.touchpad),
              ),
            ),
    );
  }
}

/// Explains gestures as pairs of what to do and what happens.
class GestureList extends StatelessWidget {
  const GestureList({super.key, required this.gestures});

  static const List<(String, String)> touchpad = <(String, String)>[
    ('Vuốt', 'di con trỏ'),
    ('Chạm', 'nhấp chuột trái'),
    ('Giữ rồi kéo', 'kéo thả'),
    ('Chạm 2 ngón', 'nhấp chuột phải'),
    ('Vuốt 2 ngón', 'cuộn trang'),
    ('Chụm 2 ngón', 'phóng to, thu nhỏ'),
  ];

  static const List<(String, String)> direct = <(String, String)>[
    ('Chạm', 'nhấp chuột trái'),
    ('Kéo', 'kéo thả'),
    ('Giữ', 'nhấp chuột phải'),
    ('Vuốt 2 ngón', 'cuộn trang, hoặc dời hình khi đang phóng to'),
    ('Chụm 2 ngón', 'phóng to, thu nhỏ'),
  ];

  final List<(String, String)> gestures;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strong = theme.textTheme.labelMedium;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final (gesture, result) in gestures)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(text: '$gesture: ', style: strong),
                  TextSpan(text: result),
                ],
              ),
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _ScrollStrip extends StatefulWidget {
  const _ScrollStrip({required this.viewModel});

  final ViewerViewModel viewModel;

  @override
  State<_ScrollStrip> createState() => _ScrollStripState();
}

class _ScrollStripState extends State<_ScrollStrip> {
  static const double _step = 18;
  double _rest = 0;

  void _drag(DragUpdateDetails details) {
    // Like the right edge of a laptop touchpad: down scrolls down.
    _rest += details.delta.dy;
    final steps = _rest ~/ _step;
    if (steps == 0) return;
    _rest -= steps * _step;
    widget.viewModel.scroll(steps);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Dải cuộn trang',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) => _rest = 0,
        onVerticalDragUpdate: _drag,
        child: Container(
          width: 44,
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: colors.outlineVariant)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              for (final icon in const <IconData>[
                Icons.keyboard_arrow_up_rounded,
                Icons.keyboard_arrow_down_rounded,
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Icon(icon, color: colors.outline),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MouseButton extends StatefulWidget {
  const _MouseButton({
    required this.label,
    required this.onDown,
    required this.onUp,
  });

  final String label;
  final VoidCallback onDown;
  final VoidCallback onUp;

  @override
  State<_MouseButton> createState() => _MouseButtonState();
}

class _MouseButtonState extends State<_MouseButton> {
  bool _down = false;

  void _set(bool down) {
    if (_down == down) return;
    setState(() => _down = down);
    if (down) {
      HapticFeedback.lightImpact();
      widget.onDown();
    } else {
      widget.onUp();
    }
  }

  @override
  void dispose() {
    if (_down) widget.onUp();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: ColoredBox(
          color: _down
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerHigh,
          child: Center(
            child: Text(
              widget.label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: _down
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
