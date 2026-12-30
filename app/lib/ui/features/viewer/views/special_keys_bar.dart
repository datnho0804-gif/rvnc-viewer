import 'package:material_ui/material_ui.dart';

import '../../../../data/services/rfb/rfb_protocol.dart';
import '../../../core/theme/app_theme.dart';
import '../view_models/viewer_view_model.dart';

/// Docked special-key & shortcut strip for mobile VNC control.
class SpecialKeysBar extends StatelessWidget {
  const SpecialKeysBar({super.key, required this.viewModel});

  final ViewerViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final disabled = viewModel.viewOnly;
    final mods = viewModel.activeModifiers;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xEE11192B),
        border: const Border(top: BorderSide(color: Color(0xFF26354F))),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // Row 1: Sticky modifiers + essential combos
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: <Widget>[
                  _KeyChip(
                    label: 'Ctrl',
                    active: mods.contains(RfbKeySyms.controlL),
                    disabled: disabled,
                    onTap: () => viewModel.toggleModifier(RfbKeySyms.controlL),
                  ),
                  _KeyChip(
                    label: 'Alt',
                    active: mods.contains(RfbKeySyms.altL),
                    disabled: disabled,
                    onTap: () => viewModel.toggleModifier(RfbKeySyms.altL),
                  ),
                  _KeyChip(
                    label: 'Shift',
                    active: mods.contains(RfbKeySyms.shiftL),
                    disabled: disabled,
                    onTap: () => viewModel.toggleModifier(RfbKeySyms.shiftL),
                  ),
                  _KeyChip(
                    label: 'Win',
                    active: mods.contains(RfbKeySyms.superL),
                    disabled: disabled,
                    onTap: () => viewModel.toggleModifier(RfbKeySyms.superL),
                  ),
                  _KeyChip(
                    label: 'Ctrl+Alt+Del',
                    highlight: true,
                    disabled: disabled,
                    onTap: () => viewModel.sendKeyCombo(const <int>[
                      RfbKeySyms.controlL,
                      RfbKeySyms.altL,
                      RfbKeySyms.delete,
                    ]),
                  ),
                  _KeyChip(
                    label: 'Alt+Tab',
                    disabled: disabled,
                    onTap: () => viewModel.sendKeyCombo(const <int>[
                      RfbKeySyms.altL,
                      RfbKeySyms.tab,
                    ]),
                  ),
                  _KeyChip(
                    label: 'Ctrl+C',
                    disabled: disabled,
                    onTap: () => viewModel.sendKeyCombo(const <int>[
                      RfbKeySyms.controlL,
                      0x63,
                    ]),
                  ),
                  _KeyChip(
                    label: 'Ctrl+V',
                    disabled: disabled,
                    onTap: () => viewModel.sendKeyCombo(const <int>[
                      RfbKeySyms.controlL,
                      0x76,
                    ]),
                  ),
                  _KeyChip(
                    label: 'Ctrl+Z',
                    disabled: disabled,
                    onTap: () => viewModel.sendKeyCombo(const <int>[
                      RfbKeySyms.controlL,
                      0x7a,
                    ]),
                  ),
                  _KeyChip(
                    label: 'Alt+F4',
                    disabled: disabled,
                    onTap: () => viewModel.sendKeyCombo(const <int>[
                      RfbKeySyms.altL,
                      RfbKeySyms.f4,
                    ]),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // Row 2: Navigation & Function keys
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: <Widget>[
                  _KeyChip(
                    label: 'Esc',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.escape),
                  ),
                  _KeyChip(
                    label: 'Tab',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.tab),
                  ),
                  _KeyChip(
                    label: '←',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.left),
                  ),
                  _KeyChip(
                    label: '↑',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.up),
                  ),
                  _KeyChip(
                    label: '↓',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.down),
                  ),
                  _KeyChip(
                    label: '→',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.right),
                  ),
                  _KeyChip(
                    label: 'Del',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.delete),
                  ),
                  _KeyChip(
                    label: 'Home',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.home),
                  ),
                  _KeyChip(
                    label: 'End',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.end),
                  ),
                  _KeyChip(
                    label: 'PgUp',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.pageUp),
                  ),
                  _KeyChip(
                    label: 'PgDn',
                    disabled: disabled,
                    onTap: () => viewModel.sendSpecialKey(RfbKeySyms.pageDown),
                  ),
                  for (var i = 0; i < 12; i++)
                    _KeyChip(
                      label: 'F${i + 1}',
                      disabled: disabled,
                      onTap: () =>
                          viewModel.sendSpecialKey(RfbKeySyms.f1 + i),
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

class _KeyChip extends StatelessWidget {
  const _KeyChip({
    required this.label,
    required this.onTap,
    this.active = false,
    this.highlight = false,
    this.disabled = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool highlight;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? AppTheme.primaryBlue
        : (highlight ? const Color(0xFF882433) : const Color(0xFF1F2B42));
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: disabled ? bg.withValues(alpha: 0.35) : bg,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: disabled ? null : onTap,
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: active
                    ? const Color(0xFF7CC0FF)
                    : Colors.white.withValues(alpha: 0.14),
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: disabled ? Colors.white38 : Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
