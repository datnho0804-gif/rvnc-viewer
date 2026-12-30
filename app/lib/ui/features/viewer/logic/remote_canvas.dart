import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import '../../../../data/services/rfb/rfb_protocol.dart';
import '../../../../data/services/rfb/rfb_session.dart';
import 'remote_viewport.dart';

/// The remote picture and pointer. Notifies the painter directly, so new
/// frames and pointer movement repaint one layer and rebuild no widgets.
class RemoteCanvas extends ChangeNotifier {
  final RemoteViewport viewport = RemoteViewport();

  ui.Image? _image;
  ui.Image? _cursorImage;
  Offset _cursorHotspot = Offset.zero;
  Offset _cursor = Offset.zero;
  bool _showPointer = true;
  bool _pointerPressed = false;
  Future<void> _work = Future<void>.value();
  bool _disposed = false;

  ui.Image? get image => _image;
  Offset get cursor => _cursor;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Uploads the changed areas and shows them. Completes when done.
  Future<void> present(FrameUpdate update) =>
      _work = _work.then((_) => _present(update)).catchError((Object _) {});

  Future<void> _present(FrameUpdate update) async {
    if (_disposed) return;
    final patches = await Future.wait(<Future<ui.Image>>[
      for (final p in update.patches)
        _upload(p.takePixels(), p.rect.w, p.rect.h),
    ]);
    if (_disposed) {
      for (final p in patches) {
        p.dispose();
      }
      return;
    }

    final previous = _image;
    if (patches.length == 1 &&
        patches.single.width == update.width &&
        patches.single.height == update.height) {
      _image = patches.single;
    } else {
      // Merge the small patches into a copy of the last frame on the GPU.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final paint = Paint()
        ..blendMode = BlendMode.src
        ..isAntiAlias = false;
      if (previous != null) canvas.drawImage(previous, Offset.zero, paint);
      for (final (i, p) in update.patches.indexed) {
        canvas.drawImage(
          patches[i],
          Offset(p.rect.x.toDouble(), p.rect.y.toDouble()),
          paint,
        );
      }
      final picture = recorder.endRecording();
      _image = picture.toImageSync(update.width, update.height);
      picture.dispose();
      for (final p in patches) {
        p.dispose();
      }
    }
    previous?.dispose();
    viewport.setRemoteSize(update.width, update.height);
    _changed();
  }

  static Future<ui.Image> _upload(Uint8List rgba, int width, int height) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  Future<void> setCursorShape(RfbCursor shape) async {
    final next = shape.width == 0 || shape.height == 0
        ? null
        : await _upload(shape.rgbaPixels, shape.width, shape.height);
    if (_disposed) {
      next?.dispose();
      return;
    }
    _cursorImage?.dispose();
    _cursorImage = next;
    _cursorHotspot = Offset(shape.hotX.toDouble(), shape.hotY.toDouble());
    _changed();
  }

  void setCursor(Offset remote) {
    if (remote == _cursor) return;
    _cursor = remote;
    _changed();
  }

  /// [visible] is off when the pointer has no meaning, such as view-only.
  void setPointerStyle({required bool visible, required bool pressed}) {
    if (visible == _showPointer && pressed == _pointerPressed) return;
    _showPointer = visible;
    _pointerPressed = pressed;
    _changed();
  }

  /// Applies a change to [viewport] and repaints.
  void updateViewport(void Function(RemoteViewport viewport) change) {
    change(viewport);
    _changed();
  }

  /// Encodes the current picture as PNG, scaled down to [maxWidth] if given.
  Future<Uint8List?> toPng({int? maxWidth}) async {
    final source = _image;
    if (source == null) return null;
    var image = source.clone();
    if (maxWidth != null && image.width > maxWidth) {
      final height = (image.height * maxWidth / image.width).round();
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        Offset.zero & Size(maxWidth.toDouble(), height.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );
      image.dispose();
      final picture = recorder.endRecording();
      image = await picture.toImage(maxWidth, height);
      picture.dispose();
    }
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  @override
  void dispose() {
    _disposed = true;
    _image?.dispose();
    _image = null;
    _cursorImage?.dispose();
    _cursorImage = null;
    super.dispose();
  }
}

/// Paints a [RemoteCanvas].
class RemoteCanvasPainter extends CustomPainter {
  RemoteCanvasPainter(this.remote) : super(repaint: remote);

  final RemoteCanvas remote;

  /// Smallest pointer height, so it stays findable on a phone.
  static const double _minCursorHeight = 20;

  @override
  void paint(Canvas canvas, Size size) {
    final image = remote._image;
    final viewport = remote.viewport;
    if (image == null || !viewport.isReady) return;

    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        viewport.displayRect,
        Paint()
          ..isAntiAlias = false
          ..filterQuality = FilterQuality.medium,
      );
    if (remote._showPointer) _paintPointer(canvas, viewport);
    canvas.restore();
  }

  void _paintPointer(Canvas canvas, RemoteViewport viewport) {
    final position = viewport.toLocal(remote._cursor);

    if (remote._pointerPressed) {
      canvas.drawCircle(
        position,
        17,
        Paint()..color = const Color(0x5915A0E8),
      );
    }

    final shape = remote._cursorImage;
    if (shape != null) {
      final scale =
          math.max(viewport.scale, _minCursorHeight / shape.height);
      canvas.drawImageRect(
        shape,
        Offset.zero & Size(shape.width.toDouble(), shape.height.toDouble()),
        (position - remote._cursorHotspot * scale) &
            Size(shape.width * scale, shape.height * scale),
        Paint()..filterQuality = FilterQuality.medium,
      );
      return;
    }

    // The server has not told us its pointer shape: draw a plain arrow.
    final arrow = Path()
      ..moveTo(0, 0)
      ..lineTo(0, 17)
      ..lineTo(4, 13.4)
      ..lineTo(6.8, 19.6)
      ..lineTo(9.6, 18.4)
      ..lineTo(6.9, 12.3)
      ..lineTo(12.2, 12)
      ..close();
    canvas
      ..save()
      ..translate(position.dx, position.dy)
      ..drawPath(
        arrow,
        Paint()
          ..color = const Color(0xFF0C1B3D)
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 2.4,
      )
      ..drawPath(arrow, Paint()..color = const Color(0xFFFFFFFF))
      ..restore();
  }

  @override
  bool shouldRepaint(RemoteCanvasPainter oldDelegate) =>
      oldDelegate.remote != remote;
}
