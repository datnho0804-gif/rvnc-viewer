import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/connection_repository.dart';
import '../../../../domain/models/connection_models.dart';
import '../../../core/theme/app_theme.dart';
import '../logic/hardware_keys.dart';
import '../logic/typing_buffer.dart';
import '../view_models/viewer_view_model.dart';
import 'clipboard_sheet.dart';
import 'session_sheet.dart';
import 'widgets/key_panel.dart';
import 'widgets/remote_view.dart';
import 'widgets/session_overlay.dart';
import 'widgets/touchpad.dart';

/// How a session ended, for the screen that opened it.
enum ViewerExit { closed, edit }

/// The remote session. Upright, the picture sits above a laptop-like
/// touchpad. Sideways, it fills the screen next to a slim rail.
class ViewerScreen extends StatelessWidget {
  const ViewerScreen({
    super.key,
    required this.connection,
    required this.repository,
  });

  final SavedConnection connection;
  final ConnectionRepository repository;

  @override
  Widget build(BuildContext context) {
    // Remote screens are easiest on the eyes in dark surroundings, so a
    // session is dark whatever the app theme is.
    return Theme(
      data: AppTheme.dark,
      child: _Session(connection: connection, repository: repository),
    );
  }
}

class _Session extends StatefulWidget {
  const _Session({required this.connection, required this.repository});

  final SavedConnection connection;
  final ConnectionRepository repository;

  @override
  State<_Session> createState() => _SessionState();
}

