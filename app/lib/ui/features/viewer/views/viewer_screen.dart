import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/connection_repository.dart';
import '../../../../data/services/rfb/rfb_protocol.dart';
import '../../../../domain/models/connection_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/rvnc_logo.dart';
import '../view_models/viewer_view_model.dart';
import 'clipboard_sheet.dart';
import 'session_settings_sheet.dart';
import 'special_keys_bar.dart';

/// Full-screen interactive VNC Remote Desktop Viewer screen.
class ViewerScreen extends StatefulWidget {
  const ViewerScreen({
    super.key,
    required this.connection,
    required this.repository,
    this.runtimePassword,
  });

  final SavedConnection connection;
  final ConnectionRepository repository;
  final String? runtimePassword;

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  static const String _sentinel = '\u200B';

  late final ViewerViewModel _vm;
  final FocusNode _keyboardFocusNode = FocusNode();
  final TextEditingController _keyboardCtrl =
      TextEditingController(text: _sentinel);

  bool _showControls = true;
  bool _showSpecialKeys = false;
  bool _showQuickMouse = true;
  bool _keyboardVisible = false;
  int _lastSeenBellCount = 0;

  // Viewport zoom & pan
  double _zoom = 1.0;
  Offset _panOffset = Offset.zero;
  double _gestureStartZoom = 1.0;
  Offset _lastFocalPoint = Offset.zero;
  int _activePointers = 0;
  Size _viewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _vm = ViewerViewModel(
      connection: widget.connection,
      repository: widget.repository,
      runtimePassword: widget.runtimePassword,
      onPasswordPrompt: _promptVncPassword,
    );
    _vm.addListener(_onViewModelChanged);
    _vm.connect();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<PasswordPromptResult?> _promptVncPassword(String machineName) async {
    if (!mounted) return null;
    final passCtrl = TextEditingController();
    var remember = true;
    var obscure = true;

    final result = await showDialog<PasswordPromptResult>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Yêu cầu xác thực VNC'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Nhập mật khẩu để kết nối tới "$machineName":',
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passCtrl,
                obscureText: obscure,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Mật khẩu VNC',
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () => setDialogState(() => obscure = !obscure),
                  ),
                ),
                onSubmitted: (_) => Navigator.of(ctx).pop(
                  PasswordPromptResult(
                    password: passCtrl.text,
                    remember: remember,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Nhớ mật khẩu cho lần sau'),
                value: remember,
                onChanged: (v) =>
                    setDialogState(() => remember = v ?? true),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('HỦY'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(
                PasswordPromptResult(
                  password: passCtrl.text,
                  remember: remember,
                ),
              ),
              child: const Text('TIẾP TỤC'),
            ),
          ],
        ),
      ),
    );
    passCtrl.dispose();
    return result;
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _vm.removeListener(_onViewModelChanged);
    _vm.dispose();
    _keyboardFocusNode.dispose();
    _keyboardCtrl.dispose();
    super.dispose();
  }

  void _onViewModelChanged() {
    if (!mounted) return;
    if (_vm.bellCount != _lastSeenBellCount) {
      _lastSeenBellCount = _vm.bellCount;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Row(
            children: <Widget>[
              Icon(Icons.notifications_active_rounded, color: Colors.amber),
              SizedBox(width: 8),
              Text('Tín hiệu chuông (Bell) từ máy tính từ xa'),
            ],
          ),
        ),
      );
    }
  }

  void _resetZoom() {
    setState(() {
      _zoom = 1.0;
      _panOffset = Offset.zero;
    });
  }

  double _computeBaseScale(Size viewport, int rw, int rh) {
    if (rw <= 0 || rh <= 0 || viewport.width <= 0 || viewport.height <= 0) {
      return 1.0;
    }
    final sx = viewport.width / rw;
    final sy = viewport.height / rh;
    return switch (_vm.scalingMode) {
      ScalingMode.fit => math.min(sx, sy),
      ScalingMode.fill => math.max(sx, sy),
      ScalingMode.actualSize => 1.0,
    };
  }

  Rect _computeDisplayRect(Size viewport, int rw, int rh) {
    final effScale = _computeBaseScale(viewport, rw, rh) * _zoom;
    final dw = rw * effScale;
    final dh = rh * effScale;
    final left = (viewport.width - dw) / 2 + _panOffset.dx;
    final top = (viewport.height - dh) / 2 + _panOffset.dy;
    return Rect.fromLTWH(left, top, dw, dh);
  }

  Offset? _localToRemote(Offset local) {
    final rw = _vm.remoteWidth;
    final rh = _vm.remoteHeight;
    if (rw <= 0 || rh <= 0 || _viewportSize == Size.zero) return null;
    final rect = _computeDisplayRect(_viewportSize, rw, rh);
    if (rect.width <= 0 || rect.height <= 0) return null;
    final rx = (local.dx - rect.left) * rw / rect.width;
    final ry = (local.dy - rect.top) * rh / rect.height;
    return Offset(
      rx.clamp(0, (rw - 1).toDouble()),
      ry.clamp(0, (rh - 1).toDouble()),
    );
  }

  void _toggleSoftKeyboard() {
    setState(() => _keyboardVisible = !_keyboardVisible);
    if (_keyboardVisible) {
      _resetSentinel();
      _keyboardFocusNode.requestFocus();
    } else {
      _keyboardFocusNode.unfocus();
    }
  }

  void _resetSentinel() {
    _keyboardCtrl.value = const TextEditingValue(
      text: _sentinel,
      selection: TextSelection.collapsed(offset: 1),
    );
  }

  void _onHiddenTextChanged(String value) {
    if (value.isEmpty) {
      _vm.sendBackspace();
      _resetSentinel();
      return;
    }
    final stripped = value.replaceAll(_sentinel, '');
    if (stripped.isNotEmpty) {
      _vm.sendTypedText(stripped);
      _resetSentinel();
    }
  }

  Future<void> _handleCaptureScreenshot() async {
    final res = await _vm.captureScreenshot();
    if (!mounted) return;
    if (res == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa có khung hình nào để chụp.')),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: <Widget>[
            Icon(Icons.photo_camera_rounded),
            SizedBox(width: 8),
            Text('Đã chụp ảnh màn hình'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(
                res.bytes,
                height: 190,
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              res.savedFile != null
                  ? 'Đã lưu tệp PNG:\n${res.savedFile!.path}'
                  : 'Đã chụp ảnh (${(res.bytes.length / 1024).toStringAsFixed(0)} KB)',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleExit() async {
    await _vm.disconnectAndSaveThumbnail();
    if (mounted) Navigator.of(context).pop(true);
  }

  void _openClipboardSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ClipboardSheet(viewModel: _vm),
    );
  }

  void _openSettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SessionSettingsSheet(
        viewModel: _vm,
        onResetZoom: _resetZoom,
        onDisconnect: _handleExit,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleExit();
      },
      child: Scaffold(
        backgroundColor: AppTheme.viewerCanvasBg,
        resizeToAvoidBottomInset: true,
        body: ListenableBuilder(
          listenable: _vm,
          builder: (context, _) {
            return Stack(
              children: <Widget>[
                // Hidden off-screen TextField bridging Android IME soft keyboard
                Positioned(
                  left: -200,
                  top: -200,
                  width: 120,
                  height: 40,
                  child: TextField(
                    focusNode: _keyboardFocusNode,
                    controller: _keyboardCtrl,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.text,
                    textInputAction: TextInputAction.send,
                    onChanged: _onHiddenTextChanged,
                    onSubmitted: (_) {
                      _vm.sendSpecialKey(RfbKeySyms.returnKey);
                      _resetSentinel();
                      _keyboardFocusNode.requestFocus();
                    },
                  ),
                ),

                // Main remote framebuffer viewport
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      _viewportSize = constraints.biggest;
                      return _buildViewport(constraints.biggest);
                    },
                  ),
                ),

                // Connecting / Error full-screen overlay
                if (_vm.state == ViewerConnectionState.connecting)
                  _buildConnectingOverlay(),
                if (_vm.state == ViewerConnectionState.error ||
                    _vm.state == ViewerConnectionState.disconnected)
                  _buildErrorOverlay(),

                // Top floating HUD toolbar
                if (_vm.state == ViewerConnectionState.connected)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: SafeArea(
                      bottom: false,
                      child: _showControls
                          ? _buildTopToolbar()
                          : _buildCollapsedPill(),
                    ),
                  ),

                // View-only indicator pill
                if (_vm.state == ViewerConnectionState.connected &&
                    _vm.viewOnly)
                  Positioned(
                    top: _showControls ? 72 : 16,
                    left: 16,
                    child: SafeArea(
                      bottom: false,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.warningAmber.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.visibility_rounded,
                              size: 14,
                              color: Colors.black87,
                            ),
                            SizedBox(width: 5),
                            Text(
                              'CHỈ XEM',
                              style: TextStyle(
                                color: Colors.black87,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Quick mobile mouse control dock (right edge)
                if (_vm.state == ViewerConnectionState.connected &&
                    _showControls &&
                    _showQuickMouse &&
                    !_vm.viewOnly)
                  Positioned(
                    right: 12,
                    bottom: _showSpecialKeys ? 110 : 22,
                    child: SafeArea(
                      top: false,
                      child: _buildQuickMouseDock(),
                    ),
                  ),

                // Special Keys Bar docked at bottom
                if (_vm.state == ViewerConnectionState.connected &&
                    _showSpecialKeys)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SpecialKeysBar(viewModel: _vm),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildViewport(Size viewport) {
    final rw = _vm.remoteWidth;
    final rh = _vm.remoteHeight;
    final displayRect = _computeDisplayRect(viewport, rw, rh);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: (details) {
        _gestureStartZoom = _zoom;
        _lastFocalPoint = details.localFocalPoint;
        _activePointers = details.pointerCount;
        if (details.pointerCount == 1 &&
            !_vm.viewOnly &&
            _vm.inputMode == InputMode.directTouch) {
          final remote = _localToRemote(details.localFocalPoint);
          if (remote != null) {
            _vm.moveCursorAbsolute(remote.dx, remote.dy);
          }
        }
      },
      onScaleUpdate: (details) {
        final focalDelta = details.localFocalPoint - _lastFocalPoint;
        _lastFocalPoint = details.localFocalPoint;

        if (details.pointerCount >= 2 || _activePointers >= 2) {
          _activePointers = details.pointerCount;
          setState(() {
            _zoom = (_gestureStartZoom * details.scale).clamp(0.5, 5.0);
            _panOffset += focalDelta;
          });
          return;
        }

        // Single finger drag
        if (_vm.viewOnly) {
          setState(() => _panOffset += focalDelta);
          return;
        }

        if (_vm.inputMode == InputMode.touchpad) {
          final effScale =
              math.max(0.25, _computeBaseScale(viewport, rw, rh) * _zoom);
          _vm.moveCursorRelative(
            focalDelta.dx / effScale,
            focalDelta.dy / effScale,
          );
        } else {
          final remote = _localToRemote(details.localFocalPoint);
          if (remote != null) {
            _vm.moveCursorAbsolute(
              remote.dx,
              remote.dy,
              buttonMask: RfbConstants.buttonLeft,
            );
          }
        }
      },
      onScaleEnd: (_) {
        if (_vm.inputMode == InputMode.directTouch &&
            !_vm.viewOnly &&
            _activePointers == 1) {
          _vm.moveCursorAbsolute(_vm.cursorX, _vm.cursorY, buttonMask: 0);
        }
        _activePointers = 0;
      },
      onTapUp: (details) {
        if (_vm.viewOnly) {
          setState(() => _showControls = !_showControls);
          return;
        }
        if (_vm.inputMode == InputMode.directTouch) {
          final remote = _localToRemote(details.localPosition);
          if (remote != null) {
            _vm.moveCursorAbsolute(remote.dx, remote.dy);
            _vm.tapLeft();
          }
        } else {
          _vm.tapLeft();
        }
      },
      onDoubleTap: () {
        if (!_vm.viewOnly) _vm.doubleTapLeft();
      },
      onLongPressStart: (details) {
        if (_vm.viewOnly) return;
        if (_vm.inputMode == InputMode.directTouch) {
          final remote = _localToRemote(details.localPosition);
          if (remote != null) {
            _vm.moveCursorAbsolute(remote.dx, remote.dy);
            _vm.tapRight();
          }
        } else {
          _vm.toggleDragHold();
        }
      },
      child: CustomPaint(
        size: viewport,
        painter: _RemoteFramebufferPainter(
          image: _vm.frameImage,
          displayRect: displayRect,
          remoteWidth: rw,
          remoteHeight: rh,
          cursorX: _vm.cursorX,
          cursorY: _vm.cursorY,
          showVirtualCursor:
              _vm.inputMode == InputMode.touchpad && !_vm.viewOnly,
          isDragging: _vm.isDraggingLeft,
        ),
      ),
    );
  }

  Widget _buildTopToolbar() {
    final stats = _vm.stats;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xE611192B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 12,
          ),
        ],
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Ngắt kết nối',
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
            onPressed: _handleExit,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  widget.connection.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${stats.width}×${stats.height} • ${stats.fps.toStringAsFixed(0)} FPS • ${stats.latencyMs}ms',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          _ToolbarIcon(
            icon: Icons.keyboard_rounded,
            tooltip: 'Bàn phím mềm',
            active: _keyboardVisible,
            onTap: _vm.viewOnly ? null : _toggleSoftKeyboard,
          ),
          _ToolbarIcon(
            icon: Icons.keyboard_command_key_rounded,
            tooltip: 'Phím đặc biệt',
            active: _showSpecialKeys,
            onTap: () => setState(() => _showSpecialKeys = !_showSpecialKeys),
          ),
          _ToolbarIcon(
            icon: Icons.content_paste_rounded,
            tooltip: 'Clipboard 2 chiều',
            showBadge: _vm.hasUnreadClipboard,
            onTap: _openClipboardSheet,
          ),
          _ToolbarIcon(
            icon: Icons.photo_camera_outlined,
            tooltip: 'Chụp ảnh màn hình',
            onTap: _handleCaptureScreenshot,
          ),
          _ToolbarIcon(
            icon: Icons.tune_rounded,
            tooltip: 'Cài đặt phiên',
            onTap: _openSettingsSheet,
          ),
          _ToolbarIcon(
            icon: Icons.keyboard_arrow_up_rounded,
            tooltip: 'Thu gọn thanh công cụ',
            onTap: () => setState(() => _showControls = false),
          ),
        ],
      ),
    );
  }

  Widget _buildCollapsedPill() {
    return Align(
      alignment: Alignment.topCenter,
      child: GestureDetector(
        onTap: () => setState(() => _showControls = true),
        child: Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xCC11192B),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.keyboard_arrow_down_rounded,
                  color: Colors.white, size: 18),
              SizedBox(width: 4),
              Text(
                'Thanh công cụ',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickMouseDock() {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xD911192B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _MiniMouseBtn(
            label: 'L',
            tooltip: 'Chuột trái',
            onTap: _vm.tapLeft,
          ),
          const SizedBox(height: 5),
          _MiniMouseBtn(
            label: 'R',
            tooltip: 'Chuột phải',
            onTap: _vm.tapRight,
          ),
          const SizedBox(height: 5),
          _MiniMouseBtn(
            icon: Icons.pan_tool_alt_outlined,
            tooltip: 'Giữ kéo thả (Drag)',
            active: _vm.isDraggingLeft,
            onTap: _vm.toggleDragHold,
          ),
          const SizedBox(height: 5),
          _MiniMouseBtn(
            icon: Icons.arrow_drop_up_rounded,
            tooltip: 'Cuộn lên',
            onTap: () => _vm.scrollVertical(-2),
          ),
          const SizedBox(height: 5),
          _MiniMouseBtn(
            icon: Icons.arrow_drop_down_rounded,
            tooltip: 'Cuộn xuống',
            onTap: () => _vm.scrollVertical(2),
          ),
          const SizedBox(height: 5),
          _MiniMouseBtn(
            icon: Icons.close_rounded,
            tooltip: 'Ẩn nút chuột nhanh',
            onTap: () => setState(() => _showQuickMouse = false),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectingOverlay() {
    return Positioned.fill(
      child: Container(
        color: AppTheme.viewerCanvasBg.withValues(alpha: 0.94),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const RvncLogo(size: 64, wide: true),
            const SizedBox(height: 20),
            const SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: AppTheme.primaryBlue,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              widget.connection.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _vm.statusText,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white70,
                side: const BorderSide(color: Color(0xFF334155)),
              ),
              onPressed: _handleExit,
              icon: const Icon(Icons.close),
              label: const Text('Hủy kết nối'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorOverlay() {
    return Positioned.fill(
      child: Container(
        color: AppTheme.viewerCanvasBg.withValues(alpha: 0.95),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.wifi_off_rounded,
                  color: Color(0xFFF87171),
                  size: 40,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Không thể kết nối tới máy đích',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _vm.errorMessage ?? 'Phiên điều khiển đã kết thúc.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 14),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF475569)),
                    ),
                    onPressed: _handleExit,
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('Quay lại'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: _vm.connect,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Thử lại'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarIcon extends StatelessWidget {
  const _ToolbarIcon({
    required this.icon,
    required this.tooltip,
    this.active = false,
    this.showBadge = false,
    this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool active;
  final bool showBadge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        IconButton(
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
          icon: Icon(
            icon,
            size: 21,
            color: onTap == null
                ? Colors.white24
                : (active ? AppTheme.primaryBlue : Colors.white),
          ),
        ),
        if (showBadge)
          Positioned(
            right: 7,
            top: 7,
            child: Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: AppTheme.demoEmerald,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );
  }
}

class _MiniMouseBtn extends StatelessWidget {
  const _MiniMouseBtn({
    this.label,
    this.icon,
    required this.tooltip,
    this.active = false,
    required this.onTap,
  });

  final String? label;
  final IconData? icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? AppTheme.primaryBlue : const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 36,
            child: Center(
              child: icon != null
                  ? Icon(icon, size: 19, color: Colors.white)
                  : Text(
                      label ?? '',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RemoteFramebufferPainter extends CustomPainter {
  _RemoteFramebufferPainter({
    required this.image,
    required this.displayRect,
    required this.remoteWidth,
    required this.remoteHeight,
    required this.cursorX,
    required this.cursorY,
    required this.showVirtualCursor,
    required this.isDragging,
  });

  final ui.Image? image;
  final Rect displayRect;
  final int remoteWidth;
  final int remoteHeight;
  final double cursorX;
  final double cursorY;
  final bool showVirtualCursor;
  final bool isDragging;

  @override
  void paint(Canvas canvas, Size size) {
    final img = image;
    if (img == null || remoteWidth <= 0 || remoteHeight <= 0) return;

    final src = Rect.fromLTWH(
      0,
      0,
      img.width.toDouble(),
      img.height.toDouble(),
    );
    final paint = Paint()..filterQuality = FilterQuality.medium;
    canvas.drawImageRect(img, src, displayRect, paint);

    // Subtle remote border
    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(displayRect, borderPaint);

    // Virtual touchpad pointer reticle overlay
    if (showVirtualCursor) {
      final cx = displayRect.left + (cursorX / remoteWidth) * displayRect.width;
      final cy =
          displayRect.top + (cursorY / remoteHeight) * displayRect.height;
      final center = Offset(cx, cy);

      final ringColor = isDragging ? AppTheme.warningAmber : AppTheme.primaryBlue;
      canvas.drawCircle(
        center,
        isDragging ? 13 : 10,
        Paint()
          ..color = ringColor.withValues(alpha: 0.28)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        center,
        isDragging ? 13 : 10,
        Paint()
          ..color = ringColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      canvas.drawCircle(
        center,
        2.5,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RemoteFramebufferPainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.displayRect != displayRect ||
        oldDelegate.cursorX != cursorX ||
        oldDelegate.cursorY != cursorY ||
        oldDelegate.showVirtualCursor != showVirtualCursor ||
        oldDelegate.isDragging != isDragging;
  }
}
