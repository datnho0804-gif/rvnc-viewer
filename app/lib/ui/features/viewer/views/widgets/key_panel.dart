import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../data/services/rfb/rfb_protocol.dart';
import '../../view_models/viewer_view_model.dart';

/// Keys that phone keyboards do not have, as one scrolling row to go above
/// the on-screen keyboard.
class KeyStrip extends StatelessWidget {
  const KeyStrip({super.key, required this.viewModel, required this.onHide});

  final ViewerViewModel viewModel;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Row(
        children: <Widget>[
          Expanded(
            child: _KeyRow(
              children: <Widget>[
                _key('Esc', RfbKeySyms.escape),
                _key('Tab', RfbKeySyms.tab),
                ..._modifierKeys(viewModel),
                ..._arrowKeys(viewModel),
                _key('Delete', RfbKeySyms.delete),
                _key('Home', RfbKeySyms.home),
                _key('End', RfbKeySyms.end),
                ..._functionKeys(viewModel),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Ẩn bàn phím',
            icon: const Icon(Icons.keyboard_hide_rounded),
            onPressed: onHide,
          ),
        ],
      ),
    );
  }

  Widget _key(String label, int keySym) =>
      KeyCap(label: label, onTap: () => viewModel.tapKey(keySym));
}

/// All special keys and common shortcuts, usable next to the touchpad.
class KeyPanel extends StatelessWidget {
  const KeyPanel({super.key, required this.viewModel, this.compact = false});

  final ViewerViewModel viewModel;

  /// Two long rows instead of four, for when height is scarce.
  final bool compact;

  static const int _ctrl = RfbKeySyms.controlL;
  static const int _alt = RfbKeySyms.altL;
  static const int _shift = RfbKeySyms.shiftL;
  static const int _win = RfbKeySyms.superL;

  static final List<(String, List<int>)> _shortcuts = <(String, List<int>)>[
    ('Ctrl+Alt+Del', <int>[_ctrl, _alt, RfbKeySyms.delete]),
    ('Chép', <int>[_ctrl, 0x63]),
    ('Dán', <int>[_ctrl, 0x76]),
    ('Cắt', <int>[_ctrl, 0x78]),
    ('Hoàn tác', <int>[_ctrl, 0x7a]),
    ('Chọn hết', <int>[_ctrl, 0x61]),
    ('Lưu', <int>[_ctrl, 0x73]),
    ('Đổi cửa sổ', <int>[_alt, RfbKeySyms.tab]),
    ('Đóng cửa sổ', <int>[_alt, RfbKeySyms.f4]),
    ('Về màn hình nền', <int>[_win, 0x64]),
    ('Mở thư mục', <int>[_win, 0x65]),
    ('Task Manager', <int>[_ctrl, _shift, RfbKeySyms.escape]),
  ];

  @override
  Widget build(BuildContext context) {
    KeyCap key(String label, int keySym) =>
        KeyCap(label: label, onTap: () => viewModel.tapKey(keySym));

    final shortcuts = <Widget>[
      for (final (label, keys) in _shortcuts)
        KeyCap(
          label: label,
          repeats: false,
          onTap: () => viewModel.sendCombo(keys),
        ),
    ];
    final function = _functionKeys(viewModel);
    final control = <Widget>[
      key('Esc', RfbKeySyms.escape),
      key('Tab', RfbKeySyms.tab),
      ..._modifierKeys(viewModel),
      key('Enter', RfbKeySyms.returnKey),
      key('Delete', RfbKeySyms.delete),
    ];
    final navigation = <Widget>[
      ..._arrowKeys(viewModel),
      key('Home', RfbKeySyms.home),
      key('End', RfbKeySyms.end),
      key('PgUp', RfbKeySyms.pageUp),
      key('PgDn', RfbKeySyms.pageDown),
      key('Insert', RfbKeySyms.insert),
      key('PrtSc', RfbKeySyms.printScreen),
    ];
    final rows = compact
        ? <List<Widget>>[
            <Widget>[...function, ...shortcuts],
            <Widget>[...control, ...navigation],
          ]
        : <List<Widget>>[shortcuts, function, control, navigation];

    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final row in rows) _KeyRow(children: row),
          ],
        ),
      ),
    );
  }
}

List<Widget> _modifierKeys(ViewerViewModel vm) => <Widget>[
      for (final (label, keySym) in const <(String, int)>[
        ('Ctrl', RfbKeySyms.controlL),
        ('Alt', RfbKeySyms.altL),
        ('Shift', RfbKeySyms.shiftL),
        ('Win', RfbKeySyms.superL),
      ])
        KeyCap(
          label: label,
          repeats: false,
          selected: vm.activeModifiers.contains(keySym),
          onTap: () => vm.toggleModifier(keySym),
        ),
    ];

List<Widget> _arrowKeys(ViewerViewModel vm) => <Widget>[
      for (final (icon, name, keySym) in const <(IconData, String, int)>[
        (Icons.arrow_back_rounded, 'Mũi tên trái', RfbKeySyms.left),
        (Icons.arrow_upward_rounded, 'Mũi tên lên', RfbKeySyms.up),
        (Icons.arrow_downward_rounded, 'Mũi tên xuống', RfbKeySyms.down),
        (Icons.arrow_forward_rounded, 'Mũi tên phải', RfbKeySyms.right),
      ])
        KeyCap(label: name, icon: icon, onTap: () => vm.tapKey(keySym)),
    ];

List<Widget> _functionKeys(ViewerViewModel vm) => <Widget>[
      for (var i = 1; i <= 12; i++)
        KeyCap(label: 'F$i', onTap: () => vm.tapKey(RfbKeySyms.f1 + i - 1)),
    ];

class _KeyRow extends StatelessWidget {
  const _KeyRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: children,
      ),
    );
  }
}

/// One keyboard key. Acts on release so a row can be scrolled by dragging on
/// it, and repeats while held.
class KeyCap extends StatefulWidget {
  const KeyCap({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.repeats = true,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final bool repeats;
  final VoidCallback onTap;

  @override
  State<KeyCap> createState() => _KeyCapState();
}

class _KeyCapState extends State<KeyCap> {
  Timer? _repeat;

  void _tap() {
    HapticFeedback.lightImpact();
    widget.onTap();
  }

  void _startRepeating() {
    _tap();
    _repeat = Timer.periodic(
      const Duration(milliseconds: 60),
      (_) => widget.onTap(),
    );
  }

  void _stopRepeating() => _repeat?.cancel();

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground =
        widget.selected ? colors.onPrimary : colors.onSurface;
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        child: Material(
          color: widget.selected
              ? colors.primary
              : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: GestureDetector(
            onLongPressStart: widget.repeats ? (_) => _startRepeating() : null,
            onLongPressEnd: widget.repeats ? (_) => _stopRepeating() : null,
            onLongPressCancel: widget.repeats ? _stopRepeating : null,
            child: InkWell(
              canRequestFocus: false,
              onTap: _tap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 46),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(
                    widthFactor: 1,
                    child: widget.icon != null
                        ? Icon(widget.icon, size: 20, color: foreground)
                        : Text(
                            widget.label,
                            style: theme.textTheme.labelMedium
                                ?.copyWith(color: foreground),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
