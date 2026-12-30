import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'des_auth.dart';
import 'rfb_protocol.dart';

/// Real in-app loopback RFB 3.8 VNC Server for instant offline testing & demo.
///
/// Listens on `127.0.0.1:<ephemeralPort>` so [RfbClient] exercises the genuine
/// TCP socket, RFB 3.8 handshake, DES VNC Authentication, Zlib/Raw encodings,
/// SetPixelFormat quality switching, DesktopSize resize, Bell, 2-way Clipboard,
/// mouse dragging, right-click context menu, keyboard typing, and Ctrl+Alt+Del.
class DemoVncServer {
  DemoVncServer({
    this.password = 'demo',
    this.desktopName = 'HP Viewer Demo Workstation (Ubuntu X600)',
  });

  final String password;
  final String desktopName;

  ServerSocket? _serverSocket;
  int get port => _serverSocket?.port ?? 0;
  bool get isRunning => _serverSocket != null;

  final List<_DemoClientSession> _sessions = <_DemoClientSession>[];

  Future<int> start() async {
    if (_serverSocket != null) return _serverSocket!.port;
    _serverSocket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _serverSocket!.listen((Socket socket) {
      socket.setOption(SocketOption.tcpNoDelay, true);
      final session = _DemoClientSession(
        socket: socket,
        password: password,
        desktopName: desktopName,
        onClosed: (s) => _sessions.remove(s),
      );
      _sessions.add(session);
      unawaited(session.run());
    });
    return _serverSocket!.port;
  }

  Future<void> stop() async {
    for (final s in List<_DemoClientSession>.from(_sessions)) {
      await s.close();
    }
    _sessions.clear();
    await _serverSocket?.close();
    _serverSocket = null;
  }
}

class _DemoWindow {
  _DemoWindow({
    required this.id,
    required this.title,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.accentR,
    required this.accentG,
    required this.accentB,
  });

  final String id;
  final String title;
  int x;
  int y;
  int w;
  int h;
  final int accentR;
  final int accentG;
  final int accentB;
}

class _DemoButton {
  const _DemoButton({
    required this.id,
    required this.label,
    required this.rx,
    required this.ry,
    required this.rw,
    required this.rh,
    required this.r,
    required this.g,
    required this.b,
  });

  final String id;
  final String label;
  final int rx;
  final int ry;
  final int rw;
  final int rh;
  final int r;
  final int g;
  final int b;
}

class _DemoClientSession {
  _DemoClientSession({
    required this.socket,
    required this.password,
    required this.desktopName,
    required this.onClosed,
  }) : _reader = RfbByteReader(socket);

  final Socket socket;
  final String password;
  final String desktopName;
  final void Function(_DemoClientSession) onClosed;
  final RfbByteReader _reader;

  bool _closed = false;
  int _width = 960;
  int _height = 540;
  RfbPixelFormat _pixelFormat = RfbPixelFormat.rgba32;
  bool _supportsZlib = false;
  bool _supportsDesktopSize = false;
  RawZLibFilter? _zlibDeflater;

  late Uint8List _canvasRgba = Uint8List(_width * _height * 4);
  bool _dirty = true;
  bool _pendingResize = false;
  bool _clientWaitingForUpdate = false;
  Timer? _tickTimer;

  // Interactive desktop state
  int _themeIndex = 0;
  int _mouseX = 480;
  int _mouseY = 270;
  int _lastButtonMask = 0;
  int _clickCount = 0;
  String _statusBanner = 'San sang! Cham cua so, go phim hoac bam nut ben phai.';

  bool _ctrlDown = false;
  bool _altDown = false;
  bool _showSecurityScreen = false;
  bool _showContextMenu = false;
  int _contextMenuX = 0;
  int _contextMenuY = 0;

  // Draggable windows
  late final _DemoWindow _notepadWin = _DemoWindow(
    id: 'notepad',
    title: 'Ghi chu tu xa (Notepad)',
    x: 42,
    y: 44,
    w: 440,
    h: 350,
    accentR: 28,
    accentG: 138,
    accentB: 248,
  );

  late final _DemoWindow _controlWin = _DemoWindow(
    id: 'control',
    title: 'Bang dieu khien Demo',
    x: 516,
    y: 54,
    w: 396,
    h: 360,
    accentR: 16,
    accentG: 163,
    accentB: 127,
  );

  late final List<_DemoWindow> _windows = <_DemoWindow>[
    _notepadWin,
    _controlWin,
  ];

  String _focusedWindowId = 'notepad';
  _DemoWindow? _draggingWindow;
  int _dragOffsetX = 0;
  int _dragOffsetY = 0;

