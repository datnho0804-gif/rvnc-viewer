import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

/// RFB 3.3 / 3.7 / 3.8 protocol constants (RFC 6143).
abstract final class RfbConstants {
  // Security types
  static const int secInvalid = 0;
  static const int secNone = 1;
  static const int secVncAuth = 2;

  // Client-to-server message types
  static const int msgSetPixelFormat = 0;
  static const int msgSetEncodings = 2;
  static const int msgFramebufferUpdateRequest = 3;
  static const int msgKeyEvent = 4;
  static const int msgPointerEvent = 5;
  static const int msgClientCutText = 6;
  static const int msgSetDesktopSize = 251;

  // Server-to-client message types
  static const int msgFramebufferUpdate = 0;
  static const int msgSetColourMapEntries = 1;
  static const int msgBell = 2;
  static const int msgServerCutText = 3;

  // Encodings
  static const int encRaw = 0;
  static const int encCopyRect = 1;
  static const int encRre = 2;
  static const int encHextile = 5;
  static const int encZlib = 6;
  static const int encZrle = 16;
  static const int encCursor = -239;

  /// Where the computer's own mouse pointer is: the first is sent by TightVNC,
  /// UltraVNC and LibVNCServer, the second (defined by VMware) by TigerVNC.
  static const int encPointerPos = -232;
  static const int encVmwareCursorPosition = 0x574d5666;
  static const int encDesktopSize = -223;
  static const int encExtendedDesktopSize = -308;

  // Pointer button masks
  static const int buttonLeft = 1 << 0;
  static const int buttonMiddle = 1 << 1;
  static const int buttonRight = 1 << 2;
  static const int buttonWheelUp = 1 << 3;
  static const int buttonWheelDown = 1 << 4;
}

/// X11 KeySyms used by RFB KeyEvent messages.
abstract final class RfbKeySyms {
  static const int backSpace = 0xff08;
  static const int tab = 0xff09;
  static const int returnKey = 0xff0d;
  static const int escape = 0xff1b;
  static const int insert = 0xff63;
  static const int delete = 0xffff;
  static const int home = 0xff50;
  static const int left = 0xff51;
  static const int up = 0xff52;
  static const int right = 0xff53;
  static const int down = 0xff54;
  static const int pageUp = 0xff55;
  static const int pageDown = 0xff56;
  static const int end = 0xff57;
  static const int printScreen = 0xff61;

  static const int f1 = 0xffbe;
  static const int f2 = 0xffbf;
  static const int f3 = 0xffc0;
  static const int f4 = 0xffc1;
  static const int f5 = 0xffc2;
  static const int f6 = 0xffc3;
  static const int f7 = 0xffc4;
  static const int f8 = 0xffc5;
  static const int f9 = 0xffc6;
  static const int f10 = 0xffc7;
  static const int f11 = 0xffc8;
  static const int f12 = 0xffc9;

  static const int shiftL = 0xffe1;
  static const int shiftR = 0xffe2;
  static const int controlL = 0xffe3;
  static const int controlR = 0xffe4;
  static const int capsLock = 0xffe5;
  static const int altL = 0xffe9;
  static const int altR = 0xffea;
  static const int superL = 0xffeb; // Windows / Command key
  static const int superR = 0xffec;

  /// Converts a Unicode code point to an X11 keysym (standard X11 Unicode range).
  static int fromUnicode(int codePoint) {
    if (codePoint == 0x0a || codePoint == 0x0d) return returnKey;
    if (codePoint == 0x09) return tab;
    if (codePoint == 0x08) return backSpace;
    if (codePoint >= 0x20 && codePoint <= 0x7e) return codePoint;
    if (codePoint >= 0xa0 && codePoint <= 0xff) return codePoint;
    return 0x01000000 | codePoint;
  }
}

/// RFB PixelFormat descriptor (16 bytes on the wire).
class RfbPixelFormat {
  const RfbPixelFormat({
    required this.bitsPerPixel,
    required this.depth,
    required this.bigEndian,
    required this.trueColor,
    required this.redMax,
    required this.greenMax,
    required this.blueMax,
    required this.redShift,
    required this.greenShift,
    required this.blueShift,
  });

  /// High quality: 32-bit RGBA8888 (little endian: byte0=R, byte1=G, byte2=B, byte3=A).
  static const RfbPixelFormat rgba32 = RfbPixelFormat(
    bitsPerPixel: 32,
    depth: 24,
    bigEndian: false,
    trueColor: true,
    redMax: 255,
    greenMax: 255,
    blueMax: 255,
    redShift: 0,
    greenShift: 8,
    blueShift: 16,
  );

