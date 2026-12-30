import 'package:flutter/services.dart';

import '../../../../data/services/rfb/rfb_protocol.dart';

/// Turns keys of a physical keyboard into RFB key codes, and remembers what
/// is held so the matching key is let go again.
class HardwareKeys {
  HardwareKeys(this._send);

  final void Function(int keySym, {required bool down}) _send;
  final Map<PhysicalKeyboardKey, int> _held = <PhysicalKeyboardKey, int>{};

  static final Map<LogicalKeyboardKey, int> _controls =
      <LogicalKeyboardKey, int>{
    LogicalKeyboardKey.escape: RfbKeySyms.escape,
    LogicalKeyboardKey.tab: RfbKeySyms.tab,
    LogicalKeyboardKey.insert: RfbKeySyms.insert,
    LogicalKeyboardKey.delete: RfbKeySyms.delete,
    LogicalKeyboardKey.home: RfbKeySyms.home,
    LogicalKeyboardKey.end: RfbKeySyms.end,
    LogicalKeyboardKey.pageUp: RfbKeySyms.pageUp,
    LogicalKeyboardKey.pageDown: RfbKeySyms.pageDown,
    LogicalKeyboardKey.arrowLeft: RfbKeySyms.left,
    LogicalKeyboardKey.arrowRight: RfbKeySyms.right,
    LogicalKeyboardKey.arrowUp: RfbKeySyms.up,
    LogicalKeyboardKey.arrowDown: RfbKeySyms.down,
    LogicalKeyboardKey.printScreen: RfbKeySyms.printScreen,
    LogicalKeyboardKey.f1: RfbKeySyms.f1,
    LogicalKeyboardKey.f2: RfbKeySyms.f2,
    LogicalKeyboardKey.f3: RfbKeySyms.f3,
    LogicalKeyboardKey.f4: RfbKeySyms.f4,
    LogicalKeyboardKey.f5: RfbKeySyms.f5,
    LogicalKeyboardKey.f6: RfbKeySyms.f6,
    LogicalKeyboardKey.f7: RfbKeySyms.f7,
    LogicalKeyboardKey.f8: RfbKeySyms.f8,
    LogicalKeyboardKey.f9: RfbKeySyms.f9,
    LogicalKeyboardKey.f10: RfbKeySyms.f10,
    LogicalKeyboardKey.f11: RfbKeySyms.f11,
    LogicalKeyboardKey.f12: RfbKeySyms.f12,
    LogicalKeyboardKey.shiftLeft: RfbKeySyms.shiftL,
    LogicalKeyboardKey.shiftRight: RfbKeySyms.shiftR,
    LogicalKeyboardKey.controlLeft: RfbKeySyms.controlL,
    LogicalKeyboardKey.controlRight: RfbKeySyms.controlR,
    LogicalKeyboardKey.altLeft: RfbKeySyms.altL,
    LogicalKeyboardKey.altRight: RfbKeySyms.altR,
    LogicalKeyboardKey.metaLeft: RfbKeySyms.superL,
    LogicalKeyboardKey.metaRight: RfbKeySyms.superR,
  };

  /// Keys a focused text field turns into text edits by itself.
  static final Map<LogicalKeyboardKey, int> _editing =
      <LogicalKeyboardKey, int>{
    LogicalKeyboardKey.enter: RfbKeySyms.returnKey,
    LogicalKeyboardKey.numpadEnter: RfbKeySyms.returnKey,
    LogicalKeyboardKey.backspace: RfbKeySyms.backSpace,
    LogicalKeyboardKey.space: 0x20,
  };

  /// Returns whether the key was passed on. While [typing] in the on-screen
  /// keyboard's field, plain letters are left to it so input methods work.
  bool handle(KeyEvent event, {required bool typing}) {
    if (event is KeyUpEvent) {
      final keySym = _held.remove(event.physicalKey);
      if (keySym == null) return false;
      _send(keySym, down: false);
      return true;
    }
    final keySym = _held[event.physicalKey] ?? _lookUp(event, typing);
    if (keySym == null) return false;
    _held[event.physicalKey] = keySym;
    _send(keySym, down: true);
    return true;
  }

  int? _lookUp(KeyEvent event, bool typing) {
    final control = _controls[event.logicalKey];
    if (control != null) return control;

    final keyboard = HardwareKeyboard.instance;
    final shortcut = keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed;
    if (typing && !shortcut) return null;

    final editing = _editing[event.logicalKey];
    if (editing != null) return editing;
    final character = event.character;
    if (character != null && character.isNotEmpty) {
      final rune = character.runes.first;
      if (rune >= 0x20 && rune != 0x7f) return RfbKeySyms.fromUnicode(rune);
    }
    // With Ctrl held there is no character, only the name of the key.
    final label = event.logicalKey.keyLabel;
    return shortcut && label.length == 1
        ? RfbKeySyms.fromUnicode(label.toLowerCase().runes.first)
        : null;
  }

  /// Lets go of everything, for when key-up events may have been missed.
  void releaseAll() {
    for (final keySym in _held.values) {
      _send(keySym, down: false);
    }
    _held.clear();
  }
}
