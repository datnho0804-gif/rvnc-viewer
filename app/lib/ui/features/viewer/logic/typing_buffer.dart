import 'package:flutter/services.dart';

/// Key presses that turn the previous text into the new one.
class TypingChange {
  const TypingChange({this.backspaces = 0, this.text = ''});
  final int backspaces;
  final String text;
}

/// Turns edits made by the on-screen keyboard into key presses.
///
/// Vietnamese input rewrites letters already typed: Telex turns "tieng" into
/// "tiếng" when the tone key is pressed. Comparing the text before and after
/// each edit covers that, as well as suggestions, swipe typing and paste.
class TypingBuffer {
  /// Invisible characters kept in front of the text, so backspace still has
  /// something to delete when nothing has been typed yet.
  static final String _padding = '\u200B' * 8;
  static const int _maxLength = 160;

  String _text = _padding;

  TextEditingValue get initialValue => TextEditingValue(
        text: _padding,
        selection: TextSelection.collapsed(offset: _padding.length),
      );

  void reset() => _text = _padding;

  TypingChange update(String next) {
    final before = _text.runes.toList();
    final after = next.runes.toList();
    var same = 0;
    while (same < before.length &&
        same < after.length &&
        before[same] == after[same]) {
      same++;
    }
    _text = next;
    return TypingChange(
      backspaces: before.length - same,
      text: String.fromCharCodes(
        after.skip(same).where((c) => c != 0x200B),
      ),
    );
  }

  /// Whether the field should be put back to [initialValue]. Never while the
  /// keyboard is still composing a word, which would break Telex.
  bool shouldReset(TextEditingValue value) =>
      (!value.composing.isValid || value.composing.isCollapsed) &&
      (value.text.length > _maxLength ||
          !value.text.startsWith(_padding));
}
