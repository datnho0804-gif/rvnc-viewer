import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../data/services/rfb/rfb_protocol.dart';
import '../../logic/remote_canvas.dart';
import '../../logic/touch_controller.dart';
import '../../view_models/viewer_view_model.dart';

/// The remote screen. Takes touch, stylus, mouse and trackpad input.
class RemoteView extends StatefulWidget {
  const RemoteView({super.key, required this.viewModel, required this.fitArea});

  final ViewerViewModel viewModel;

  /// Size of this view while nothing covers part of it.
  final Size fitArea;

  @override
  State<RemoteView> createState() => _RemoteViewState();
}

class _RemoteViewState extends State<RemoteView> {
  static const double _wheelStep = 40;

  int _mouseButtons = 0;
  double _wheelRest = 0;

  ViewerViewModel get _vm => widget.viewModel;

  static bool _isMouse(PointerEvent e) => e.kind == PointerDeviceKind.mouse;

  void _syncMouseButtons(int pressed) {
    const map = <int, int>{
      kPrimaryMouseButton: RfbConstants.buttonLeft,
      kSecondaryMouseButton: RfbConstants.buttonRight,
      kMiddleMouseButton: RfbConstants.buttonMiddle,
    };
    for (final MapEntry(key: local, value: remote) in map.entries) {
      final isDown = pressed & local != 0;
      if (isDown == (_mouseButtons & local != 0)) continue;
      isDown ? _vm.pressButton(remote) : _vm.releaseButton(remote);
    }
    _mouseButtons = pressed;
  }

  void _mouse(PointerEvent e) {
    _vm.moveTo(e.localPosition);
    _syncMouseButtons(e.buttons);
  }

  void _scrollBy(double pixels) {
    _wheelRest += pixels;
    final steps = _wheelRest ~/ _wheelStep;
    if (steps == 0) return;
    _wheelRest -= steps * _wheelStep;
    _vm.scroll(steps);
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _vm.layoutCanvas(
          constraints.biggest,
          fitArea: widget.fitArea,
          dpr: dpr,
        );
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerHover: (e) => _vm.moveTo(e.localPosition),
          onPointerDown: (e) => _isMouse(e)
              ? _mouse(e)
              : _vm.touch.down(e.pointer, e.localPosition, e.timeStamp),
          onPointerMove: (e) => _isMouse(e)
              ? _mouse(e)
              : _vm.touch.move(e.pointer, e.localPosition, e.timeStamp),
          onPointerUp: (e) => _isMouse(e)
              ? _mouse(e)
              : _vm.touch.up(e.pointer, e.localPosition, e.timeStamp),
          onPointerCancel: (e) => _isMouse(e)
              ? _syncMouseButtons(0)
              : _vm.touch.cancel(e.pointer),
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) _scrollBy(e.scrollDelta.dy);
          },
          onPointerPanZoomUpdate: (e) => _scrollBy(-e.localPanDelta.dy),
          child: RepaintBoundary(
            child: CustomPaint(
              painter: RemoteCanvasPainter(_vm.canvas),
              size: Size.infinite,
              isComplex: true,
              willChange: true,
            ),
          ),
        );
      },
    );
  }
}

/// Feeds raw touches to a [TouchController].
class TouchSurface extends StatelessWidget {
  const TouchSurface({
    super.key,
    required this.controller,
    this.onTouched,
    this.child,
  });

  final TouchController controller;
  final VoidCallback? onTouched;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        controller.down(e.pointer, e.localPosition, e.timeStamp);
        onTouched?.call();
      },
      onPointerMove: (e) =>
          controller.move(e.pointer, e.localPosition, e.timeStamp),
      onPointerUp: (e) =>
          controller.up(e.pointer, e.localPosition, e.timeStamp),
      onPointerCancel: (e) => controller.cancel(e.pointer),
      child: child,
    );
  }
}
