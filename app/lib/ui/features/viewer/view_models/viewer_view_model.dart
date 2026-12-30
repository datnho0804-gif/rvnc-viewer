import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../../data/repositories/connection_repository.dart';
import '../../../../data/services/device_service.dart';
import '../../../../data/services/rfb/rfb_protocol.dart';
import '../../../../data/services/rfb/rfb_session.dart';
import '../../../../domain/connection_address.dart';
import '../../../../domain/models/connection_models.dart';
import '../logic/remote_canvas.dart';
import '../logic/remote_viewport.dart';
import '../logic/touch_controller.dart';
import '../logic/typing_buffer.dart';

enum ViewerPhase {
  /// First connection attempt.
  connecting,

  /// Waiting for the user to type the VNC password.
  needsPassword,

  connected,

  /// The link dropped. The last picture stays up while we try again.
  reconnecting,

  /// Gave up. [ViewerViewModel.error] says why.
  failed,
}

/// One remote session: connecting, input, clipboard and picture settings.
///
/// Notifies only when something in the controls around the picture changes.
/// The picture and pointer live in [canvas], live figures in [stats].
class ViewerViewModel extends ChangeNotifier
    implements TouchActions, RfbSessionListener {
  ViewerViewModel({
    required SavedConnection connection,
    required ConnectionRepository repository,
  })  : _connection = connection,
        _repository = repository,
        _password = connection.password,
        _quality = connection.quality,
        _viewOnly = connection.viewOnly,
        _inputMode = repository.settings.defaultInputMode,
        _sensitivity = repository.settings.touchpadSensitivity {
    touch = TouchController(this);
    pad = TouchController(_PadActions(this));
    _syncTouchMode();
  }

  static const List<Duration> _retryDelays = <Duration>[
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 8),
  ];

  /// How long a click holds the button. Touch panels and HMI screens poll
  /// their buttons and miss a press and release in the same instant.
  static const Duration _clickHold = Duration(milliseconds: 30);

  /// Pointer moves are sent at most this often. Servers handle them one by
  /// one, so sending more only makes the pointer lag behind.
  static const Duration _moveInterval = Duration(milliseconds: 8);

  static const int _thumbnailWidth = 960;

  final ConnectionRepository _repository;
  final RemoteCanvas canvas = RemoteCanvas();
  final ValueNotifier<VncSessionStats> stats =
      ValueNotifier<VncSessionStats>(const VncSessionStats());

  /// Gestures on the picture itself.
  late final TouchController touch;

  /// Gestures on the touchpad below the picture.
  late final TouchController pad;

  /// Fires when typing starts somewhere else, after a click or a control key.
  /// The on-screen keyboard must then forget the word it was composing, or it
  /// would delete letters at the new place to add a tone mark.
  final Signal typingMoved = Signal();

  SavedConnection _connection;
  RfbSession? _session;
  ViewerPhase _phase = ViewerPhase.connecting;
  RfbException? _error;

  /// Grows with every connection attempt, so late events from an abandoned
  /// attempt can be told apart and ignored.
  int _attempt = 0;
  int _retry = 0;
  int _quickDrops = 0;
  DateTime _connectedAt = DateTime.now();
  Timer? _retryTimer;
  bool _inBackground = false;
  bool _disposed = false;

  String _password;
  bool _passwordWasWrong = false;
  bool _rememberPassword = true;
  bool _passwordEntered = false;
  Completer<String?>? _passwordAnswer;

  QualityPreset _quality;
  InputMode _inputMode;
  bool _viewOnly;
  double _sensitivity;

  int _buttons = 0;
  int _clicking = 0;
  Timer? _clickTimer;
  Timer? _moveTimer;
  bool _moveQueued = false;
  bool _computerReportsPointer = false;
  DateTime _lastPointerAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastClickAt = DateTime.fromMillisecondsSinceEpoch(0);
  Offset _lastClickSpot = Offset.zero;

  final Set<int> _modifiers = <int>{};
  String _remoteClipboard = '';
  bool _hasNewClipboard = false;

  SavedConnection get connection => _connection;
  ViewerPhase get phase => _phase;
  RfbException? get error => _error;
  bool get passwordWasWrong => _passwordWasWrong;
  bool get isConnected => _phase == ViewerPhase.connected;

  /// Whether there is a picture to show, live or from before the link dropped.
  bool get hasPicture =>
      canvas.image != null &&
      (_phase == ViewerPhase.connected || _phase == ViewerPhase.reconnecting);

  QualityPreset get quality => _quality;
  InputMode get inputMode => _inputMode;
  ScalingMode get scalingMode => canvas.viewport.mode;
  bool get viewOnly => _viewOnly;
  double get sensitivity => _sensitivity;
  bool get autoSyncClipboard => _repository.settings.autoSyncClipboard;
  Set<int> get activeModifiers => _modifiers;
  String get remoteClipboard => _remoteClipboard;
  bool get hasNewClipboard => _hasNewClipboard;

  /// Whether swipes move the pointer like on a laptop touchpad.
  bool get usesTouchpad => !_viewOnly && _inputMode == InputMode.touchpad;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // ===== Connecting =====

  /// Connects, or starts over after a failure.
  Future<void> connect() async {
    _retry = 0;
    _quickDrops = 0;
    await _open(ViewerPhase.connecting);
  }

  Future<void> _open(ViewerPhase phase) async {
    final attempt = ++_attempt;
    _retryTimer?.cancel();
    _session?.close();
    _session = null;
    _error = null;
    _phase = phase;
    _changed();

    bool abandoned() => _disposed || attempt != _attempt;
    var typedPassword = false;
    var retriedAfterTyping = false;

    while (true) {
      try {
        final initial = await RfbSession.open(
          target: _target(),
          listener: _AttemptListener(this, attempt),
          onStarted: (session) => _session = session,
          password: _password,
          quality: _quality,
          onPasswordRequired: () async {
            if (abandoned()) return null;
            typedPassword = true;
            final answer = await _askPassword(wasWrong: false);
            if (answer != null) _password = answer;
            return answer;
          },
        );
        if (!abandoned()) _onConnected(initial);
        return;
      } on RfbException catch (e) {
        if (abandoned()) return;
        if (e.kind == RfbErrorKind.wrongPassword) {
          final answer = await _askPassword(wasWrong: true);
          if (abandoned()) return;
          if (answer != null) {
            _password = answer;
            continue;
          }
        } else if (e.kind == RfbErrorKind.network &&
            typedPassword &&
            !retriedAfterTyping) {
          // Servers hang up when typing the password takes too long.
          retriedAfterTyping = true;
          continue;
        } else if (phase == ViewerPhase.reconnecting &&
            (e.kind == RfbErrorKind.network ||
                e.kind == RfbErrorKind.lockedOut)) {
          _scheduleRetry(e);
          return;
        }
        _fail(e);
        return;
      }
    }
  }

  SessionTarget _target() {
    final c = _connection;
    switch (c.mode) {
      case ConnectionMode.demo:
        return DemoTarget(password: c.password.isEmpty ? 'demo' : c.password);
      case ConnectionMode.direct:
        final host = c.host.trim();
        if (host.isEmpty) {
          throw const RfbException('Máy này chưa có địa chỉ.');
        }
        return DirectTarget(host: host, port: c.port);
      case ConnectionMode.relay:
        final own = c.relayServerUrl.trim();
        final url = own.isEmpty ? _repository.settings.defaultRelayUrl : own;
        if (url.trim().isEmpty) {
          throw const RfbException(
            'Chưa có địa chỉ máy chủ Relay. Nhập địa chỉ này trong phần Sửa '
            'của máy hoặc trong Cài đặt.',
          );
        }
        return RelayTarget(
          serverUrl: url,
          roomId: c.relayRoomId,
          accessCode: c.relayAccessCode,
        );
    }
  }

  Future<String?> _askPassword({required bool wasWrong}) async {
    final phaseBefore = _phase;
    final answer = _passwordAnswer = Completer<String?>();
    _passwordWasWrong = wasWrong;
    _phase = ViewerPhase.needsPassword;
    _changed();
    final password = await answer.future;
    _passwordAnswer = null;
    if (!_disposed && password != null) {
      _phase = phaseBefore;
      _passwordEntered = true;
      _changed();
    }
    return password;
  }

  void submitPassword(String password, {required bool remember}) {
    _rememberPassword = remember;
    _passwordAnswer?.complete(password);
  }

  void _onConnected(VncSessionStats initial) {
    final firstTime = canvas.image == null;
    _phase = ViewerPhase.connected;
    _retry = 0;
    _connectedAt = DateTime.now();
    stats.value = initial;
    canvas.viewport.setRemoteSize(initial.width, initial.height);
    if (firstTime) {
      canvas.setCursor(Offset(initial.width / 2, initial.height / 2));
    }
    _updatePointerStyle();
    if (_inBackground) _session?.setPaused(true);
    unawaited(DeviceService.setKeepAwake(true));
    _changed();
    unawaited(_remember(initial));
  }

  /// Saves the computer now that we know the address and password work.
  Future<void> _remember(VncSessionStats initial) async {
    final saved = _repository.findById(_connection.id);
    var next = saved ?? _connection;
    if (_passwordEntered) {
      next = next.copyWith(
        password: _rememberPassword ? _password : '',
        savePassword: _rememberPassword,
      );
    }
    if (saved == null) {
      // Prefer the computer's own name over its address.
      final name = initial.desktopName.trim();
      final unnamed = next.name ==
          ConnectionAddress.formatHost(next.host, next.port);
      if (unnamed && name.isNotEmpty) next = next.copyWith(name: name);
    }
    _connection = next;
    if (saved == null || _passwordEntered) {
      await _repository.upsertConnection(next);
    }
    _passwordEntered = false;
    await _repository.markConnected(next.id);
    _changed();
  }

  void _fail(RfbException e) {
    _session?.close();
    _session = null;
    _error = e;
    _phase = ViewerPhase.failed;
    unawaited(DeviceService.setKeepAwake(false));
    _changed();
  }

  void _scheduleRetry(RfbException reason) {
    if (_retry >= _retryDelays.length) {
      _fail(reason);
      return;
    }
    _phase = ViewerPhase.reconnecting;
    _changed();
    // Nothing reaches the network while in background. Resuming tries again.
    if (_inBackground) return;
    _retryTimer = Timer(
      _retryDelays[_retry++],
      () => unawaited(_open(ViewerPhase.reconnecting)),
    );
  }

  void _onDropped(String? reason) {
    _session = null;
    _releaseEverything();
    // A server that keeps throwing us out right away does it on purpose, for
    // example because someone else took over the session.
    final lasted = DateTime.now().difference(_connectedAt);
    _quickDrops = lasted < const Duration(seconds: 5) ? _quickDrops + 1 : 0;
    final error = RfbException(
      reason ?? 'Máy đích đã đóng kết nối.',
      kind: RfbErrorKind.network,
    );
    if (_quickDrops >= 3) {
      _fail(error);
    } else {
      _scheduleRetry(error);
    }
  }

  /// Called when the app leaves or returns to the foreground.
  void setInBackground(bool background) {
    if (_inBackground == background) return;
    _inBackground = background;
    if (background) {
      _releaseEverything();
      _session?.setPaused(true);
      if (isConnected) unawaited(_saveThumbnail());
    } else if (_phase == ViewerPhase.reconnecting) {
      _retry = 0;
      unawaited(_open(ViewerPhase.reconnecting));
    } else {
      _session?.setPaused(false);
    }
  }

  // ===== Session events =====

  @override
  void onFrame(FrameUpdate update) {
    final session = _session;
    final isFirst = canvas.image == null;
    unawaited(
      canvas.present(update).whenComplete(() async {
        if (isFirst) _changed();
        // Ask for more only once this picture went to the screen. Asking when
        // it is uploaded lets pictures pile up in memory, and the view fall
        // seconds behind, whenever the GPU is slower than the network.
        await SchedulerBinding.instance.endOfFrame;
        session?.frameShown();
      }),
    );
  }

  @override
  void onCursor(RfbCursor cursor) => unawaited(canvas.setCursorShape(cursor));

  /// Someone moved the mouse at the computer. Reports of our own moves come
  /// back late and would pull the pointer backwards, so they are skipped.
  @override
  void onPointerMoved(RfbPointerPosition position) {
    _computerReportsPointer = true;
    _updatePointerStyle();
    final sinceOurs = DateTime.now().difference(_lastPointerAt);
    if (_buttons != 0 || sinceOurs < const Duration(milliseconds: 800)) return;
    canvas.setCursor(Offset(position.x.toDouble(), position.y.toDouble()));
  }

  @override
  void onStats(VncSessionStats next) {
    final canResizeChanged =
        next.canResizeDesktop != stats.value.canResizeDesktop;
    stats.value = next;
    if (canResizeChanged) _changed();
  }

  @override
  void onBell() => unawaited(HapticFeedback.mediumImpact());

  @override
  void onClosed(String? reason) => _onDropped(reason);

  @override
  void onClipboard(String text) {
    if (text.isEmpty || text == _remoteClipboard) return;
    _remoteClipboard = text;
    if (autoSyncClipboard) {
      unawaited(Clipboard.setData(ClipboardData(text: text)));
    } else {
      _hasNewClipboard = true;
    }
    _changed();
  }

  // ===== Pointer =====

  bool get _canControl => isConnected && !_viewOnly;

  void _sendPointer() {
    _moveQueued = false;
    if (!_canControl) return;
    _lastPointerAt = DateTime.now();
    final c = canvas.cursor;
    _session?.sendPointer(c.dx.round(), c.dy.round(), _buttons);
  }

  void _queueMove() {
    if (_moveTimer?.isActive ?? false) {
      _moveQueued = true;
      return;
    }
    _sendPointer();
    _moveTimer = Timer(_moveInterval, () {
      if (_moveQueued) _queueMove();
    });
  }

  void _setButtons(int buttons) {
    if (_buttons == buttons) return;
    _buttons = buttons;
    _sendPointer();
    _updatePointerStyle();
  }

  void _updatePointerStyle() => canvas.setPointerStyle(
        // When only watching, the computer draws its own pointer into the
        // picture unless it reports where that is.
        visible: !_viewOnly || _computerReportsPointer,
        pressed: _buttons &
                (RfbConstants.buttonLeft |
                    RfbConstants.buttonMiddle |
                    RfbConstants.buttonRight) !=
            0,
      );

  void click(int button) {
    if (!_canControl) return;
    pressButton(button);
    _clicking = button;
    _clickTimer = Timer(_clickHold, _finishClick);
    _lastClickAt = DateTime.now();
    _lastClickSpot = canvas.cursor;
  }

  void _finishClick() {
    _clickTimer?.cancel();
    if (_clicking == 0) return;
    final button = _clicking;
    _clicking = 0;
    _setButtons(_buttons & ~button);
  }

  /// Holds a mouse button until [releaseButton], for the on-screen buttons
  /// and a real mouse.
  void pressButton(int button) {
    if (!_canControl) return;
    _finishClick();
    typingMoved.fire();
    _setButtons(_buttons | button);
  }

  void releaseButton(int button) => _setButtons(_buttons & ~button);

  @override
  void moveBy(Offset delta) {
    if (!_canControl) return;
    final next = canvas.cursor + delta * (_sensitivity / canvas.viewport.scale);
    _moveCursor(next, follow: true);
  }

  @override
  void moveTo(Offset local) {
    if (_canControl) _moveCursor(canvas.viewport.toRemote(local));
  }

  void _moveCursor(Offset remote, {bool follow = false}) {
    final s = stats.value;
    final next = Offset(
      remote.dx.clamp(0, math.max(0, s.width - 1)).toDouble(),
      remote.dy.clamp(0, math.max(0, s.height - 1)).toDouble(),
    );
    if (follow) canvas.viewport.keepVisible(next);
    canvas.setCursor(next);
    _queueMove();
  }

  /// Starts a drag. Windows takes a press right after a click on the same
  /// spot for a double-click, which would maximise the window about to be
  /// moved, so such a press lands a few pixels to the side.
  @override
  void pressLeft() {
    final sinceClick = DateTime.now().difference(_lastClickAt);
    if (sinceClick < const Duration(milliseconds: 600) &&
        (canvas.cursor - _lastClickSpot).distance < 6) {
      final x = canvas.cursor.dx;
      _moveCursor(Offset(x < 6 ? x + 6 : x - 6, canvas.cursor.dy));
    }
    pressButton(RfbConstants.buttonLeft);
  }

  @override
  void releaseLeft() => releaseButton(RfbConstants.buttonLeft);

  @override
  void clickLeft() => click(RfbConstants.buttonLeft);

  @override
  void clickRight() {
    click(RfbConstants.buttonRight);
    unawaited(HapticFeedback.selectionClick());
  }

  @override
  void scroll(int steps) {
    if (!_canControl) return;
    final button =
        steps < 0 ? RfbConstants.buttonWheelUp : RfbConstants.buttonWheelDown;
    for (var i = 0; i < steps.abs().clamp(1, 8); i++) {
      _setButtons(_buttons | button);
      _setButtons(_buttons & ~button);
    }
  }

  @override
  void zoom(Offset focal, double factor) =>
      _changeViewport((v) => v.zoomAt(focal, factor));

  @override
  void zoomEnd() => _changeViewport((v) => v.settle());

  @override
  void pan(Offset delta) => _changeViewport((v) => v.panBy(delta));

  void _changeViewport(void Function(RemoteViewport viewport) change) {
    canvas.updateViewport(change);
    touch.viewOverflows = canvas.viewport.overflows;
  }

  @override
  void longPressFeedback() => unawaited(HapticFeedback.mediumImpact());

  // ===== Keyboard =====

  void toggleModifier(int keySym) {
    if (!_canControl) return;
    final down = _modifiers.add(keySym);
    if (!down) _modifiers.remove(keySym);
    _session?.sendKey(keySym, down: down);
    _changed();
  }

  void _releaseModifiers() {
    if (_modifiers.isEmpty) return;
    for (final keySym in _modifiers) {
      _session?.sendKey(keySym, down: false);
    }
    _modifiers.clear();
    _changed();
  }

  /// Taps a key together with the modifiers that are switched on.
  void tapKey(int keySym) {
    if (!_canControl) return;
    _session?.sendKeyTap(keySym);
    _releaseModifiers();
    typingMoved.fire();
  }

  void sendCombo(List<int> keySyms) {
    if (!_canControl) return;
    typingMoved.fire();
    _releaseModifiers();
    for (final keySym in keySyms) {
      _session?.sendKey(keySym, down: true);
    }
    for (final keySym in keySyms.reversed) {
      _session?.sendKey(keySym, down: false);
    }
  }

  /// Passes on a key of a physical keyboard.
  void sendHardwareKey(int keySym, {required bool down}) {
    if (!_canControl) return;
    _session?.sendKey(keySym, down: down);
    if (down) typingMoved.fire();
  }

  void type(TypingChange change) {
    if (!_canControl) return;
    for (var i = 0; i < change.backspaces; i++) {
      _session?.sendKeyTap(RfbKeySyms.backSpace);
    }
    if (change.text.isNotEmpty) _session?.sendText(change.text);
    if (_modifiers.isNotEmpty) {
      // That was a shortcut such as Ctrl+C, not a letter of a word.
      _releaseModifiers();
      typingMoved.fire();
    }
  }

  /// Lets go of every key and button, so nothing stays pressed over there.
  void _releaseEverything() {
    _finishClick();
    _setButtons(0);
    _releaseModifiers();
  }

  // ===== Clipboard =====

  void markClipboardSeen() {
    if (!_hasNewClipboard) return;
    _hasNewClipboard = false;
    _changed();
  }

  void sendClipboard(String text) {
    if (text.isNotEmpty) _session?.sendClipboard(text);
  }

  /// Types [text] key by key. Works for Vietnamese and in login screens,
  /// where the shared clipboard often does not.
  void typeText(String text) => type(TypingChange(text: text));

  // ===== Picture and settings =====

  void setQuality(QualityPreset preset) {
    _quality = preset;
    _session?.setQuality(preset);
    _changed();
    _saveOption((c) => c.copyWith(quality: preset));
  }

  void setInputMode(InputMode mode) {
    _viewOnly = false;
    _inputMode = mode;
    _syncTouchMode();
    _saveOption((c) => c.copyWith(viewOnly: false));
    final settings = _repository.settings;
    if (settings.defaultInputMode != mode) {
      unawaited(
        _repository.updateSettings(settings.copyWith(defaultInputMode: mode)),
      );
    }
  }

  void setViewOnly() {
    _releaseEverything();
    _viewOnly = true;
    _syncTouchMode();
    _saveOption((c) => c.copyWith(viewOnly: true));
  }

  void _syncTouchMode() {
    touch.mode = _viewOnly
        ? TouchMode.viewOnly
        : switch (_inputMode) {
            InputMode.touchpad => TouchMode.touchpad,
            InputMode.directTouch => TouchMode.direct,
          };
    _updatePointerStyle();
    _changed();
  }

  void setSensitivity(double value) {
    _sensitivity = value;
    _changed();
  }

  /// Keeps the sensitivity for the next sessions, once the slider is released.
  void saveSensitivity() => unawaited(
        _repository.updateSettings(
          _repository.settings.copyWith(touchpadSensitivity: _sensitivity),
        ),
      );

  void setAutoSyncClipboard(bool value) {
    unawaited(
      _repository.updateSettings(
        _repository.settings.copyWith(autoSyncClipboard: value),
      ),
    );
    _changed();
  }

  void _saveOption(SavedConnection Function(SavedConnection) change) {
    _connection = change(_connection);
    final saved = _repository.findById(_connection.id);
    if (saved != null) unawaited(_repository.upsertConnection(change(saved)));
  }

  void setScalingMode(ScalingMode mode) {
    _changeViewport((v) => v.setMode(mode));
    if (usesTouchpad) _changeViewport((v) => v.keepVisible(canvas.cursor));
    _changed();
  }

  /// Fits the picture into its area. Runs during layout, before painting.
  void layoutCanvas(Size view, {required Size fitArea, required double dpr}) {
    final viewport = canvas.viewport..layout(view, fitArea: fitArea, pixelRatio: dpr);
    if (usesTouchpad && view != fitArea) viewport.keepVisible(canvas.cursor);
    touch.viewOverflows = viewport.overflows;
  }

  void refreshPicture() => _session?.refresh(fromServer: true);

  /// The desktop size that shows sharpest here: one remote pixel on a whole or
  /// half number of screen pixels, and not so many that text becomes tiny.
  static (int, int) matchingDesktopSize(Size view, double dpr) {
    final physical = view * dpr;
    var step = 1.0;
    while (physical.longestSide / step > 1920) {
      step += 0.5;
    }
    int even(double v) => math.max(320, v ~/ 2 * 2);
    return (even(physical.width / step), even(physical.height / step));
  }

  void matchDesktopToView(double dpr) {
    final (w, h) = matchingDesktopSize(canvas.viewport.view, dpr);
    _session?.requestDesktopSize(w, h);
  }

  /// Saves the full-resolution picture. Returns where it went, or null.
  Future<String?> saveScreenshot() async {
    final png = await canvas.toPng();
    if (png == null) return null;
    final now = DateTime.now().toIso8601String().substring(0, 19);
    final stamp = now.replaceAll(RegExp('[:T-]'), '');
    final album =
        await DeviceService.saveToGallery('hp_viewer_$stamp.png', png);
    if (album != null) return 'thư viện ảnh, album $album';
    final file = await _repository.saveScreenshot(_connection.name, png);
    return file?.path;
  }

  Future<void> _saveThumbnail() async {
    final png = await canvas.toPng(maxWidth: _thumbnailWidth);
    if (png != null) {
      await _repository.markConnected(_connection.id, previewPng: png);
    }
  }

  /// Ends the session, keeping a last picture for the home screen.
  Future<void> _finish() async {
    _attempt++;
    _retryTimer?.cancel();
    _passwordAnswer?.complete(null);
    final hadPicture = hasPicture;
    _releaseEverything();
    _session?.close();
    _session = null;
    unawaited(DeviceService.setKeepAwake(false));
    if (hadPicture) await _saveThumbnail();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_finish().whenComplete(canvas.dispose));
    _moveTimer?.cancel();
    touch.dispose();
    pad.dispose();
    typingMoved.dispose();
    stats.dispose();
    super.dispose();
  }
}

