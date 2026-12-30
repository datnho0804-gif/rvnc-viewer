import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';


/// What finger gestures do to the remote computer and to the view of it.
abstract interface class TouchActions {
  /// Moves the pointer by a finger movement in logical pixels.
  void moveBy(Offset delta);

  /// Puts the pointer at a position in the viewing area.
  void moveTo(Offset local);
  void pressLeft();
  void releaseLeft();
  void clickLeft();
  void clickRight();

  /// Turns the mouse wheel. Positive steps scroll towards the end of a page.
  void scroll(int steps);
  void zoom(Offset focal, double factor);
  void zoomEnd();
  void pan(Offset delta);
  void longPressFeedback();
}

/// How touches are interpreted right now.
enum TouchMode { touchpad, direct, viewOnly }

enum _Phase { idle, undecided, pointer, dragging, twoFingers, scroll, pinch, spent }

/// Recognises touch gestures from raw pointer events.
///
/// Flutter's own recognisers hold back every tap for 300 ms when double taps
/// are possible. Here a tap clicks the moment the finger lifts, and a double
/// tap is simply two clicks, as with a real mouse.
///
/// Touchpad: swipe moves the pointer, tap clicks, tap then drag (or hold then
/// drag) drags, hold and release right-clicks.
/// Direct: tap clicks where touched, drag drags, hold right-clicks.
/// Both: two-finger tap right-clicks, two-finger swipe scrolls, pinch zooms.
class TouchController {
  TouchController(this.actions);

  static const double _slop = 7;
  static const double _twoFingerSlop = 10;
  static const double _pinchSlop = 18;
  static const double _scrollStep = 22;
  static const Duration _longPress = Duration(milliseconds: 420);
  static const Duration _tapGap = Duration(milliseconds: 280);
  static const Duration _twoFingerTap = Duration(milliseconds: 350);

  final TouchActions actions;
  TouchMode mode = TouchMode.touchpad;

  /// Whether the picture is larger than its area, so that two fingers should
  /// move it in direct mode instead of turning the wheel.
  bool viewOverflows = false;

  final Map<int, Offset> _fingers = <int, Offset>{};
  _Phase _phase = _Phase.idle;
  Offset _start = Offset.zero;
  Duration _startTime = Duration.zero;
  Duration _lastMoveTime = Duration.zero;
  Timer? _holdTimer;
  bool _held = false;
  bool _afterTap = false;
  Duration? _lastTapTime;
  Offset _lastTapPosition = Offset.zero;

  double _startSpread = 0;
  double _spread = 0;
  Offset _centre = Offset.zero;
  double _scrollRest = 0;

  void down(int id, Offset position, Duration time) {
    _fingers[id] = position;
    switch (_fingers.length) {
      case 1:
        _phase = _Phase.undecided;
        _start = position;
        _startTime = _lastMoveTime = time;
        _held = false;
        final lastTap = _lastTapTime;
        _afterTap = lastTap != null &&
            time - lastTap < _tapGap &&
            (position - _lastTapPosition).distance < 48;
        _holdTimer?.cancel();
        if (mode != TouchMode.viewOnly) _holdTimer = Timer(_longPress, _onHold);
        if (mode == TouchMode.direct && !_afterTap) actions.moveTo(position);
      case 2:
        _holdTimer?.cancel();
        if (_phase == _Phase.dragging) actions.releaseLeft();
        // A finger that already moved the pointer is not half of a tap.
        _phase = _phase == _Phase.undecided || _phase == _Phase.pointer
            ? _Phase.twoFingers
            : _Phase.spent;
        _start = _centre = _middle();
        _startSpread = _spread = _distance();
        _scrollRest = 0;
      default:
        _phase = _Phase.spent;
    }
  }

  void move(int id, Offset position, Duration time) {
    final previous = _fingers[id];
    if (previous == null) return;
    _fingers[id] = position;
    if (_fingers.length == 1) {
      _moveOne(previous, position, time);
    } else if (_fingers.length == 2) {
      _moveTwo();
    }
  }