  final List<String> _notepadLines = <String>[
    'Chao mung den voi HP Viewer!',
    'Day la may chu VNC/RFB 3.8 that.',
    '',
    '- Thu mo ban phim dien thoai va go!',
    '- Thu gui Clipboard tu dien thoai!',
    '- Thu keo thanh tieu de cua so!',
    '- Thu nhan Ctrl+Alt+Del tren thanh phim!',
    '',
    '> ',
  ];

  static const List<_DemoButton> _controlButtons = <_DemoButton>[
    _DemoButton(
      id: 'clipboard',
      label: 'Gui Clipboard ve dien thoai',
      rx: 20,
      ry: 58,
      rw: 356,
      rh: 44,
      r: 28,
      g: 138,
      b: 248,
    ),
    _DemoButton(
      id: 'bell',
      label: 'Gui tin hieu chuong (RFB Bell)',
      rx: 20,
      ry: 114,
      rw: 356,
      rh: 44,
      r: 124,
      g: 77,
      b: 255,
    ),
    _DemoButton(
      id: 'wallpaper',
      label: 'Doi mau hinh nen Desktop',
      rx: 20,
      ry: 170,
      rw: 356,
      rh: 44,
      r: 16,
      g: 163,
      b: 127,
    ),
    _DemoButton(
      id: 'resize',
      label: 'Doi do phan giai (960 / 1280)',
      rx: 20,
      ry: 226,
      rw: 356,
      rh: 44,
      r: 234,
      g: 134,
      b: 25,
    ),
    _DemoButton(
      id: 'clear_note',
      label: 'Xoa noi dung Ghi chu',
      rx: 20,
      ry: 282,
      rw: 356,
      rh: 44,
      r: 220,
      g: 68,
      b: 70,
    ),
  ];

  Future<void> run() async {
    try {
      // 1. Send RFB 3.8 version
      socket.add(latin1.encode('RFB 003.008\n'));
      await socket.flush();
      await _reader.readLatin1String(12);

      // 2. Security negotiation (enforce VNC Auth if password is set)
      if (password.isNotEmpty) {
        socket.add(<int>[1, RfbConstants.secVncAuth]);
        await socket.flush();
        final chosen = await _reader.readUint8();
        if (chosen != RfbConstants.secVncAuth) {
          _sendSecurityFailure('Unsupported security type');
          await close();
          return;
        }
        final rng = Random.secure();
        final challenge =
            Uint8List.fromList(List<int>.generate(16, (_) => rng.nextInt(256)));
        socket.add(challenge);
        await socket.flush();

        final clientResp = await _reader.readBytes(16);
        final expected = VncDesAuth.encryptVncChallenge(challenge, password);
        var match = true;
        for (var i = 0; i < 16; i++) {
          if (clientResp[i] != expected[i]) {
            match = false;
            break;
          }
        }
        if (!match) {
          _sendSecurityFailure('Sai mat khau Demo VNC (mac dinh: demo)');
          await close();
          return;
        }
        socket.add(<int>[0, 0, 0, 0]);
      } else {
        socket.add(<int>[1, RfbConstants.secNone]);
        await socket.flush();
        await _reader.readUint8();
        socket.add(<int>[0, 0, 0, 0]);
      }
      await socket.flush();

      // 3. ClientInit
      await _reader.readUint8();

      // 4. ServerInit
      final nameBytes = utf8.encode(desktopName);
      final initMsg = Uint8List(24 + nameBytes.length);
      final bd = ByteData.sublistView(initMsg);
      bd.setUint16(0, _width, Endian.big);
      bd.setUint16(2, _height, Endian.big);
      initMsg.setRange(4, 20, _pixelFormat.toBytes());
      bd.setUint32(20, nameBytes.length, Endian.big);
      initMsg.setRange(24, 24 + nameBytes.length, nameBytes);
      socket.add(initMsg);
      await socket.flush();

      // Periodic 1s clock refresh + smooth dirty flush timer (20 fps max)
      var ticks = 0;
      _tickTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (_closed) return;
        ticks++;
        if (ticks % 20 == 0) {
          _dirty = true;
        }
        if (_clientWaitingForUpdate && (_dirty || _pendingResize)) {
          _sendFramebufferUpdate();
        }
      });

