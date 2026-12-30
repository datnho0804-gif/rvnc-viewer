import 'dart:io';
import 'dart:typed_data';

import 'dirty_region.dart';
import 'rfb_protocol.dart';

/// Stateful RFB framebuffer rectangle decoder supporting:
/// Raw (0), CopyRect (1), RRE (2), Hextile (5), Zlib (6), ZRLE (16),
/// Cursor (-239), and DesktopSize (-223).
///
/// Pixels are converted to 32-bit words once per run or palette entry and then
/// written through a [Uint32List] view, which is several times faster than
/// storing four bytes per pixel.
class RfbDecoder {
  RfbDecoder({
    required int width,
    required int height,
    required RfbPixelFormat pixelFormat,
  })  : _width = width,
        _height = height,
        _pixelFormat = pixelFormat,
        _pixels = Uint32List(width * height) {
    _pixels.fillRange(0, _pixels.length, _opaqueBlack);
    _rebuildLut();
  }

  static const int _opaqueBlack = 0xff000000;

  int _width;
  int _height;
  RfbPixelFormat _pixelFormat;
  Uint32List _pixels;

  /// Wire pixel to RGBA word, for formats of 16 bits or fewer.
  Uint32List? _lut;

  /// Whether a wire pixel only needs its alpha byte set.
  bool _native = false;

  /// Optional 256-entry RGB colour map for non-true-color servers.
  final Uint32List _colourMap = Uint32List(256);

  /// Persistent zlib streams per RFB spec (maintained across rectangles).
  RawZLibFilter? _zlibInflater;
  RawZLibFilter? _zrleInflater;

  /// One ZRLE tile, decoded here first and then copied row by row.
  final Uint32List _tile = Uint32List(64 * 64);
  final Uint32List _palette = Uint32List(128);

  /// Parts of the framebuffer changed since the last [DirtyRegion.take].
  final DirtyRegion dirty = DirtyRegion();

  int get width => _width;
  int get height => _height;
  RfbPixelFormat get pixelFormat => _pixelFormat;
  Uint8List get framebuffer => _pixels.buffer.asUint8List();

  void updatePixelFormat(RfbPixelFormat format) {
    _pixelFormat = format;
    _rebuildLut();
  }

  void setColourMapEntries(int firstColor, List<int> rgbEntries) {
    for (var i = 0; i < rgbEntries.length; i++) {
      final idx = firstColor + i;
      if (idx >= 0 && idx < _colourMap.length) {
        _colourMap[idx] = rgbEntries[i];
      }
    }
    _rebuildLut();
  }

  void _rebuildLut() {
    _native = _pixelFormat.isNativeRgba32;
    final bits = _pixelFormat.bitsPerPixel;
    if (bits > 16) {
      _lut = null;
      return;
    }
    final lut = Uint32List(1 << bits);
    for (var i = 0; i < lut.length; i++) {
      lut[i] = _pixelFormat.toRgbaWord(i, _colourMap);
    }
    _lut = lut;
  }

  @pragma('vm:prefer-inline')
  int _toWord(int pixel) {
    if (_native) return _opaqueBlack | (pixel & 0xffffff);
    final lut = _lut;
    if (lut != null) return lut[pixel];
    return _pixelFormat.toRgbaWord(pixel, _colourMap);
  }

  void resize(int newWidth, int newHeight) {
    if (newWidth <= 0 || newHeight <= 0) return;
    if (newWidth == _width && newHeight == _height) return;
    _width = newWidth;
    _height = newHeight;
    _pixels = Uint32List(newWidth * newHeight);
    _pixels.fillRange(0, _pixels.length, _opaqueBlack);
    dirty.markAll(newWidth, newHeight);
  }

