import 'dart:io';
import 'dart:typed_data';

import 'rfb_protocol.dart';

/// Stateful RFB framebuffer rectangle decoder supporting:
/// Raw (0), CopyRect (1), RRE (2), Hextile (5), Zlib (6), ZRLE (16),
/// Cursor (-239), and DesktopSize (-223).
class RfbDecoder {
  RfbDecoder({
    required int width,
    required int height,
    required RfbPixelFormat pixelFormat,
  })  : _width = width,
        _height = height,
        _pixelFormat = pixelFormat,
        _framebuffer = Uint8List(width * height * 4);

  int _width;
  int _height;
  RfbPixelFormat _pixelFormat;
  Uint8List _framebuffer;

  /// Optional 256-entry RGB colour map for non-true-color servers.
  final Uint32List _colourMap = Uint32List(256);

  /// Persistent zlib streams per RFB spec (maintained across rectangles).
  RawZLibFilter? _zlibInflater;
  RawZLibFilter? _zrleInflater;

  int get width => _width;
  int get height => _height;
  RfbPixelFormat get pixelFormat => _pixelFormat;
  Uint8List get framebuffer => _framebuffer;

  void updatePixelFormat(RfbPixelFormat format) {
    _pixelFormat = format;
  }

  void setColourMapEntries(int firstColor, List<int> rgbEntries) {
    for (var i = 0; i < rgbEntries.length; i++) {
      final idx = firstColor + i;
      if (idx >= 0 && idx < _colourMap.length) {
        _colourMap[idx] = rgbEntries[i];
      }
    }
  }

  void resize(int newWidth, int newHeight) {
    if (newWidth <= 0 || newHeight <= 0) return;
    if (newWidth == _width && newHeight == _height) return;
    _width = newWidth;
    _height = newHeight;
    _framebuffer = Uint8List(newWidth * newHeight * 4);
  }