  /// Medium quality: 16-bit RGB565 (cuts bandwidth ~50%).
  static const RfbPixelFormat rgb565 = RfbPixelFormat(
    bitsPerPixel: 16,
    depth: 16,
    bigEndian: false,
    trueColor: true,
    redMax: 31,
    greenMax: 63,
    blueMax: 31,
    redShift: 11,
    greenShift: 5,
    blueShift: 0,
  );

  /// Low bandwidth: 8-bit RGB332 true-color (cuts bandwidth ~75%).
  static const RfbPixelFormat rgb332 = RfbPixelFormat(
    bitsPerPixel: 8,
    depth: 8,
    bigEndian: false,
    trueColor: true,
    redMax: 7,
    greenMax: 7,
    blueMax: 3,
    redShift: 5,
    greenShift: 2,
    blueShift: 0,
  );

  final int bitsPerPixel;
  final int depth;
  final bool bigEndian;
  final bool trueColor;
  final int redMax;
  final int greenMax;
  final int blueMax;
  final int redShift;
  final int greenShift;
  final int blueShift;

  int get bytesPerPixel => bitsPerPixel ~/ 8;

  /// Whether ZRLE CPIXEL uses 3 bytes instead of 4 (RFC 6143 Section 7.7.6).
  bool get uses3ByteCPixel {
    if (!trueColor || bitsPerPixel != 32 || depth > 24) return false;
    final fitsLow = ((redMax << redShift) |
            (greenMax << greenShift) |
            (blueMax << blueShift)) <=
        0x00ffffff;
    final fitsHigh = (redShift >= 8 && greenShift >= 8 && blueShift >= 8);
    return fitsLow || fitsHigh;
  }

  int get cPixelSize => uses3ByteCPixel ? 3 : bytesPerPixel;

  /// Converts a wire pixel to opaque RGBA8888 packed the way a [Uint32List]
  /// view over an RGBA byte buffer stores it on little-endian hosts.
  int toRgbaWord(int pixel, Uint32List colourMap) {
    if (!trueColor) {
      final c = pixel < colourMap.length ? colourMap[pixel] : 0;
      return 0xff000000 |
          ((c >> 8) & 0xff) << 16 |
          ((c >> 16) & 0xff) << 8 |
          ((c >> 24) & 0xff);
    }
    final r = _to8Bit((pixel >> redShift) & redMax, redMax);
    final g = _to8Bit((pixel >> greenShift) & greenMax, greenMax);
    final b = _to8Bit((pixel >> blueShift) & blueMax, blueMax);
    return 0xff000000 | (b << 16) | (g << 8) | r;
  }

  static int _to8Bit(int value, int max) =>
      max == 255 ? value : (max > 0 ? (value * 255) ~/ max : 0);

  bool get isNativeRgba32 =>
      trueColor &&
      bitsPerPixel == 32 &&
      !bigEndian &&
      redMax == 255 &&
      greenMax == 255 &&
      blueMax == 255 &&
      redShift == 0 &&
      greenShift == 8 &&
      blueShift == 16;

  Uint8List toBytes() {
    final bd = ByteData(16);
    bd.setUint8(0, bitsPerPixel);
    bd.setUint8(1, depth);
    bd.setUint8(2, bigEndian ? 1 : 0);
    bd.setUint8(3, trueColor ? 1 : 0);
    bd.setUint16(4, redMax, Endian.big);
    bd.setUint16(6, greenMax, Endian.big);
    bd.setUint16(8, blueMax, Endian.big);
    bd.setUint8(10, redShift);
    bd.setUint8(11, greenShift);
    bd.setUint8(12, blueShift);
    // bytes 13..15 are padding zeros
    return bd.buffer.asUint8List();
  }

  factory RfbPixelFormat.fromBytes(Uint8List bytes, [int offset = 0]) {
    final bd = ByteData.sublistView(bytes, offset, offset + 16);
    return RfbPixelFormat(
      bitsPerPixel: bd.getUint8(0),
      depth: bd.getUint8(1),
      bigEndian: bd.getUint8(2) != 0,
      trueColor: bd.getUint8(3) != 0,
      redMax: bd.getUint16(4, Endian.big),
      greenMax: bd.getUint16(6, Endian.big),
      blueMax: bd.getUint16(8, Endian.big),
      redShift: bd.getUint8(10),
      greenShift: bd.getUint8(11),
      blueShift: bd.getUint8(12),
    );
  }

