import 'dart:math' as math;
import 'dart:ui';

import '../../../../domain/models/connection_models.dart';

/// Where the remote screen sits inside the viewing area, and at what scale.
///
/// The scale is in logical pixels per remote pixel. Panning never lets the
/// picture drift off its area: a side smaller than the area is centred, a
/// larger one always covers it.
class RemoteViewport {
  Size _view = Size.zero;
  Size _fitArea = Size.zero;
  int _remoteWidth = 0;
  int _remoteHeight = 0;
  double _pixelRatio = 1;
  ScalingMode _mode = ScalingMode.fit;
  double _scale = 1;
  Offset _origin = Offset.zero;
  bool _userZoomed = false;

  Size get view => _view;
  double get scale => _scale;
  bool get isReady => _remoteWidth > 0 && !_view.isEmpty;
  ScalingMode get mode => _mode;

  Rect get displayRect =>
      _origin & Size(_remoteWidth * _scale, _remoteHeight * _scale);

  /// Whether part of the remote screen is outside the viewing area.
  bool get overflows {
    final r = displayRect;
    return r.width > _view.width + 0.5 || r.height > _view.height + 0.5;
  }

  double get _fitScale => math.min(
        _fitArea.width / _remoteWidth,
        _fitArea.height / _remoteHeight,
      );

  double get _baseScale => switch (_mode) {
        ScalingMode.fit => _fitScale,
        ScalingMode.fill => math.max(
            _fitArea.width / _remoteWidth,
            _fitArea.height / _remoteHeight,
          ),
        // One remote pixel on exactly one physical pixel.
        ScalingMode.actualSize => 1 / _pixelRatio,
      };

  double get _minScale => math.min(_fitScale, _baseScale);
  double get _maxScale => math.max(_fitScale * 8, 3);

  /// Updates the viewing area. [fitArea] is its size without the on-screen
  /// keyboard, so opening the keyboard does not shrink the picture.
  void layout(Size view, {Size? fitArea, double pixelRatio = 1}) {
    final area = fitArea ?? view;
    if (view == _view && area == _fitArea && pixelRatio == _pixelRatio) return;
    _view = view;
    _fitArea = area;
    _pixelRatio = pixelRatio;
    _refit();
  }

  void setRemoteSize(int width, int height) {
    if (width == _remoteWidth && height == _remoteHeight) return;
    _remoteWidth = width;
    _remoteHeight = height;
    _userZoomed = false;
    _refit();
  }

  void setMode(ScalingMode mode) {
    _mode = mode;
    _userZoomed = false;
    _refit();
  }

  void reset() {
    _userZoomed = false;
    _refit();
  }

  void _refit() {
    if (_remoteWidth <= 0 || _view.isEmpty || _fitArea.isEmpty) return;
    _scale = _userZoomed ? _scale.clamp(_minScale, _maxScale) : _baseScale;
    _clampOrigin();
  }

  void zoomAt(Offset focal, double factor) {
    if (!isReady) return;
    final next = (_scale * factor).clamp(_minScale, _maxScale);
    _origin = focal - (focal - _origin) * (next / _scale);
    _scale = next;
    _userZoomed = true;
    _clampOrigin();
  }

  /// Snaps back to the exact base scale when a pinch ends close to it.
  void settle() {
    if (isReady && (_scale / _baseScale - 1).abs() < 0.05) reset();
  }

  void panBy(Offset delta) {
    _origin += delta;
    _clampOrigin();
  }

  void _clampOrigin() {
    double axis(double origin, double content, double view) => content <= view
        ? (view - content) / 2
        : origin.clamp(view - content, 0.0);
    _origin = Offset(
      axis(_origin.dx, _remoteWidth * _scale, _view.width),
      axis(_origin.dy, _remoteHeight * _scale, _view.height),
    );
  }

  Offset toLocal(Offset remote) => _origin + remote * _scale;

  /// Remote pixel under [local], clamped to the remote screen.
  Offset toRemote(Offset local) {
    final p = (local - _origin) / _scale;
    return Offset(
      p.dx.clamp(0, math.max(0, _remoteWidth - 1)).toDouble(),
      p.dy.clamp(0, math.max(0, _remoteHeight - 1)).toDouble(),
    );
  }

  /// Scrolls just enough to keep [remote] comfortably inside the area.
  void keepVisible(Offset remote) {
    if (!isReady || !overflows) return;
    final margin = math.min(72.0, _view.shortestSide * 0.22);
    final p = toLocal(remote);
    double shift(double pos, double size) => pos < margin
        ? margin - pos
        : (pos > size - margin ? size - margin - pos : 0);
    panBy(Offset(shift(p.dx, _view.width), shift(p.dy, _view.height)));
  }
}