  void _moveOne(Offset previous, Offset position, Duration time) {
    if (_phase == _Phase.undecided) {
      if ((position - _start).distance < _slop) return;
      _holdTimer?.cancel();
      switch (mode) {
        case TouchMode.viewOnly:
          _phase = _Phase.pointer;
        case TouchMode.touchpad:
          if (_held || _afterTap) {
            _phase = _Phase.dragging;
            actions.pressLeft();
          } else {
            _phase = _Phase.pointer;
          }
        case TouchMode.direct:
          _phase = _Phase.dragging;
          actions
            ..moveTo(_start)
            ..pressLeft();
      }
    }
    if (_phase != _Phase.pointer && _phase != _Phase.dragging) return;

    final delta = position - previous;
    switch (mode) {
      case TouchMode.viewOnly:
        actions.pan(delta);
      case TouchMode.direct:
        actions.moveTo(position);
      case TouchMode.touchpad:
        actions.moveBy(delta * _acceleration(delta, time));
    }
    _lastMoveTime = time;
  }

  /// Slow movements are precise, fast ones cross the whole screen.
  double _acceleration(Offset delta, Duration time) {
    final ms = math.max(1, (time - _lastMoveTime).inMicroseconds / 1000);
    final speed = delta.distance / ms;
    return (0.6 + speed * 1.1).clamp(0.6, 2.4);
  }

  void _moveTwo() {
    final centre = _middle();
    final spread = _distance();
    if (_phase == _Phase.twoFingers) {
      final travelled = (centre - _start).distance;
      final spreadChange = (spread - _startSpread).abs();
      if (spreadChange > _pinchSlop && spreadChange > travelled) {
        _phase = _Phase.pinch;
        _spread = spread;
        _centre = centre;
      } else if (travelled > _twoFingerSlop) {
        _phase = _Phase.scroll;
        _centre = centre;
      }
      return;
    }

    if (_phase == _Phase.pinch && _spread > 0) {
      actions
        ..zoom(centre, spread / _spread)
        ..pan(centre - _centre);
    } else if (_phase == _Phase.scroll) {
      final movesPicture = mode == TouchMode.viewOnly ||
          (mode == TouchMode.direct && viewOverflows);
      if (movesPicture) {
        actions.pan(centre - _centre);
      } else {
        // The page follows the fingers, as everywhere else on a phone.
        _scrollRest -= centre.dy - _centre.dy;
        final steps = _scrollRest ~/ _scrollStep;
        if (steps != 0) {
          _scrollRest -= steps * _scrollStep;
          actions.scroll(steps);
        }
      }
    }
    _spread = spread;
    _centre = centre;
  }

  void up(int id, Offset position, Duration time) {
    if (_fingers.remove(id) == null) return;
    if (_fingers.isNotEmpty) {
      // Wait for the other finger to finish a two-finger tap. Anything else
      // ends here, so the pointer does not jump to the remaining finger.
      if (_phase == _Phase.pinch) actions.zoomEnd();
      if (_phase != _Phase.twoFingers) _phase = _Phase.spent;
      return;
    }

    _holdTimer?.cancel();
    final phase = _phase;
    _phase = _Phase.idle;
    _lastTapTime = null;
    switch (phase) {
      case _Phase.dragging:
        actions.releaseLeft();
      case _Phase.twoFingers:
        if (mode != TouchMode.viewOnly && time - _startTime < _twoFingerTap) {
          if (mode == TouchMode.direct) actions.moveTo(_start);
          actions.clickRight();
        }
      case _Phase.undecided when mode == TouchMode.viewOnly:
        break;
      case _Phase.undecided when _held:
        actions.clickRight();
      case _Phase.undecided:
        actions.clickLeft();
        _lastTapTime = time;
        // Keep the first spot, so a double tap clicks twice on one pixel.
        if (!_afterTap) _lastTapPosition = position;
      default:
        break;
    }
  }

  void cancel(int id) {
    if (_fingers.remove(id) == null) return;
    _holdTimer?.cancel();
    if (_phase == _Phase.dragging) actions.releaseLeft();
    _phase = _fingers.isEmpty ? _Phase.idle : _Phase.spent;
  }

  void _onHold() {
    if (_phase != _Phase.undecided) return;
    actions.longPressFeedback();
    if (mode == TouchMode.direct) {
      actions.clickRight();
      _phase = _Phase.spent;
    } else {
      _held = true;
    }
  }

  Offset _middle() {
    final points = _fingers.values.toList();
    return (points[0] + points[1]) / 2;
  }

  double _distance() {
    final points = _fingers.values.toList();
    return (points[0] - points[1]).distance;
  }

  void dispose() => _holdTimer?.cancel();
}