  /// Reads one raw pixel value from [data] at [offset].
  int readRawPixel(Uint8List data, int offset) {
    switch (bytesPerPixel) {
      case 1:
        return data[offset];
      case 2:
        return bigEndian
            ? (data[offset] << 8) | data[offset + 1]
            : data[offset] | (data[offset + 1] << 8);
      case 4:
        return bigEndian
            ? (data[offset] << 24) |
                (data[offset + 1] << 16) |
                (data[offset + 2] << 8) |
                data[offset + 3]
            : data[offset] |
                (data[offset + 1] << 8) |
                (data[offset + 2] << 16) |
                (data[offset + 3] << 24);
      default:
        return 0;
    }
  }

  /// Reads one ZRLE CPIXEL from [data] at [offset].
  int readCPixel(Uint8List data, int offset) {
    if (!uses3ByteCPixel) {
      return readRawPixel(data, offset);
    }
    final highShifted = redShift >= 8 && greenShift >= 8 && blueShift >= 8;
    if (bigEndian) {
      final val =
          (data[offset] << 16) | (data[offset + 1] << 8) | data[offset + 2];
      return highShifted ? (val << 8) : val;
    } else {
      final val =
          data[offset] | (data[offset + 1] << 8) | (data[offset + 2] << 16);
      return highShifted ? (val << 8) : val;
    }
  }

  /// Unpacks a raw pixel integer into RGBA8888 bytes written to [dst] at [dstOffset].
  void unpackPixelToRgba(
    int pixel,
    Uint8List dst,
    int dstOffset, {
    Uint32List? colourMap,
  }) {
    if (!trueColor && colourMap != null && pixel >= 0 && pixel < colourMap.length) {
      final rgba = colourMap[pixel];
      dst[dstOffset] = (rgba >> 24) & 0xff;
      dst[dstOffset + 1] = (rgba >> 16) & 0xff;
      dst[dstOffset + 2] = (rgba >> 8) & 0xff;
      dst[dstOffset + 3] = 255;
      return;
    }
    final rRaw = (pixel >> redShift) & redMax;
    final gRaw = (pixel >> greenShift) & greenMax;
    final bRaw = (pixel >> blueShift) & blueMax;

    dst[dstOffset] = redMax == 255 ? rRaw : (redMax > 0 ? (rRaw * 255) ~/ redMax : 0);
    dst[dstOffset + 1] =
        greenMax == 255 ? gRaw : (greenMax > 0 ? (gRaw * 255) ~/ greenMax : 0);
    dst[dstOffset + 2] =
        blueMax == 255 ? bRaw : (blueMax > 0 ? (bRaw * 255) ~/ blueMax : 0);
    dst[dstOffset + 3] = 255;
  }

  /// Packs 8-bit R, G, B channels into a pixel in this pixel format (used by DemoVncServer).
  void writeRgbaPixel(Uint8List dst, int dstOffset, int r, int g, int b) {
    final rVal = redMax == 255 ? r : (r * redMax) ~/ 255;
    final gVal = greenMax == 255 ? g : (g * greenMax) ~/ 255;
    final bVal = blueMax == 255 ? b : (b * blueMax) ~/ 255;
    final pixel =
        (rVal << redShift) | (gVal << greenShift) | (bVal << blueShift);

    switch (bytesPerPixel) {
      case 1:
        dst[dstOffset] = pixel & 0xff;
      case 2:
        if (bigEndian) {
          dst[dstOffset] = (pixel >> 8) & 0xff;
          dst[dstOffset + 1] = pixel & 0xff;
        } else {
          dst[dstOffset] = pixel & 0xff;
          dst[dstOffset + 1] = (pixel >> 8) & 0xff;
        }
      case 4:
        if (bigEndian) {
          dst[dstOffset] = (pixel >> 24) & 0xff;
          dst[dstOffset + 1] = (pixel >> 16) & 0xff;
          dst[dstOffset + 2] = (pixel >> 8) & 0xff;
          dst[dstOffset + 3] = pixel & 0xff;
        } else {
          dst[dstOffset] = pixel & 0xff;
          dst[dstOffset + 1] = (pixel >> 8) & 0xff;
          dst[dstOffset + 2] = (pixel >> 16) & 0xff;
          dst[dstOffset + 3] = (pixel >> 24) & 0xff;
        }
    }
  }
}

/// The mouse pointer was moved on the computer itself.
class RfbPointerPosition {
  const RfbPointerPosition(this.x, this.y);

  final int x;
  final int y;
}

/// Cursor bitmap received via RFB Cursor pseudo-encoding (-239).
class RfbCursor {
  const RfbCursor({
    required this.width,
    required this.height,
    required this.hotX,
    required this.hotY,
    required this.rgbaPixels,
  });

  final int width;
  final int height;
  final int hotX;
  final int hotY;
  final Uint8List rgbaPixels;
}