  void resetStreams() {
    _zlibInflater = null;
    _zrleInflater = null;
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
        return null;
      case RfbConstants.encCopyRect:
        await _decodeCopyRect(reader, x, y, rectW, rectH);
        return null;
      case RfbConstants.encRre:
        await _decodeRre(reader, x, y, rectW, rectH);
        return null;
      case RfbConstants.encHextile:
        await _decodeHextile(reader, x, y, rectW, rectH);
        return null;
      case RfbConstants.encZlib:
        await _decodeZlib(reader, x, y, rectW, rectH);
        return null;
      case RfbConstants.encZrle:
        await _decodeZrle(reader, x, y, rectW, rectH);
        return null;
      case RfbConstants.encDesktopSize:
        resize(rectW, rectH);
        return null;
      case RfbConstants.encCursor:
        return _decodeCursor(reader, x, y, rectW, rectH);
      default:
        throw RfbException('Máy chủ gửi chuẩn mã hóa không hỗ trợ: $encoding');
    }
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
    _blitRawPixels(data, 0, x, y, rectW, rectH);
  }

  void _blitRawPixels(
    Uint8List src,
    int srcOffset,
    int x,
    int y,
    int rectW,
    int rectH,
  ) {
    final bpp = _pixelFormat.bytesPerPixel;
    final fb = _framebuffer;
    final fbW = _width;
    final fbH = _height;

    if (_pixelFormat.isNativeRgba32) {
      for (var row = 0; row < rectH; row++) {
        final dy = y + row;
        if (dy < 0 || dy >= fbH) continue;
        final rowSrc = srcOffset + row * rectW * 4;
        var colStart = 0;
        var colEnd = rectW;
        if (x < 0) colStart = -x;
        if (x + colEnd > fbW) colEnd = fbW - x;
        if (colStart >= colEnd) continue;
        final dstStart = (dy * fbW + x + colStart) * 4;
        final sStart = rowSrc + colStart * 4;
        final copyLen = (colEnd - colStart) * 4;
        fb.setRange(dstStart, dstStart + copyLen, src, sStart);
        // Ensure opaque alpha
        for (var a = dstStart + 3; a < dstStart + copyLen; a += 4) {
          fb[a] = 255;
        }
      }
      return;
    }

    var pOff = srcOffset;
    for (var row = 0; row < rectH; row++) {
      final dy = y + row;
      if (dy < 0 || dy >= fbH) {
        pOff += rectW * bpp;
        continue;
      }
      for (var col = 0; col < rectW; col++) {
        final dx = x + col;
        if (dx >= 0 && dx < fbW) {
          final pixel = _pixelFormat.readRawPixel(src, pOff);
          _pixelFormat.unpackPixelToRgba(
            pixel,
            fb,
            (dy * fbW + dx) * 4,
            colourMap: _colourMap,
          );
        }
        pOff += bpp;
      }
    }
  }

  void _fillRect(int x, int y, int w, int h, int pixel) {
    final rgba = Uint8List(4);
    _pixelFormat.unpackPixelToRgba(pixel, rgba, 0, colourMap: _colourMap);
    _fillRectRgba(x, y, w, h, rgba[0], rgba[1], rgba[2]);
  }

  void _fillRectRgba(int x, int y, int w, int h, int r, int g, int b) {
    final fb = _framebuffer;
    final x0 = x < 0 ? 0 : x;
    final y0 = y < 0 ? 0 : y;
    final x1 = (x + w) > _width ? _width : (x + w);
    final y1 = (y + h) > _height ? _height : (y + h);
    for (var row = y0; row < y1; row++) {
      var off = (row * _width + x0) * 4;
      for (var col = x0; col < x1; col++) {
        fb[off] = r;
        fb[off + 1] = g;
        fb[off + 2] = b;
        fb[off + 3] = 255;
        off += 4;
      }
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

    final copy = Uint8List(rectW * rectH * 4);
    for (var row = 0; row < rectH; row++) {
      final sy = srcY + row;
      if (sy < 0 || sy >= _height) continue;
      for (var col = 0; col < rectW; col++) {
        final sx = srcX + col;
        if (sx < 0 || sx >= _width) continue;
        final srcOff = (sy * _width + sx) * 4;
        final cOff = (row * rectW + col) * 4;
        copy[cOff] = _framebuffer[srcOff];
        copy[cOff + 1] = _framebuffer[srcOff + 1];
        copy[cOff + 2] = _framebuffer[srcOff + 2];
        copy[cOff + 3] = 255;
      }
    }

    for (var row = 0; row < rectH; row++) {
      final dy = dstY + row;
      if (dy < 0 || dy >= _height) continue;
      for (var col = 0; col < rectW; col++) {
        final dx = dstX + col;
        if (dx < 0 || dx >= _width) continue;
        final dstOff = (dy * _width + dx) * 4;
        final cOff = (row * rectW + col) * 4;
        _framebuffer[dstOff] = copy[cOff];
        _framebuffer[dstOff + 1] = copy[cOff + 1];
        _framebuffer[dstOff + 2] = copy[cOff + 2];
        _framebuffer[dstOff + 3] = 255;
      }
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
    final bgPixel = _pixelFormat.readRawPixel(bgBytes, 0);
    _fillRect(x, y, rectW, rectH, bgPixel);

    final subData = await reader.readBytes(numSubrects * (bpp + 8));
    var off = 0;
    for (var i = 0; i < numSubrects; i++) {
      final px = _pixelFormat.readRawPixel(subData, off);
      off += bpp;
      final sx = (subData[off] << 8) | subData[off + 1];
      final sy = (subData[off + 2] << 8) | subData[off + 3];
      final sw = (subData[off + 4] << 8) | subData[off + 5];
      final sh = (subData[off + 6] << 8) | subData[off + 7];
      off += 8;
      _fillRect(x + sx, y + sy, sw, sh, px);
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
    var bgPixel = 0;
    var fgPixel = 0;

    for (var ty = y; ty < y + rectH; ty += 16) {
      final th = (y + rectH - ty) < 16 ? (y + rectH - ty) : 16;
      for (var tx = x; tx < x + rectW; tx += 16) {
        final tw = (x + rectW - tx) < 16 ? (x + rectW - tx) : 16;
        final subencoding = await reader.readUint8();

        if ((subencoding & 1) != 0) {
          // Raw tile
          final rawTile = await reader.readBytes(tw * th * bpp);
          _blitRawPixels(rawTile, 0, tx, ty, tw, th);
          continue;
        }

        if ((subencoding & 2) != 0) {
          final bgBytes = await reader.readBytes(bpp);
          bgPixel = _pixelFormat.readRawPixel(bgBytes, 0);
        }
        _fillRect(tx, ty, tw, th, bgPixel);

        if ((subencoding & 4) != 0) {
          final fgBytes = await reader.readBytes(bpp);
          fgPixel = _pixelFormat.readRawPixel(fgBytes, 0);
        }

        if ((subencoding & 8) != 0) {
          final count = await reader.readUint8();
          final subrectsColored = (subencoding & 16) != 0;
          final entrySize = (subrectsColored ? bpp : 0) + 2;
          final data = await reader.readBytes(count * entrySize);
          var off = 0;
          for (var i = 0; i < count; i++) {
            final color = subrectsColored
                ? _pixelFormat.readRawPixel(data, off)
                : fgPixel;
            if (subrectsColored) off += bpp;
            final xy = data[off++];
            final wh = data[off++];
            final sx = (xy >> 4) & 0x0f;
            final sy = xy & 0x0f;
            final sw = ((wh >> 4) & 0x0f) + 1;
            final sh = (wh & 0x0f) + 1;
            _fillRect(tx + sx, ty + sy, sw, sh, color);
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
    _blitRawPixels(raw, 0, x, y, rectW, rectH);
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
    var off = 0;

    for (var ty = y; ty < y + rectH; ty += 64) {
      final th = (y + rectH - ty) < 64 ? (y + rectH - ty) : 64;
      for (var tx = x; tx < x + rectW; tx += 64) {
        final tw = (x + rectW - tx) < 64 ? (x + rectW - tx) : 64;
        if (off >= data.length) return;

        final sub = data[off++];
        final isRle = (sub & 128) != 0;
        final paletteSize = sub & 127;

        if (!isRle && paletteSize == 0) {
          // Raw tile (CPIXELs)
          for (var row = 0; row < th; row++) {
            final dy = ty + row;
            for (var col = 0; col < tw; col++) {
              final pixel = _pixelFormat.readCPixel(data, off);
              off += cSize;
              final dx = tx + col;
              if (dx >= 0 && dx < _width && dy >= 0 && dy < _height) {
                _pixelFormat.unpackPixelToRgba(
                  pixel,
                  _framebuffer,
                  (dy * _width + dx) * 4,
                  colourMap: _colourMap,
                );
              }
            }
          }
        } else if (!isRle && paletteSize == 1) {
          // Solid tile
          final pixel = _pixelFormat.readCPixel(data, off);
          off += cSize;
          _fillRect(tx, ty, tw, th, pixel);
        } else if (!isRle && paletteSize >= 2 && paletteSize <= 16) {
          // Packed palette tile
          final palette = List<int>.generate(paletteSize, (_) {
            final px = _pixelFormat.readCPixel(data, off);
            off += cSize;
            return px;
          });
          final bitsPerIndex = paletteSize == 2
              ? 1
              : (paletteSize <= 4 ? 2 : 4);
          final mask = (1 << bitsPerIndex) - 1;
          for (var row = 0; row < th; row++) {
            final dy = ty + row;
            var curByte = 0;
            var bitsLeft = 0;
            for (var col = 0; col < tw; col++) {
              if (bitsLeft == 0) {
                curByte = data[off++];
                bitsLeft = 8;
              }
              bitsLeft -= bitsPerIndex;
              final idx = (curByte >> bitsLeft) & mask;
              final dx = tx + col;
              if (dx >= 0 &&
                  dx < _width &&
                  dy >= 0 &&
                  dy < _height &&
                  idx < palette.length) {
                _pixelFormat.unpackPixelToRgba(
                  palette[idx],
                  _framebuffer,
                  (dy * _width + dx) * 4,
                  colourMap: _colourMap,
                );
              }
            }
          }
        } else if (isRle && paletteSize == 0) {
          // Plain RLE
          final total = tw * th;
          var written = 0;
          while (written < total && off < data.length) {
            final pixel = _pixelFormat.readCPixel(data, off);
            off += cSize;
            var runLen = 1;
            int b;
            do {
              b = data[off++];
              runLen += b;
            } while (b == 255);
            for (var i = 0; i < runLen && written < total; i++) {
              final dx = tx + (written % tw);
              final dy = ty + (written ~/ tw);
              if (dx >= 0 && dx < _width && dy >= 0 && dy < _height) {
                _pixelFormat.unpackPixelToRgba(
                  pixel,
                  _framebuffer,
                  (dy * _width + dx) * 4,
                  colourMap: _colourMap,
                );
              }
              written++;
            }
          }
        } else if (isRle && paletteSize >= 2) {
          // Palette RLE
          final palette = List<int>.generate(paletteSize, (_) {
            final px = _pixelFormat.readCPixel(data, off);
            off += cSize;
            return px;
          });
          final total = tw * th;
          var written = 0;
          while (written < total && off < data.length) {
            final rawIdx = data[off++];
            final idx = rawIdx & 127;
            var runLen = 1;
            if ((rawIdx & 128) != 0) {
              int b;
              do {
                b = data[off++];
                runLen += b;
              } while (b == 255);
            }
            final pixel = idx < palette.length ? palette[idx] : 0;
            for (var i = 0; i < runLen && written < total; i++) {
              final dx = tx + (written % tw);
              final dy = ty + (written ~/ tw);
              if (dx >= 0 && dx < _width && dy >= 0 && dy < _height) {
                _pixelFormat.unpackPixelToRgba(
                  pixel,
                  _framebuffer,
                  (dy * _width + dx) * 4,
                  colourMap: _colourMap,
                );
              }
              written++;
            }
          }
        }
      }
    }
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

    final rgba = Uint8List(w * h * 4);
    for (var row = 0; row < h; row++) {
      for (var col = 0; col < w; col++) {
        final maskByte = maskData[row * maskStride + (col >> 3)];
        final visible = ((maskByte >> (7 - (col & 7))) & 1) != 0;
        final dstOff = (row * w + col) * 4;
        if (visible) {
          final px = _pixelFormat.readRawPixel(pixelData, (row * w + col) * bpp);
          _pixelFormat.unpackPixelToRgba(px, rgba, dstOff, colourMap: _colourMap);
        } else {
          rgba[dstOff + 3] = 0;
        }
      }
    }
    return RfbCursor(
      width: w,
      height: h,
      hotX: hotX,
      hotY: hotY,
      rgbaPixels: rgba,
    );
  }
}
