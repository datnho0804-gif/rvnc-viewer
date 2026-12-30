/// Integer rectangle in framebuffer coordinates.
class PixelRect {
  const PixelRect(this.x, this.y, this.w, this.h);

  final int x;
  final int y;
  final int w;
  final int h;

  int get area => w * h;
  int get right => x + w;
  int get bottom => y + h;

  PixelRect union(PixelRect o) {
    final l = x < o.x ? x : o.x;
    final t = y < o.y ? y : o.y;
    final r = right > o.right ? right : o.right;
    final b = bottom > o.bottom ? bottom : o.bottom;
    return PixelRect(l, t, r - l, b - t);
  }

  @override
  bool operator ==(Object other) =>
      other is PixelRect &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h;

  @override
  int get hashCode => Object.hash(x, y, w, h);

  @override
  String toString() => 'PixelRect($x, $y, $w×$h)';
}

/// Accumulates the parts of the framebuffer that changed since the last frame
/// was handed to the UI, so only those pixels are uploaded to the GPU.
class DirtyRegion {
  static const int _maxRects = 8;

  final List<PixelRect> _rects = <PixelRect>[];

  bool get isEmpty => _rects.isEmpty;

  void add(PixelRect rect, int boundsW, int boundsH) {
    final l = rect.x < 0 ? 0 : rect.x;
    final t = rect.y < 0 ? 0 : rect.y;
    final r = rect.right > boundsW ? boundsW : rect.right;
    final b = rect.bottom > boundsH ? boundsH : rect.bottom;
    if (r <= l || b <= t) return;

    var merged = PixelRect(l, t, r - l, b - t);
    // Join rectangles whose bounding box wastes little extra area. A join can
    // make another one worthwhile, so start over after each.
    var i = 0;
    while (i < _rects.length) {
      final candidate = _rects[i].union(merged);
      if (candidate.area * 4 <= (_rects[i].area + merged.area) * 5) {
        _rects.removeAt(i);
        merged = candidate;
        i = 0;
      } else {
        i++;
      }
    }
    _rects.add(merged);

    if (_rects.length > _maxRects) {
      final all = _rects.reduce((a, b) => a.union(b));
      _rects
        ..clear()
        ..add(all);
    }
  }

  void markAll(int w, int h) {
    _rects.clear();
    if (w > 0 && h > 0) _rects.add(PixelRect(0, 0, w, h));
  }

  /// Returns the changed rectangles and starts a new accumulation.
  List<PixelRect> take() {
    final out = List<PixelRect>.of(_rects);
    _rects.clear();
    return out;
  }
}