/// What went wrong, so the UI can offer the right next step.
enum RfbErrorKind {
  /// Anything without a more specific kind.
  other,

  /// The machine could not be reached, or the link dropped.
  network,

  /// The server refused the password.
  wrongPassword,

  /// The server is temporarily refusing us after too many attempts.
  lockedOut,

  /// The server only offers security types this app does not implement.
  unsupportedSecurity,

  /// The user backed out, for example by dismissing the password prompt.
  cancelled,
}

/// Exception thrown when an RFB stream ends or encounters a protocol error.
class RfbException implements Exception {
  const RfbException(this.message, {this.kind = RfbErrorKind.other});
  final String message;
  final RfbErrorKind kind;

  @override
  String toString() => message;
}

/// Pull-based async byte reader over a push-based `Stream<Uint8List>`.
class RfbByteReader {
  RfbByteReader(Stream<Uint8List> source) {
    _sub = source.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
  }

  late final StreamSubscription<Uint8List> _sub;
  final Queue<Uint8List> _chunks = Queue<Uint8List>();
  int _headOffset = 0;
  int _available = 0;
  int _totalBytesRead = 0;
  bool _closed = false;
  Object? _streamError;

  Completer<void>? _waiter;
  int _wantedBytes = 0;
  final Stopwatch _waitClock = Stopwatch();

  int get totalBytesRead => _totalBytesRead;

  /// Total time spent blocked on the network, in microseconds.
  int get waitedMicros => _waitClock.elapsedMicroseconds;
  bool get isClosed => _closed;

  void _onData(Uint8List chunk) {
    if (chunk.isEmpty) return;
    _chunks.addLast(chunk);
    _available += chunk.length;
    if (_waiter != null && _available >= _wantedBytes) {
      final w = _waiter!;
      _waiter = null;
      _wantedBytes = 0;
      if (!w.isCompleted) w.complete();
    }
  }

  void _onError(Object error, StackTrace stackTrace) {
    _streamError = error;
    _closed = true;
    final w = _waiter;
    _waiter = null;
    if (w != null && !w.isCompleted) {
      w.completeError(_streamFailure());
    }
  }

  void _onDone() {
    _closed = true;
    final w = _waiter;
    _waiter = null;
    if (w != null && !w.isCompleted) {
      w.completeError(_streamFailure());
    }
  }

  RfbException _streamFailure() {
    final error = _streamError;
    if (error is RfbException) return error;
    return RfbException(
      error == null
          ? 'Máy đích đã đóng kết nối.'
          : 'Đường truyền bị ngắt giữa chừng.',
      kind: RfbErrorKind.network,
    );
  }

  Future<void> _ensureAvailable(int count) async {
    if (_available >= count) return;
    if (_closed) throw _streamFailure();
    _wantedBytes = count;
    _waiter = Completer<void>();
    _waitClock.start();
    try {
      await _waiter!.future;
    } finally {
      _waitClock.stop();
    }
  }

  Future<Uint8List> readBytes(int count) async {
    if (count == 0) return Uint8List(0);
    await _ensureAvailable(count);

    final out = Uint8List(count);
    var written = 0;
    while (written < count) {
      final head = _chunks.first;
      final remainingInHead = head.length - _headOffset;
      final toCopy =
          (count - written) < remainingInHead ? (count - written) : remainingInHead;
      out.setRange(written, written + toCopy, head, _headOffset);
      written += toCopy;
      _headOffset += toCopy;
      _available -= toCopy;
      if (_headOffset >= head.length) {
        _chunks.removeFirst();
        _headOffset = 0;
      }
    }
    _totalBytesRead += count;
    return out;
  }

  Future<int> readUint8() async {
    final b = await readBytes(1);
    return b[0];
  }

  Future<int> readUint16() async {
    final b = await readBytes(2);
    return (b[0] << 8) | b[1];
  }

  Future<int> readUint32() async {
    final b = await readBytes(4);
    return (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
  }

  Future<int> readInt32() async {
    final b = await readBytes(4);
    return ByteData.sublistView(b).getInt32(0, Endian.big);
  }

  Future<String> readLatin1String(int length) async {
    final b = await readBytes(length);
    return latin1.decode(b, allowInvalid: true);
  }

  Future<String> readUtf8OrLatin1String(int length) async {
    final b = await readBytes(length);
    try {
      return utf8.decode(b);
    } catch (_) {
      return latin1.decode(b, allowInvalid: true);
    }
  }

  Future<void> dispose() async {
    _closed = true;
    final w = _waiter;
    _waiter = null;
    if (w != null && !w.isCompleted) {
      w.completeError(const RfbException('Đã ngắt kết nối.'));
    }
    await _sub.cancel();
  }
}