      // 5. Client message loop
      while (!_closed) {
        final msgType = await _reader.readUint8();
        switch (msgType) {
          case RfbConstants.msgSetPixelFormat:
            await _reader.readBytes(3);
            final pfBytes = await _reader.readBytes(16);
            _pixelFormat = RfbPixelFormat.fromBytes(pfBytes);
            _dirty = true;

          case RfbConstants.msgSetEncodings:
            await _reader.readUint8();
            final count = await _reader.readUint16();
            _supportsZlib = false;
            _supportsDesktopSize = false;
            for (var i = 0; i < count; i++) {
              final enc = await _reader.readInt32();
              if (enc == RfbConstants.encZlib) _supportsZlib = true;
              if (enc == RfbConstants.encDesktopSize) {
                _supportsDesktopSize = true;
              }
            }

          case RfbConstants.msgFramebufferUpdateRequest:
            final incremental = (await _reader.readUint8()) != 0;
            await _reader.readBytes(8); // x, y, w, h
            _clientWaitingForUpdate = true;
            if (!incremental || _dirty || _pendingResize) {
              _dirty = true;
              _sendFramebufferUpdate();
            }

          case RfbConstants.msgKeyEvent:
            final down = (await _reader.readUint8()) != 0;
            await _reader.readBytes(2);
            final keySym = await _reader.readUint32();
            _handleKeyEvent(keySym, down);

          case RfbConstants.msgPointerEvent:
            final buttonMask = await _reader.readUint8();
            final x = await _reader.readUint16();
            final y = await _reader.readUint16();
            _handlePointerEvent(x, y, buttonMask);

          case RfbConstants.msgClientCutText:
            await _reader.readBytes(3);
            final len = await _reader.readUint32();
            final text = await _reader.readUtf8OrLatin1String(len);
            _handleClientClipboard(text);
        }
      }
    } catch (_) {
      await close();
    }
  }

  void _sendSecurityFailure(String reason) {
    final bytes = utf8.encode(reason);
    final msg = Uint8List(8 + bytes.length);
    final bd = ByteData.sublistView(msg);
    bd.setUint32(0, 1, Endian.big);
    bd.setUint32(4, bytes.length, Endian.big);
    msg.setRange(8, 8 + bytes.length, bytes);
    socket.add(msg);
  }

  void _sendServerClipboard(String text) {
    if (_closed) return;
    final bytes = utf8.encode(text);
    final msg = Uint8List(8 + bytes.length);
    final bd = ByteData.sublistView(msg);
    bd.setUint8(0, RfbConstants.msgServerCutText);
    bd.setUint32(4, bytes.length, Endian.big);
    msg.setRange(8, 8 + bytes.length, bytes);
    socket.add(msg);
  }

  void _sendBell() {
    if (_closed) return;
    socket.add(<int>[RfbConstants.msgBell]);
  }

  void _handleClientClipboard(String text) {
    final clean = text.replaceAll('\r', '');
    if (clean.isEmpty) return;
    final lines = clean.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) _notepadLines.add('');
      _notepadLines[_notepadLines.length - 1] += lines[i];
    }
    _trimNotepad();
    _statusBanner = 'Da nhan Clipboard (${clean.length} ky tu) va dan vao Ghi chu!';
    _dirty = true;
  }

  void _handleKeyEvent(int keySym, bool down) {
    if (keySym == RfbKeySyms.controlL || keySym == RfbKeySyms.controlR) {
      _ctrlDown = down;
      return;
    }
    if (keySym == RfbKeySyms.altL || keySym == RfbKeySyms.altR) {
      _altDown = down;
      return;
    }
    if (!down) return;

    // Ctrl+Alt+Del triggers Security Lock Overlay
    if (_ctrlDown && _altDown && keySym == RfbKeySyms.delete) {
      _showSecurityScreen = !_showSecurityScreen;
      _statusBanner = _showSecurityScreen
          ? 'Da nhan to hop Ctrl+Alt+Del!'
          : 'Da thoat man hinh bao mat.';
      _dirty = true;
      return;
    }

    if (keySym == RfbKeySyms.escape) {
      _showSecurityScreen = false;
      _showContextMenu = false;
      _dirty = true;
      return;
    }

    if (_showSecurityScreen) return;

    if (keySym == RfbKeySyms.backSpace) {
      if (_notepadLines.isNotEmpty) {
        final last = _notepadLines.last;
        if (last.isNotEmpty) {
          _notepadLines[_notepadLines.length - 1] =
              last.substring(0, last.length - 1);
        } else if (_notepadLines.length > 1) {
          _notepadLines.removeLast();
        }
      }
      _dirty = true;
      return;
    }

    if (keySym == RfbKeySyms.returnKey) {
      _notepadLines.add('> ');
      _trimNotepad();
      _dirty = true;
      return;
    }

    if (keySym == RfbKeySyms.tab) {
      _notepadLines[_notepadLines.length - 1] += '  ';
      _dirty = true;
      return;
    }

    // Printable ASCII or X11 Unicode keysym
    int? codePoint;
    if (keySym >= 0x20 && keySym <= 0x7e) {
      codePoint = keySym;
    } else if ((keySym & 0xff000000) == 0x01000000) {
      codePoint = keySym & 0x00ffffff;
    }
    if (codePoint != null) {
      final ch = _toAsciiSafe(String.fromCharCode(codePoint));
      if (_notepadLines.isEmpty) _notepadLines.add('');
      _notepadLines[_notepadLines.length - 1] += ch;
      if (_notepadLines.last.length > 44) {
        _notepadLines.add('');
      }
      _trimNotepad();
      _dirty = true;
    }
  }

  void _trimNotepad() {
    while (_notepadLines.length > 13) {
      _notepadLines.removeAt(0);
    }
  }

  void _handlePointerEvent(int x, int y, int buttonMask) {
    _mouseX = x.clamp(0, _width - 1);
    _mouseY = y.clamp(0, _height - 1);

    final leftDown = (buttonMask & RfbConstants.buttonLeft) != 0;
    final wasLeftDown = (_lastButtonMask & RfbConstants.buttonLeft) != 0;
    final rightDown = (buttonMask & RfbConstants.buttonRight) != 0;
    final wasRightDown = (_lastButtonMask & RfbConstants.buttonRight) != 0;

    // Right click opens desktop context menu
    if (rightDown && !wasRightDown && !_showSecurityScreen) {
      _showContextMenu = true;
      _contextMenuX = _mouseX.clamp(8, _width - 190);
      _contextMenuY = _mouseY.clamp(8, _height - 130);
      _statusBanner = 'Da mo menu chuot phai tai ($_mouseX, $_mouseY)';
      _dirty = true;
    }

    // Left click press
    if (leftDown && !wasLeftDown) {
      _clickCount++;
      if (_showSecurityScreen) {
        _showSecurityScreen = false;
        _statusBanner = 'Da mo khoa man hinh Demo.';
        _dirty = true;
      } else if (_showContextMenu) {
        // Check context menu items
        if (_mouseX >= _contextMenuX &&
            _mouseX <= _contextMenuX + 180 &&
            _mouseY >= _contextMenuY &&
            _mouseY <= _contextMenuY + 96) {
          final itemIdx = (_mouseY - _contextMenuY) ~/ 32;
          if (itemIdx == 0) {
            _themeIndex = (_themeIndex + 1) % 3;
            _statusBanner = 'Da doi hinh nen tu menu chuot phai.';
          } else if (itemIdx == 1) {
            _sendServerClipboard('Clipboard tu menu chuot phai Demo HP Viewer');
            _statusBanner = 'Da gui Clipboard tu menu chuot phai.';
          } else {
            _notepadLines.add('[Click phai #$_clickCount]');
            _trimNotepad();
          }
        }
        _showContextMenu = false;
        _dirty = true;
      } else {
        _handleWindowLeftPress(_mouseX, _mouseY);
      }
    }

    // Dragging a window titlebar
    if (leftDown && _draggingWindow != null) {
      _draggingWindow!.x =
          (_mouseX - _dragOffsetX).clamp(0, max(0, _width - _draggingWindow!.w));
      _draggingWindow!.y = (_mouseY - _dragOffsetY)
          .clamp(0, max(0, _height - 46 - _draggingWindow!.h));
      _dirty = true;
    } else if (!leftDown && _draggingWindow != null) {
      _draggingWindow = null;
    }

    _lastButtonMask = buttonMask;
    _dirty = true;
  }

  void _handleWindowLeftPress(int x, int y) {
    // Check windows in reverse z-order (frontmost first)
    for (var i = _windows.length - 1; i >= 0; i--) {
      final w = _windows[i];
      if (x >= w.x && x <= w.x + w.w && y >= w.y && y <= w.y + w.h) {
        // Bring to front
        _windows.removeAt(i);
        _windows.add(w);
        _focusedWindowId = w.id;

        // Title bar drag (top 36px)
        if (y <= w.y + 36) {
          _draggingWindow = w;
          _dragOffsetX = x - w.x;
          _dragOffsetY = y - w.y;
          _statusBanner = 'Dang keo cua so "${w.title}"';
          return;
        }

        // Control panel buttons
        if (w.id == 'control') {
          final lx = x - w.x;
          final ly = y - w.y;
          for (final btn in _controlButtons) {
            if (lx >= btn.rx &&
                lx <= btn.rx + btn.rw &&
                ly >= btn.ry &&
                ly <= btn.ry + btn.rh) {
              _triggerControlButton(btn.id);
              return;
            }
          }
        }
        return;
      }
    }
  }

  void _triggerControlButton(String id) {
    switch (id) {
      case 'clipboard':
        final now = DateTime.now();
        final ts =
            '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
        _sendServerClipboard('Xin chào từ máy tính Demo HP Viewer lúc $ts!');
        _statusBanner = 'Da gui Clipboard ve dien thoai luc $ts!';
      case 'bell':
        _sendBell();
        _statusBanner = 'Da phat tin hieu chuong (RFB Bell)!';
      case 'wallpaper':
        _themeIndex = (_themeIndex + 1) % 3;
        _statusBanner = 'Da doi giao dien hinh nen #${_themeIndex + 1}.';
      case 'resize':
        if (_supportsDesktopSize) {
          if (_width == 960) {
            _width = 1280;
            _height = 720;
          } else {
            _width = 960;
            _height = 540;
          }
          _canvasRgba = Uint8List(_width * _height * 4);
          _notepadWin.x = _notepadWin.x.clamp(12, max(12, _width - _notepadWin.w));
          _controlWin.x = _controlWin.x.clamp(12, max(12, _width - _controlWin.w));
          _pendingResize = true;
          _statusBanner = 'Da doi do phan giai sang ${_width}x$_height!';
        } else {
          _statusBanner = 'Client chua bat DesktopSize pseudo-encoding.';
        }
      case 'clear_note':
        _notepadLines
          ..clear()
          ..add('> ');
        _statusBanner = 'Da xoa trang Ghi chu.';
    }
    _dirty = true;
  }

  void _sendFramebufferUpdate() {
    if (_closed) return;
    _clientWaitingForUpdate = false;

    if (_pendingResize) {
      _pendingResize = false;
      final hdr = ByteData(16);
      hdr.setUint8(0, RfbConstants.msgFramebufferUpdate);
      hdr.setUint16(2, 1, Endian.big);
      hdr.setUint16(4, 0, Endian.big);
      hdr.setUint16(6, 0, Endian.big);
      hdr.setUint16(8, _width, Endian.big);
      hdr.setUint16(10, _height, Endian.big);
      hdr.setInt32(12, RfbConstants.encDesktopSize, Endian.big);
      socket.add(hdr.buffer.asUint8List());
      _dirty = true;
      return;
    }

    _dirty = false;
    _renderDesktop();

    // Pack RGBA canvas into client's requested PixelFormat
    final bpp = _pixelFormat.bytesPerPixel;
    final packed = Uint8List(_width * _height * bpp);
    if (_pixelFormat.isNativeRgba32) {
      packed.setAll(0, _canvasRgba);
    } else {
      var dstOff = 0;
      for (var i = 0; i < _canvasRgba.length; i += 4) {
        _pixelFormat.writeRgbaPixel(
          packed,
          dstOff,
          _canvasRgba[i],
          _canvasRgba[i + 1],
          _canvasRgba[i + 2],
        );
        dstOff += bpp;
      }
    }

    if (_supportsZlib) {
      _zlibDeflater ??= RawZLibFilter.deflateFilter(level: 3);
      _zlibDeflater!.process(packed, 0, packed.length);
      final builder = BytesBuilder(copy: false);
      List<int>? chunk;
      while ((chunk = _zlibDeflater!.processed(flush: true, end: false)) !=
          null) {
        builder.add(chunk!);
      }
      final compressed = builder.takeBytes();

      final msg = Uint8List(20 + compressed.length);
      final bd = ByteData.sublistView(msg);
      bd.setUint8(0, RfbConstants.msgFramebufferUpdate);
      bd.setUint16(2, 1, Endian.big);
      bd.setUint16(4, 0, Endian.big);
      bd.setUint16(6, 0, Endian.big);
      bd.setUint16(8, _width, Endian.big);
      bd.setUint16(10, _height, Endian.big);
      bd.setInt32(12, RfbConstants.encZlib, Endian.big);
      bd.setUint32(16, compressed.length, Endian.big);
      msg.setRange(20, 20 + compressed.length, compressed);
      socket.add(msg);
    } else {
      final msg = Uint8List(16 + packed.length);
      final bd = ByteData.sublistView(msg);
      bd.setUint8(0, RfbConstants.msgFramebufferUpdate);
      bd.setUint16(2, 1, Endian.big);
      bd.setUint16(4, 0, Endian.big);
      bd.setUint16(6, 0, Endian.big);
      bd.setUint16(8, _width, Endian.big);
      bd.setUint16(10, _height, Endian.big);
      bd.setInt32(12, RfbConstants.encRaw, Endian.big);
      msg.setRange(16, 16 + packed.length, packed);
      socket.add(msg);
    }
  }

  // ===== Software 2D Renderer for Demo Virtual Desktop =====

  void _renderDesktop() {
    // 1. Gradient wallpaper
    final palettes = <List<int>>[
      <int>[14, 34, 68, 28, 102, 198], // RVNC Ocean Blue
      <int>[15, 42, 46, 20, 122, 114], // Emerald Slate
      <int>[30, 24, 66, 98, 56, 178],  // Midnight Indigo
    ];
    final p = palettes[_themeIndex % palettes.length];
    final fb = _canvasRgba;
    for (var y = 0; y < _height; y++) {
      final t = y / max(1, _height - 1);
      final r = (p[0] + (p[3] - p[0]) * t).round();
      final g = (p[1] + (p[4] - p[1]) * t).round();
      final b = (p[2] + (p[5] - p[2]) * t).round();
      var off = y * _width * 4;
      for (var x = 0; x < _width; x++) {
        fb[off] = r;
        fb[off + 1] = g;
        fb[off + 2] = b;
        fb[off + 3] = 255;
        off += 4;
      }
    }

    // Top status strip
    _fillRect(0, 0, _width, 28, 11, 18, 32);
    _drawText(14, 8, 'HP VIEWER DEMO DESKTOP  |  ${_width}x$_height  |  ${_pixelFormat.bitsPerPixel}-bit', 210, 228, 255, scale: 2);

    // 2. Render windows in z-order
    for (final w in _windows) {
      _drawWindow(w);
    }

    // 3. Context menu if open
    if (_showContextMenu) {
      _fillRect(_contextMenuX + 3, _contextMenuY + 3, 180, 96, 8, 12, 22);
      _fillRect(_contextMenuX, _contextMenuY, 180, 96, 30, 41, 59);
      _strokeRect(_contextMenuX, _contextMenuY, 180, 96, 96, 165, 250);
      _drawText(_contextMenuX + 12, _contextMenuY + 10, 'Doi hinh nen', 240, 246, 255, scale: 2);
      _fillRect(_contextMenuX + 8, _contextMenuY + 32, 164, 1, 60, 74, 96);
      _drawText(_contextMenuX + 12, _contextMenuY + 42, 'Gui Clipboard', 240, 246, 255, scale: 2);
      _fillRect(_contextMenuX + 8, _contextMenuY + 64, 164, 1, 60, 74, 96);
      _drawText(_contextMenuX + 12, _contextMenuY + 74, 'Ghi dau click', 240, 246, 255, scale: 2);
    }

    // 4. Bottom Taskbar
    final barY = _height - 44;
    _fillRect(0, barY, _width, 44, 15, 23, 42);
    _fillRect(0, barY, _width, 1, 51, 65, 85);
    _fillRect(10, barY + 7, 74, 30, 28, 138, 248);
    _drawText(34, barY + 15, 'HP', 255, 255, 255, scale: 2);
    _drawText(98, barY + 15, _statusBanner, 203, 213, 225, scale: 2);

    final now = DateTime.now();
    final clock =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    _drawText(_width - 110, barY + 15, clock, 248, 250, 252, scale: 2);

    // 5. Security overlay (Ctrl+Alt+Del)
    if (_showSecurityScreen) {
      for (var i = 0; i < fb.length; i += 4) {
        fb[i] = fb[i] ~/ 3;
        fb[i + 1] = fb[i + 1] ~/ 3;
        fb[i + 2] = fb[i + 2] ~/ 3;
      }
      final bx = (_width - 420) ~/ 2;
      final by = (_height - 180) ~/ 2;
      _fillRect(bx, by, 420, 180, 19, 32, 56);
      _strokeRect(bx, by, 420, 180, 56, 189, 248);
      _fillRect(bx, by, 420, 40, 28, 138, 248);
      _drawText(bx + 18, by + 13, 'CTRL + ALT + DEL SECURITY', 255, 255, 255, scale: 2);
      _drawText(bx + 24, by + 64, 'Da nhan to hop phim bao mat!', 241, 245, 249, scale: 2);
      _drawText(bx + 24, by + 94, 'Cham bat ky dau hoac nhan ESC', 186, 230, 253, scale: 2);
      _fillRect(bx + 130, by + 128, 160, 34, 16, 163, 127);
      _drawText(bx + 168, by + 138, 'MO KHOA', 255, 255, 255, scale: 2);
    }

    // 6. Remote software cursor arrow
    _drawCursor(_mouseX, _mouseY);
  }

  void _drawWindow(_DemoWindow w) {
    final active = w.id == _focusedWindowId;
    // Shadow
    _fillRect(w.x + 6, w.y + 6, w.w, w.h, 8, 13, 24);
    // Body
    _fillRect(w.x, w.y, w.w, w.h, 24, 33, 49);
    // Title bar
    _fillRect(
      w.x,
      w.y,
      w.w,
      36,
      active ? w.accentR : 51,
      active ? w.accentG : 65,
      active ? w.accentB : 85,
    );
    _drawText(w.x + 14, w.y + 11, w.title, 255, 255, 255, scale: 2);
    // Window dots
    _fillRect(w.x + w.w - 26, w.y + 12, 12, 12, 248, 113, 113);
    _fillRect(w.x + w.w - 46, w.y + 12, 12, 12, 250, 204, 21);

    // Border
    _strokeRect(
      w.x,
      w.y,
      w.w,
      w.h,
      active ? w.accentR : 71,
      active ? w.accentG : 85,
      active ? w.accentB : 105,
    );

    if (w.id == 'notepad') {
      _fillRect(w.x + 12, w.y + 46, w.w - 24, w.h - 58, 15, 23, 38);
      for (var i = 0; i < _notepadLines.length; i++) {
        _drawText(
          w.x + 20,
          w.y + 56 + i * 21,
          _notepadLines[i],
          226,
          232,
          240,
          scale: 2,
        );
      }
      // Blinking caret indicator at last line
      final lastLine = _notepadLines.isEmpty ? '' : _notepadLines.last;
      final cx = w.x + 20 + lastLine.length * 12;
      final cy = w.y + 56 + max(0, _notepadLines.length - 1) * 21;
      if (cx < w.x + w.w - 20) {
        _fillRect(cx, cy, 8, 14, 56, 189, 248);
      }
    } else if (w.id == 'control') {
      for (final btn in _controlButtons) {
        final bx = w.x + btn.rx;
        final by = w.y + btn.ry;
        _fillRect(bx, by, btn.rw, btn.rh, btn.r, btn.g, btn.b);
        _drawText(bx + 14, by + 15, btn.label, 255, 255, 255, scale: 2);
      }
    }
  }

  void _drawCursor(int x, int y) {
    const pattern = <String>[
      'X         ',
      'XX        ',
      'X.X       ',
      'X..X      ',
      'X...X     ',
      'X....X    ',
      'X.....X   ',
      'X......X  ',
      'X...XXXX  ',
      'X..X      ',
      'X.X       ',
      'XX        ',
    ];
    for (var row = 0; row < pattern.length; row++) {
      for (var col = 0; col < pattern[row].length; col++) {
        final ch = pattern[row][col];
        if (ch == ' ') continue;
        final px = x + col;
        final py = y + row;
        if (px < 0 || px >= _width || py < 0 || py >= _height) continue;
        final off = (py * _width + px) * 4;
        if (ch == 'X') {
          _canvasRgba[off] = 10;
          _canvasRgba[off + 1] = 15;
          _canvasRgba[off + 2] = 28;
        } else {
          _canvasRgba[off] = 255;
          _canvasRgba[off + 1] = 255;
          _canvasRgba[off + 2] = 255;
        }
        _canvasRgba[off + 3] = 255;
      }
    }
  }

  void _fillRect(int x, int y, int w, int h, int r, int g, int b) {
    final x0 = x < 0 ? 0 : x;
    final y0 = y < 0 ? 0 : y;
    final x1 = (x + w) > _width ? _width : (x + w);
    final y1 = (y + h) > _height ? _height : (y + h);
    for (var row = y0; row < y1; row++) {
      var off = (row * _width + x0) * 4;
      for (var col = x0; col < x1; col++) {
        _canvasRgba[off] = r;
        _canvasRgba[off + 1] = g;
        _canvasRgba[off + 2] = b;
        _canvasRgba[off + 3] = 255;
        off += 4;
      }
    }
  }

  void _strokeRect(int x, int y, int w, int h, int r, int g, int b) {
    _fillRect(x, y, w, 2, r, g, b);
    _fillRect(x, y + h - 2, w, 2, r, g, b);
    _fillRect(x, y, 2, h, r, g, b);
    _fillRect(x + w - 2, y, 2, h, r, g, b);
  }

  void _drawText(
    int x,
    int y,
    String text,
    int r,
    int g,
    int b, {
    int scale = 2,
  }) {
    final safe = _toAsciiSafe(text);
    var cursorX = x;
    for (var i = 0; i < safe.length; i++) {
      final glyph = _font5x7[safe[i].toUpperCase()] ?? _font5x7[' ']!;
      for (var row = 0; row < 7; row++) {
        final bits = glyph[row];
        for (var col = 0; col < 5; col++) {
          if (((bits >> (4 - col)) & 1) != 0) {
            _fillRect(
              cursorX + col * scale,
              y + row * scale,
              scale,
              scale,
              r,
              g,
              b,
            );
          }
        }
      }
      cursorX += 6 * scale;
    }
  }

  static String _toAsciiSafe(String input) {
    const map = <String, String>{
      'á': 'a', 'à': 'a', 'ả': 'a', 'ã': 'a', 'ạ': 'a',
      'ă': 'a', 'ắ': 'a', 'ằ': 'a', 'ẳ': 'a', 'ẵ': 'a', 'ặ': 'a',
      'â': 'a', 'ấ': 'a', 'ầ': 'a', 'ẩ': 'a', 'ẫ': 'a', 'ậ': 'a',
      'đ': 'd', 'Đ': 'D',
      'é': 'e', 'è': 'e', 'ẻ': 'e', 'ẽ': 'e', 'ẹ': 'e',
      'ê': 'e', 'ế': 'e', 'ề': 'e', 'ể': 'e', 'ễ': 'e', 'ệ': 'e',
      'í': 'i', 'ì': 'i', 'ỉ': 'i', 'ĩ': 'i', 'ị': 'i',
      'ó': 'o', 'ò': 'o', 'ỏ': 'o', 'õ': 'o', 'ọ': 'o',
      'ô': 'o', 'ố': 'o', 'ồ': 'o', 'ổ': 'o', 'ỗ': 'o', 'ộ': 'o',
      'ơ': 'o', 'ớ': 'o', 'ờ': 'o', 'ở': 'o', 'ỡ': 'o', 'ợ': 'o',
      'ú': 'u', 'ù': 'u', 'ủ': 'u', 'ũ': 'u', 'ụ': 'u',
      'ư': 'u', 'ứ': 'u', 'ừ': 'u', 'ử': 'u', 'ữ': 'u', 'ự': 'u',
      'ý': 'y', 'ỳ': 'y', 'ỷ': 'y', 'ỹ': 'y', 'ỵ': 'y',
    };
    final sb = StringBuffer();
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      sb.write(map[ch] ?? map[ch.toLowerCase()]?.toUpperCase() ?? ch);
    }
    return sb.toString();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _tickTimer?.cancel();
    _tickTimer = null;
    await _reader.dispose();
    try {
      await socket.close();
    } catch (_) {
      socket.destroy();
    }
    onClosed(this);
  }

  /// Compact 5x7 pixel font for crisp software rendering inside Demo desktop.
  static const Map<String, List<int>> _font5x7 = <String, List<int>>{
    ' ': [0, 0, 0, 0, 0, 0, 0],
    'A': [0x0e, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11],
    'B': [0x1e, 0x11, 0x11, 0x1e, 0x11, 0x11, 0x1e],
    'C': [0x0e, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0e],
    'D': [0x1c, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1c],
    'E': [0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x1f],
    'F': [0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x10],
    'G': [0x0e, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0f],
    'H': [0x11, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11],
    'I': [0x0e, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0e],
    'J': [0x07, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0c],
    'K': [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11],
    'L': [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1f],
    'M': [0x11, 0x1b, 0x15, 0x15, 0x11, 0x11, 0x11],
    'N': [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11],
    'O': [0x0e, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e],
    'P': [0x1e, 0x11, 0x11, 0x1e, 0x10, 0x10, 0x10],
    'Q': [0x0e, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0d],
    'R': [0x1e, 0x11, 0x11, 0x1e, 0x14, 0x12, 0x11],
    'S': [0x0f, 0x10, 0x10, 0x0e, 0x01, 0x01, 0x1e],
    'T': [0x1f, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
    'U': [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e],
    'V': [0x11, 0x11, 0x11, 0x11, 0x11, 0x0a, 0x04],
    'W': [0x11, 0x11, 0x11, 0x15, 0x15, 0x1b, 0x11],
    'X': [0x11, 0x11, 0x0a, 0x04, 0x0a, 0x11, 0x11],
    'Y': [0x11, 0x11, 0x0a, 0x04, 0x04, 0x04, 0x04],
    'Z': [0x1f, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1f],
    '0': [0x0e, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0e],
    '1': [0x04, 0x0c, 0x04, 0x04, 0x04, 0x04, 0x0e],
    '2': [0x0e, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1f],
    '3': [0x1e, 0x01, 0x01, 0x0e, 0x01, 0x01, 0x1e],
    '4': [0x02, 0x06, 0x0a, 0x12, 0x1f, 0x02, 0x02],
    '5': [0x1f, 0x10, 0x1e, 0x01, 0x01, 0x11, 0x0e],
    '6': [0x0e, 0x10, 0x10, 0x1e, 0x11, 0x11, 0x0e],
    '7': [0x1f, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
    '8': [0x0e, 0x11, 0x11, 0x0e, 0x11, 0x11, 0x0e],
    '9': [0x0e, 0x11, 0x11, 0x0f, 0x01, 0x01, 0x0e],
    '.': [0x00, 0x00, 0x00, 0x00, 0x00, 0x0c, 0x0c],
    ',': [0x00, 0x00, 0x00, 0x00, 0x04, 0x04, 0x08],
    ':': [0x00, 0x0c, 0x0c, 0x00, 0x0c, 0x0c, 0x00],
    '-': [0x00, 0x00, 0x00, 0x1f, 0x00, 0x00, 0x00],
    '+': [0x00, 0x04, 0x04, 0x1f, 0x04, 0x04, 0x00],
    '!': [0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04],
    '/': [0x01, 0x02, 0x02, 0x04, 0x08, 0x08, 0x10],
    '(': [0x02, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02],
    ')': [0x08, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08],
    '[': [0x0e, 0x08, 0x08, 0x08, 0x08, 0x08, 0x0e],
    ']': [0x0e, 0x02, 0x02, 0x02, 0x02, 0x02, 0x0e],
    '>': [0x10, 0x08, 0x04, 0x02, 0x04, 0x08, 0x10],
    '|': [0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
    '#': [0x0a, 0x1f, 0x0a, 0x0a, 0x1f, 0x0a, 0x00],
    '"': [0x0a, 0x0a, 0x00, 0x00, 0x00, 0x00, 0x00],
    '_': [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1f],
  };
}