  /// Decodes a single rectangle from [reader] into the RGBA framebuffer.
  /// Returns a [RfbCursor] if the rectangle was a Cursor pseudo-encoding.
  Future<RfbCursor?> decodeRectangle(
    RfbByteReader reader, {
    required int x,
    required int y,
    required int rectW,
    required int rectH,
    required int encoding,
  }) async {
    switch (encoding) {
      case RfbConstants.encRaw:
        await _decodeRaw(reader, x, y, rectW, rectH);
      case RfbConstants.encCopyRect:
        await _decodeCopyRect(reader, x, y, rectW, rectH);
      case RfbConstants.encRre:
        await _decodeRre(reader, x, y, rectW, rectH);
      case RfbConstants.encHextile:
        await _decodeHextile(reader, x, y, rectW, rectH);
      case RfbConstants.encZlib:
        await _decodeZlib(reader, x, y, rectW, rectH);
      case RfbConstants.encZrle:
        await _decodeZrle(reader, x, y, rectW, rectH);
      case RfbConstants.encDesktopSize:
        resize(rectW, rectH);
        return null;
      case RfbConstants.encCursor:
        return _decodeCursor(reader, x, y, rectW, rectH);
      default:
        throw RfbException('Máy chủ gửi chuẩn mã hóa không hỗ trợ: $encoding');
    }
    dirty.add(PixelRect(x, y, rectW, rectH), _width, _height);
    return null;
  }

  Future<void> _decodeRaw(
    RfbByteReader reader,
    int x,
    int y,
    int rectW,
    int rectH,
  ) async {
    final bpp = _pixelFormat.bytesPerPixel;
    final data = await reader.readBytes(rectW * rectH * bpp);
    _blitRawPixels(data, x, y, rectW, rectH);
  }

  void _blitRawPixels(Uint8List src, int x, int y, int rectW, int rectH) {
    final bpp = _pixelFormat.bytesPerPixel;
    if (src.length < rectW * rectH * bpp) {
      throw const RfbException('Dữ liệu hình ảnh từ máy đích bị thiếu.');
    }
    final fb = _pixels;
    final colStart = x < 0 ? -x : 0;
    final colEnd = x + rectW > _width ? _width - x : rectW;
    if (colStart >= colEnd) return;

    // Whole words can be read directly when the wire format matches ours.
    final src32 = _native && src.offsetInBytes % 4 == 0
        ? src.buffer.asUint32List(src.offsetInBytes, rectW * rectH)
        : null;

    for (var row = 0; row < rectH; row++) {
      final dy = y + row;
      if (dy < 0 || dy >= _height) continue;
      var d = dy * _width + x + colStart;
      if (src32 != null) {
        var s = row * rectW + colStart;
        final end = row * rectW + colEnd;
        while (s < end) {
          fb[d++] = src32[s++] | _opaqueBlack;
        }
      } else {
        var s = (row * rectW + colStart) * bpp;
        for (var col = colStart; col < colEnd; col++) {
          fb[d++] = _toWord(_pixelFormat.readRawPixel(src, s));
          s += bpp;
        }
      }
    }
  }

  void _fillRect(int x, int y, int w, int h, int word) {
    final x0 = x < 0 ? 0 : x;
    final y0 = y < 0 ? 0 : y;
    final x1 = (x + w) > _width ? _width : (x + w);
    final y1 = (y + h) > _height ? _height : (y + h);
    if (x0 >= x1) return;
    for (var row = y0; row < y1; row++) {
      _pixels.fillRange(row * _width + x0, row * _width + x1, word);
    }
  }

  /// Copies a decoded [w]x[h] tile into the framebuffer, clipped to its edges.
  void _blitTile(int x, int y, int w, int h) {
    final cols = x + w > _width ? _width - x : w;
    if (cols <= 0) return;
    for (var row = 0; row < h; row++) {
      final dy = y + row;
      if (dy >= _height) return;
      final d = dy * _width + x;
      _pixels.setRange(d, d + cols, _tile, row * w);
    }
  }

  Future<void> _decodeCopyRect(
    RfbByteReader reader,
    int dstX,
    int dstY,
    int rectW,
    int rectH,
  ) async {
    final srcX = await reader.readUint16();
    final srcY = await reader.readUint16();

    var w = rectW;
    if (srcX + w > _width) w = _width - srcX;
    if (dstX + w > _width) w = _width - dstX;
    var h = rectH;
    if (srcY + h > _height) h = _height - srcY;
    if (dstY + h > _height) h = _height - dstY;
    if (w <= 0 || h <= 0) return;

    // Copy bottom-up when moving down so overlapping rows are read before they
    // are overwritten. setRange already handles overlap within a row.
    final down = dstY > srcY;
    for (var i = 0; i < h; i++) {
      final row = down ? h - 1 - i : i;
      final d = (dstY + row) * _width + dstX;
      _pixels.setRange(d, d + w, _pixels, (srcY + row) * _width + srcX);
    }
  }