class _SessionState extends State<_Session>
    with WidgetsBindingObserver {
  static const Duration _exitWindow = Duration(seconds: 2);

  late final ViewerViewModel _vm = ViewerViewModel(
    connection: widget.connection,
    repository: widget.repository,
  );

  final FocusNode _rootFocus = FocusNode(debugLabel: 'viewer');
  late final FocusNode _typingFocus =
      FocusNode(debugLabel: 'typing', onKeyEvent: _onKey);
  final TypingBuffer _typing = TypingBuffer();
  late final TextEditingController _typed =
      TextEditingController.fromValue(_typing.initialValue);
  late final HardwareKeys _keys = HardwareKeys(_vm.sendHardwareKey);

  final ValueNotifier<String?> _message = ValueNotifier<String?>(null);
  Timer? _messageTimer;
  DateTime? _backPressedAt;
  bool _showKeys = false;
  bool _railHidden = false;
  double _keyboardHeight = 0;
  bool? _immersive;
  bool _hadPicture = false;

  bool get _keyboardOpen => _typingFocus.hasFocus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _typingFocus.addListener(_onTypingFocusChanged);
    _vm
      ..addListener(_onSessionChanged)
      ..typingMoved.addListener(_restartTyping);
    unawaited(_vm.connect());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _messageTimer?.cancel();
    _vm.typingMoved.removeListener(_restartTyping);
    _vm
      ..removeListener(_onSessionChanged)
      ..dispose();
    _typingFocus.dispose();
    _rootFocus.dispose();
    _typed.dispose();
    _message.dispose();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  // ===== App and session events =====

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _vm.setInBackground(false);
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        _keys.releaseAll();
        _vm.setInBackground(true);
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final view = View.of(context);
    final height = view.viewInsets.bottom / view.devicePixelRatio;
    // The keyboard was closed with its own button or the back gesture.
    if (_keyboardHeight > 50 && height == 0 && _keyboardOpen) _hideKeyboard();
    _keyboardHeight = height;
  }

  void _onSessionChanged() {
    if (_vm.hasPicture != _hadPicture) {
      _hadPicture = _vm.hasPicture;
      // Physical keys go to the remote computer, or to the password field.
      _hadPicture ? _rootFocus.requestFocus() : _rootFocus.unfocus();
    }
    setState(() {});
  }

  void _say(String message) {
    _message.value = message;
    _messageTimer?.cancel();
    _messageTimer =
        Timer(const Duration(milliseconds: 2600), () => _message.value = null);
  }

  // ===== Keyboard =====

  void _onTypingFocusChanged() {
    _restartTyping();
    if (!_typingFocus.hasFocus && _vm.hasPicture) _rootFocus.requestFocus();
    setState(() {});
  }

  void _toggleKeyboard() {
    if (_keyboardOpen) {
      _hideKeyboard();
    } else {
      _showKeys = false;
      _typingFocus.requestFocus();
    }
  }

  void _hideKeyboard() => _rootFocus.requestFocus();

  void _toggleKeys() => setState(() {
        _showKeys = !_showKeys;
        if (_showKeys && _keyboardOpen) _hideKeyboard();
      });

  void _restartTyping() {
    _typing.reset();
    if (_typed.value != _typing.initialValue) {
      _typed.value = _typing.initialValue;
    }
  }

  void _onTyped(String text) {
    _vm.type(_typing.update(text));
    if (_typing.shouldReset(_typed.value)) _restartTyping();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) =>
      _vm.isConnected && _keys.handle(event, typing: _keyboardOpen)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;

  // ===== Actions =====

  void _leave([ViewerExit how = ViewerExit.closed]) =>
      Navigator.of(context).pop(how);

  /// Swiping in from the edge is easy to do by accident on the touchpad, so
  /// the back gesture closes panels first and then has to be repeated.
  void _onBack(bool didPop, Object? _) {
    if (didPop) return;
    if (!_vm.hasPicture) {
      _leave();
    } else if (_keyboardOpen) {
      _hideKeyboard();
    } else if (_showKeys) {
      _toggleKeys();
    } else {
      final now = DateTime.now();
      final last = _backPressedAt;
      if (last != null && now.difference(last) < _exitWindow) {
        _leave();
      } else {
        _backPressedAt = now;
        _say('Quay lại lần nữa để ngắt kết nối');
      }
    }
  }

  void _switchMode() {
    final next = _vm.usesTouchpad ? InputMode.directTouch : InputMode.touchpad;
    _vm.setInputMode(next);
    _say(next.hint);
  }

  Future<void> _openClipboard() async {
    final message = await showClipboardSheet(context, _vm);
    if (message != null && mounted) _say(message);
  }

  Future<void> _openMore() async {
    final action = await showSessionSheet(context, _vm);
    if (!mounted) return;
    switch (action) {
      case SessionAction.disconnect:
        _leave();
      case SessionAction.screenshot:
        final where = await _vm.saveScreenshot();
        if (!mounted) return;
        _say(where == null ? 'Chưa lưu được ảnh' : 'Đã lưu ảnh vào $where');
      case null:
        break;
    }
  }

  List<_Tool> get _tools => <_Tool>[
        _Tool(
          Icons.keyboard_rounded,
          'Bàn phím',
          _vm.viewOnly ? null : _toggleKeyboard,
          active: _keyboardOpen,
        ),
        _Tool(
          Icons.keyboard_command_key_rounded,
          'Phím tắt',
          _vm.viewOnly ? null : _toggleKeys,
          active: _showKeys,
        ),
        if (_vm.viewOnly)
          _Tool(Icons.visibility_outlined, 'Chỉ xem', _switchMode)
        else if (_vm.usesTouchpad)
          _Tool(Icons.mouse_outlined, 'Bàn di', _switchMode)
        else
          _Tool(Icons.touch_app_outlined, 'Chạm', _switchMode),
        _Tool(
          Icons.content_paste_rounded,
          'Sao chép',
          _vm.viewOnly ? null : _openClipboard,
          dot: _vm.hasNewClipboard,
        ),
        _Tool(Icons.tune_rounded, 'Thêm', _openMore),
      ];

  // ===== Layout =====

  void _setImmersive(bool on) {
    if (_immersive == on) return;
    _immersive = on;
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final sideways = size.width > size.height;
    _setImmersive(sideways && _vm.hasPicture);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemBars(Brightness.dark),
      child: PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: _onBack,
        child: Focus(
          focusNode: _rootFocus,
          onKeyEvent: _onKey,
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            child: Stack(
              children: <Widget>[
                if (_vm.hasPicture) ...<Widget>[
                  _typingField(),
                  if (sideways) _sideways(context) else _upright(context),
                ],
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: _vm.hasPicture,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      child: _vm.hasPicture
                          ? const SizedBox.expand()
                          : SessionOverlay(
                              viewModel: _vm,
                              onClose: _leave,
                              onEdit: () => _leave(ViewerExit.edit),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Receives what the on-screen keyboard types. Never visible.
  Widget _typingField() {
    return Positioned(
      left: 0,
      top: 0,
      width: 1,
      height: 1,
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: Opacity(
            opacity: 0,
            child: TextField(
              controller: _typed,
              focusNode: _typingFocus,
              onChanged: _onTyped,
              keyboardType: TextInputType.multiline,
              maxLines: null,
              autocorrect: false,
              enableInteractiveSelection: false,
              showCursor: false,
              decoration: null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _upright(BuildContext context) {
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final padding = MediaQuery.viewPaddingOf(context);
    final covered = math.max(0.0, insets - padding.bottom);
    final keyboard = _keyboardOpen;
    return Padding(
      padding: EdgeInsets.only(
        top: padding.top,
        bottom: padding.bottom + covered,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final screenHeight =
              constraints.maxHeight + covered - _TopBar.height;
          final withPad = _vm.usesTouchpad;
          final full = Size(
            constraints.maxWidth,
            withPad
                ? _pictureHeight(constraints.maxWidth, screenHeight)
                : screenHeight - _BottomBar.height,
          );
          final picture = _Picture(
            viewModel: _vm,
            message: _message,
            fitArea: full,
          );
          return Column(
            children: <Widget>[
              _TopBar(viewModel: _vm, onBack: _leave),
              if (withPad && !keyboard) ...<Widget>[
                SizedBox(height: full.height, child: picture),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    child: Touchpad(viewModel: _vm),
                  ),
                ),
              ] else
                Expanded(child: picture),
              if (keyboard)
                KeyStrip(viewModel: _vm, onHide: _hideKeyboard)
              else if (_showKeys)
                KeyPanel(viewModel: _vm),
              if (!keyboard) _BottomBar(tools: _tools),
            ],
          );
        },
      ),
    );
  }

  /// As tall as the picture needs, within what leaves room for the touchpad
  /// and for zooming in.
  double _pictureHeight(double width, double available) {
    final s = _vm.stats.value;
    final natural = s.width == 0 ? 0.0 : width * s.height / s.width;
    return natural.clamp(available * 0.32, available * 0.56);
  }

  Widget _sideways(BuildContext context) {
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final padding = MediaQuery.paddingOf(context);
    final railWidth = _railHidden ? 0.0 : _Rail.width;
    return Padding(
      padding: EdgeInsets.only(
        left: padding.left,
        right: padding.right,
        bottom: insets,
      ),
      child: Stack(
        children: <Widget>[
          Row(
            children: <Widget>[
              if (!_railHidden)
                _Rail(
                  tools: _tools,
                  onBack: _leave,
                  onHide: () => setState(() => _railHidden = true),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => Column(
                    children: <Widget>[
                      Expanded(
                        child: _Picture(
                          viewModel: _vm,
                          message: _message,
                          fitArea: Size(
                            constraints.maxWidth,
                            constraints.maxHeight + insets,
                          ),
                        ),
                      ),
                      if (_keyboardOpen)
                        KeyStrip(viewModel: _vm, onHide: _hideKeyboard)
                      else if (_showKeys)
                        KeyPanel(
                          viewModel: _vm,
                          compact: MediaQuery.sizeOf(context).height < 560,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (railWidth == 0)
            _RailHandle(onTap: () => setState(() => _railHidden = false)),
        ],
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({
    required this.viewModel,
    required this.message,
    required this.fitArea,
  });

  final ViewerViewModel viewModel;
  final ValueListenable<String?> message;
  final Size fitArea;

  @override
  Widget build(BuildContext context) {
    final reconnecting = viewModel.phase == ViewerPhase.reconnecting;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Opacity(
            opacity: reconnecting ? 0.45 : 1,
            child: RemoteView(viewModel: viewModel, fitArea: fitArea),
          ),
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: IgnorePointer(
              child: ValueListenableBuilder<String?>(
                valueListenable: message,
                builder: (context, said, _) {
                  final text = reconnecting
                      ? 'Mất kết nối, đang nối lại…'
                      : said;
                  return AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: text == null
                        ? const SizedBox.shrink()
                        : _Pill(key: ValueKey<String>(text), text: text),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 460),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.inverseSurface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelMedium
                ?.copyWith(color: theme.colorScheme.onInverseSurface),
          ),
        ),
      ),
    );
  }
}

/// Name of the computer and how good the connection is.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.viewModel, required this.onBack});

  static const double height = 56;

  final ViewerViewModel viewModel;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: height,
      child: Row(
        children: <Widget>[
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Ngắt kết nối',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: onBack,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              viewModel.connection.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(width: 12),
          _Latency(viewModel: viewModel),
          const SizedBox(width: 18),
        ],
      ),
    );
  }
}

class _Latency extends StatelessWidget {
  const _Latency({required this.viewModel});

  final ViewerViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = StatusColors.of(context);
    return ValueListenableBuilder<VncSessionStats>(
      valueListenable: viewModel.stats,
      builder: (context, s, _) {
        final color = s.latencyMs < 80
            ? status.good
            : s.latencyMs < 250
                ? status.slow
                : theme.colorScheme.error;
        return Semantics(
          label: 'Độ trễ ${s.latencyMs} mili giây',
          excludeSemantics: true,
          child: Row(
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Text(
                s.latencyText,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Tool {
  const _Tool(
    this.icon,
    this.label,
    this.onPressed, {
    this.active = false,
    this.dot = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool active;

  /// Marks something new to look at.
  final bool dot;
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.tool, required this.showLabel});

  final _Tool tool;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = tool.onPressed == null
        ? colors.outline
        : tool.active
            ? colors.onPrimaryContainer
            : colors.onSurface;
    final button = Semantics(
      button: true,
      enabled: tool.onPressed != null,
      toggled: tool.active,
      label: tool.label,
      excludeSemantics: true,
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        onTap: tool.onPressed,
        child: Ink(
          decoration: BoxDecoration(
            color: tool.active ? colors.primaryContainer : null,
            borderRadius: BorderRadius.circular(AppTheme.controlRadius),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Badge(
                isLabelVisible: tool.dot,
                smallSize: 9,
                backgroundColor: colors.tertiary,
                child: Icon(tool.icon, size: 24, color: color),
              ),
              if (showLabel) ...<Widget>[
                const SizedBox(height: 3),
                Text(
                  tool.label,
                  maxLines: 1,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.2),
                  style: theme.textTheme.labelSmall?.copyWith(color: color),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return showLabel ? button : Tooltip(message: tool.label, child: button);
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.tools});

  static const double height = 68;

  final List<_Tool> tools;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: <Widget>[
            for (final tool in tools)
              Expanded(child: _ToolButton(tool: tool, showLabel: true)),
          ],
        ),
      ),
    );
  }
}

/// Controls beside the picture when the device is held sideways, where wide
/// phones have room to spare.
class _Rail extends StatelessWidget {
  const _Rail({
    required this.tools,
    required this.onBack,
    required this.onHide,
  });

  static const double width = 60;

  final List<_Tool> tools;
  final VoidCallback onBack;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labels = constraints.maxHeight >= 520;
          final all = <_Tool>[
            _Tool(Icons.arrow_back_rounded, 'Thoát', onBack),
            ...tools,
            _Tool(Icons.chevron_left_rounded, 'Ẩn', onHide),
          ];
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: <Widget>[
                  for (final tool in all)
                    SizedBox(
                      width: width - 6,
                      height: labels ? 60 : 50,
                      child: _ToolButton(tool: tool, showLabel: labels),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Brings the hidden rail back.
class _RailHandle extends StatelessWidget {
  const _RailHandle({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: colors.surfaceContainerHigh.withValues(alpha: 0.78),
        borderRadius:
            const BorderRadius.horizontal(right: Radius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          canRequestFocus: false,
          onTap: onTap,
          child: const SizedBox(
            width: 32,
            height: 76,
            child: Tooltip(
              message: 'Hiện thanh công cụ',
              child: Icon(Icons.chevron_right_rounded),
            ),
          ),
        ),
      ),
    );
  }
}