/// Tells listeners that something happened.
class Signal extends ChangeNotifier {
  void fire() => notifyListeners();
}

/// Touchpad gestures. The fingers are not on the picture, so pinching zooms
/// around the pointer.
class _PadActions implements TouchActions {
  _PadActions(this._vm);

  final ViewerViewModel _vm;

  @override
  void zoom(Offset focal, double factor) => _vm.zoom(
        _vm.canvas.viewport.toLocal(_vm.canvas.cursor),
        factor,
      );

  @override
  void moveBy(Offset delta) => _vm.moveBy(delta);
  @override
  void moveTo(Offset local) {}
  @override
  void pressLeft() => _vm.pressLeft();
  @override
  void releaseLeft() => _vm.releaseLeft();
  @override
  void clickLeft() => _vm.clickLeft();
  @override
  void clickRight() => _vm.clickRight();
  @override
  void scroll(int steps) => _vm.scroll(steps);
  @override
  void zoomEnd() => _vm.zoomEnd();
  @override
  void pan(Offset delta) => _vm.pan(delta);
  @override
  void longPressFeedback() => _vm.longPressFeedback();
}

/// Drops events that arrive after their connection attempt was abandoned.
class _AttemptListener implements RfbSessionListener {
  _AttemptListener(this._vm, this._attempt);

  final ViewerViewModel _vm;
  final int _attempt;

  bool get _live => !_vm._disposed && _attempt == _vm._attempt;

  @override
  void onFrame(FrameUpdate update) {
    if (_live) _vm.onFrame(update);
  }

  @override
  void onCursor(RfbCursor cursor) {
    if (_live) _vm.onCursor(cursor);
  }

  @override
  void onPointerMoved(RfbPointerPosition position) {
    if (_live) _vm.onPointerMoved(position);
  }

  @override
  void onStats(VncSessionStats stats) {
    if (_live) _vm.onStats(stats);
  }

  @override
  void onClipboard(String text) {
    if (_live) _vm.onClipboard(text);
  }

  @override
  void onBell() {
    if (_live) _vm.onBell();
  }

  @override
  void onClosed(String? reason) {
    if (_live) _vm.onClosed(reason);
  }
}