  Future<void> _decodeRre(
    RfbByteReader reader,
    int x,
    int y,
    int rectW,
    int rectH,
  ) async {
    final bpp = _pixelFormat.bytesPerPixel;
    final numSubrects = await reader.readUint32();
    final bgBytes = await reader.readBytes(bpp);
    _fillRect(x, y, rectW, rectH, _toWord(_pixelFormat.readRawPixel(bgBytes, 0)));

    final subData = await reader.readBytes(numSubrects * (bpp + 8));
    var off = 0;
    for (var i = 0; i < numSubrects; i++) {
      final word = _toWord(_pixelFormat.readRawPixel(subData, off));
      off += bpp;
      final sx = (subData[off] << 8) | subData[off + 1];
      final sy = (subData[off + 2] << 8) | subData[off + 3];
      final sw = (subData[off + 4] << 8) | subData[off + 5];
      final sh = (subData[off + 6] << 8) | subData[off + 7];
      off += 8;
      _fillRect(x + sx, y + sy, sw, sh, word);
    }
  }

  Future<void> _decodeHextile(
    RfbByteReader reader,
    int x,
    int y,
    int rectW,
    int rectH,
  ) async {
    final bpp = _pixelFormat.bytesPerPixel;
    var background = _opaqueBlack;
    var foreground = _opaqueBlack;

    for (var ty = y; ty < y + rectH; ty += 16) {
      final th = (y + rectH - ty) < 16 ? (y + rectH - ty) : 16;
      for (var tx = x; tx < x + rectW; tx += 16) {
        final tw = (x + rectW - tx) < 16 ? (x + rectW - tx) : 16;
        final subencoding = await reader.readUint8();

        if ((subencoding & 1) != 0) {
          // Raw tile
          final rawTile = await reader.readBytes(tw * th * bpp);
          _blitRawPixels(rawTile, tx, ty, tw, th);
          continue;
        }

        if ((subencoding & 2) != 0) {
          final bgBytes = await reader.readBytes(bpp);
          background = _toWord(_pixelFormat.readRawPixel(bgBytes, 0));
        }
        _fillRect(tx, ty, tw, th, background);

        if ((subencoding & 4) != 0) {
          final fgBytes = await reader.readBytes(bpp);
          foreground = _toWord(_pixelFormat.readRawPixel(fgBytes, 0));
        }

        if ((subencoding & 8) != 0) {
          final count = await reader.readUint8();
          final subrectsColored = (subencoding & 16) != 0;
          final entrySize = (subrectsColored ? bpp : 0) + 2;
          final data = await reader.readBytes(count * entrySize);
          var off = 0;
          for (var i = 0; i < count; i++) {
            var word = foreground;
            if (subrectsColored) {
              word = _toWord(_pixelFormat.readRawPixel(data, off));
              off += bpp;
            }
            final xy = data[off++];
            final wh = data[off++];
            _fillRect(
              tx + (xy >> 4),
              ty + (xy & 0x0f),
              (wh >> 4) + 1,
              (wh & 0x0f) + 1,
              word,
            );
          }
        }
      }
    }
  }

  Uint8List _inflatePersistent(RawZLibFilter filter, Uint8List compressed) {
    filter.process(compressed, 0, compressed.length);
    final builder = BytesBuilder(copy: false);
    List<int>? chunk;
    while ((chunk = filter.processed(flush: false)) != null) {
      builder.add(chunk!);
    }
    return builder.takeBytes();
  }

  Future<void> _decodeZlib(
    RfbByteReader reader,
    int x,
    int y,
    int rectW,
    int rectH,
  ) async {
    final length = await reader.readUint32();
    final compressed = await reader.readBytes(length);
    _zlibInflater ??= RawZLibFilter.inflateFilter();
    final raw = _inflatePersistent(_zlibInflater!, compressed);
    _blitRawPixels(raw, x, y, rectW, rectH);
  }

  Future<void> _decodeZrle(
    RfbByteReader reader,
    int x,
    int y,
    int rectW,
    int rectH,
  ) async {
    final length = await reader.readUint32();
    final compressed = await reader.readBytes(length);
    _zrleInflater ??= RawZLibFilter.inflateFilter();
    final data = _inflatePersistent(_zrleInflater!, compressed);

    final cSize = _pixelFormat.cPixelSize;
    final tile = _tile;
    final palette = _palette;
    var off = 0;

    for (var ty = y; ty < y + rectH; ty += 64) {
      final th = (y + rectH - ty) < 64 ? (y + rectH - ty) : 64;
      for (var tx = x; tx < x + rectW; tx += 64) {
        final tw = (x + rectW - tx) < 64 ? (x + rectW - tx) : 64;
        final total = tw * th;
        final sub = data[off++];
        final isRle = (sub & 128) != 0;
        final paletteSize = sub & 127;

        if (!isRle && paletteSize == 1) {
          _fillRect(tx, ty, tw, th, _toWord(_pixelFormat.readCPixel(data, off)));
          off += cSize;
          continue;
        }

        for (var i = 0; i < paletteSize; i++) {
          palette[i] = _toWord(_pixelFormat.readCPixel(data, off));
          off += cSize;
        }

        if (!isRle && paletteSize == 0) {
          off = _readRawCPixels(data, off, total);
        } else if (!isRle) {
          // Packed palette: indices of 1, 2 or 4 bits, each row byte-aligned.
          final bits = paletteSize == 2 ? 1 : (paletteSize <= 4 ? 2 : 4);
          final mask = (1 << bits) - 1;
          var t = 0;
          for (var row = 0; row < th; row++) {
            var cur = 0;
            var left = 0;
            for (var col = 0; col < tw; col++) {
              if (left == 0) {
                cur = data[off++];
                left = 8;
              }
              left -= bits;
              tile[t++] = palette[(cur >> left) & mask];
            }
          }
        } else {
          // Run-length encoded, with or without a palette.
          var written = 0;
          while (written < total) {
            final int word;
            var hasRun = true;
            if (paletteSize == 0) {
              word = _toWord(_pixelFormat.readCPixel(data, off));
              off += cSize;
            } else {
              final idx = data[off++];
              word = palette[idx & 127];
              hasRun = (idx & 128) != 0;
            }
            var run = 1;
            if (hasRun) {
              int b;
              do {
                b = data[off++];
                run += b;
              } while (b == 255);
            }
            final end = written + run > total ? total : written + run;
            tile.fillRange(written, end, word);
            written = end;
          }
        }
        _blitTile(tx, ty, tw, th);
      }
    }
  }

  /// Reads [count] CPIXELs into the tile buffer and returns the new offset.
  int _readRawCPixels(Uint8List data, int off, int count) {
    final tile = _tile;
    if (_native) {
      for (var i = 0; i < count; i++) {
        tile[i] = _opaqueBlack |
            data[off] |
            (data[off + 1] << 8) |
            (data[off + 2] << 16);
        off += 3;
      }
      return off;
    }
    final cSize = _pixelFormat.cPixelSize;
    for (var i = 0; i < count; i++) {
      tile[i] = _toWord(_pixelFormat.readCPixel(data, off));
      off += cSize;
    }
    return off;
  }

  Future<RfbCursor> _decodeCursor(
    RfbByteReader reader,
    int hotX,
    int hotY,
    int w,
    int h,
  ) async {
    final bpp = _pixelFormat.bytesPerPixel;
    final pixelData = await reader.readBytes(w * h * bpp);
    final maskStride = (w + 7) ~/ 8;
    final maskData = await reader.readBytes(maskStride * h);

    // Hidden pixels stay fully transparent (premultiplied zero).
    final rgba = Uint32List(w * h);
    for (var row = 0; row < h; row++) {
      for (var col = 0; col < w; col++) {
        final maskByte = maskData[row * maskStride + (col >> 3)];
        if (((maskByte >> (7 - (col & 7))) & 1) == 0) continue;
        final i = row * w + col;
        rgba[i] = _toWord(_pixelFormat.readRawPixel(pixelData, i * bpp));
      }
    }
    return RfbCursor(
      width: w,
      height: h,
      hotX: hotX,
      hotY: hotY,
      rgbaPixels: rgba.buffer.asUint8List(),
    );
  }
}
