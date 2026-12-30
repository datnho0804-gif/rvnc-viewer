import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../domain/models/connection_models.dart';
import 'des_auth.dart';
import 'rfb_decoder.dart';
import 'rfb_protocol.dart';
import 'rfb_transport.dart';

/// Full-featured pure-Dart RFB 3.3 / 3.7 / 3.8 VNC client.
class RfbClient {
  RfbClient({
    this.onFramebufferUpdated,
    this.onDesktopResized,
    this.onServerClipboard,
    this.onBell,
    this.onCursorUpdated,
    this.onStatsUpdated,
    this.onDisconnected,
  });

  final void Function(Uint8List rgbaPixels, int width, int height)?
      onFramebufferUpdated;
  final void Function(int width, int height)? onDesktopResized;
  final void Function(String text)? onServerClipboard;
  final void Function()? onBell;
  final void Function(RfbCursor cursor)? onCursorUpdated;
  final void Function(VncSessionStats stats)? onStatsUpdated;
  final void Function(String? reason)? onDisconnected;

  RfbTransport? _transport;
  RfbByteReader? _reader;
  RfbDecoder? _decoder;

  bool _connected = false;
  bool _disconnecting = false;
  bool _awaitingUpdate = false;
  QualityPreset? _pendingQuality;
  String _protocolVersion = '3.8';
  String _desktopName = '';
  QualityPreset _quality = QualityPreset.auto;

  // Telemetry
  int _framesInWindow = 0;
  int _lastBytesRead = 0;
  DateTime _lastStatsTick = DateTime.now();
  DateTime? _lastRequestSentAt;
  int _lastLatencyMs = 0;
  double _currentFps = 0;
  Timer? _statsTimer;

  bool get isConnected => _connected;
  int get width => _decoder?.width ?? 0;
  int get height => _decoder?.height ?? 0;
  String get desktopName => _desktopName;
  Uint8List? get framebuffer => _decoder?.framebuffer;
  QualityPreset get quality => _quality;

  /// Connects and completes the full RFB handshake, authentication, and init.
  Future<VncSessionStats> connect({
    required RfbTransport transport,
    String password = '',
    Future<String?> Function()? onPasswordRequired,
    QualityPreset quality = QualityPreset.auto,
    bool shared = true,
  }) async {
    _transport = transport;
    _reader = RfbByteReader(transport.stream);
    _quality = quality;
    _disconnecting = false;

    try {
      // 1. ProtocolVersion handshake (12 bytes: "RFB XXX.YYY\n")
      final versionStr = await _reader!.readLatin1String(12);
      if (!versionStr.startsWith('RFB ')) {
        throw RfbException('Phản hồi không phải máy chủ VNC hợp lệ ($versionStr).');
      }
      final major = int.tryParse(versionStr.substring(4, 7)) ?? 3;
      final minor = int.tryParse(versionStr.substring(8, 11)) ?? 8;
      final negotiatedMinor = minor >= 8 ? 8 : (minor >= 7 ? 7 : 3);
      _protocolVersion = '$major.$negotiatedMinor';
      _transport!.send(
        latin1.encode(
          'RFB ${major.toString().padLeft(3, '0')}.${negotiatedMinor.toString().padLeft(3, '0')}\n',
        ),
      );
      await _transport!.flush();

      // 2. Security handshake
      await _performSecurityHandshake(
        negotiatedMinor,
        password,
        onPasswordRequired: onPasswordRequired,
      );

      // 3. ClientInit (1 byte: sharedFlag)
      _transport!.send(<int>[shared ? 1 : 0]);
      await _transport!.flush();

      // 4. ServerInit
      final fbWidth = await _reader!.readUint16();
      final fbHeight = await _reader!.readUint16();
      final serverFormatBytes = await _reader!.readBytes(16);
      final serverFormat = RfbPixelFormat.fromBytes(serverFormatBytes);
      final nameLength = await _reader!.readUint32();
      _desktopName = await _reader!.readUtf8OrLatin1String(nameLength);

      _decoder = RfbDecoder(
        width: fbWidth,
        height: fbHeight,
        pixelFormat: serverFormat,
      );

      // 5. Negotiate desired pixel format & encodings
      await _applyQualityFormat(quality, requestRefresh: false);

      _connected = true;
      _lastBytesRead = _reader!.totalBytesRead;
      _lastStatsTick = DateTime.now();
      _startStatsTimer();

      // Start background receive loop
      unawaited(_readLoop());

      // Request initial full framebuffer update
      requestFramebufferUpdate(incremental: false);

      return _buildStats();
    } catch (e) {
      await disconnect(notify: false);
      if (e is RfbException) rethrow;
      throw RfbException('Lỗi kết nối VNC: $e');
    }
  }

  Future<void> _performSecurityHandshake(
    int minor,
    String password, {
    Future<String?> Function()? onPasswordRequired,
  }) async {
    final reader = _reader!;
    final transport = _transport!;
    int chosenType;

    if (minor == 3) {
      // RFB 3.3: server decides security type directly (4-byte U32)
      chosenType = await reader.readUint32();
      if (chosenType == RfbConstants.secInvalid) {
        final reasonLen = await reader.readUint32();
        final reason = await reader.readUtf8OrLatin1String(reasonLen);
        throw RfbException('Máy chủ từ chối kết nối: $reason');
      }
    } else {
      // RFB 3.7 / 3.8: server sends list of supported security types
      final count = await reader.readUint8();
      if (count == 0) {
        final reasonLen = await reader.readUint32();
        final reason = await reader.readUtf8OrLatin1String(reasonLen);
        throw RfbException('Máy chủ từ chối kết nối: $reason');
      }
      final types = await reader.readBytes(count);
      if (types.contains(RfbConstants.secNone)) {
        chosenType = RfbConstants.secNone;
      } else if (types.contains(RfbConstants.secVncAuth)) {
        chosenType = RfbConstants.secVncAuth;
      } else {
        throw RfbException(
          'Máy chủ yêu cầu phương thức bảo mật chưa hỗ trợ (mã: ${types.join(', ')}). '
          'Hãy bật chuẩn "VNC Password" trên VNC Server.',
        );
      }
      transport.send(<int>[chosenType]);
      await transport.flush();
    }

    if (chosenType == RfbConstants.secVncAuth) {
      final challenge = await reader.readBytes(16);
      var effectivePassword = password;
      if (effectivePassword.isEmpty && onPasswordRequired != null) {
        final entered = await onPasswordRequired();
        if (entered == null) {
          throw const RfbException('Đã hủy xác thực mật khẩu VNC.');
        }
        effectivePassword = entered;
      }
      final response =
          VncDesAuth.encryptVncChallenge(challenge, effectivePassword);
      transport.send(response);
      await transport.flush();
    } else if (chosenType != RfbConstants.secNone) {
      throw RfbException('Phương thức xác thực không hỗ trợ: $chosenType');
    }

    // SecurityResult is sent in 3.8 always, and in 3.3/3.7 for VNC Auth
    final expectsSecurityResult =
        minor >= 8 || chosenType == RfbConstants.secVncAuth;
    if (expectsSecurityResult) {
      final status = await reader.readUint32();
      if (status != 0) {
        var reason = 'Sai mật khẩu VNC hoặc bị từ chối truy cập.';
        if (minor >= 8) {
          try {
            final len = await reader.readUint32();
            if (len > 0 && len < 4096) {
              reason = await reader.readUtf8OrLatin1String(len);
            }
          } catch (_) {}
        }
        throw RfbException('Xác thực thất bại: $reason');
      }
    }
  }

  RfbPixelFormat _pixelFormatForPreset(QualityPreset preset) => switch (preset) {
        QualityPreset.high => RfbPixelFormat.rgba32,
        QualityPreset.auto => RfbPixelFormat.rgb565,
        QualityPreset.medium => RfbPixelFormat.rgb565,
        QualityPreset.low => RfbPixelFormat.rgb332,
      };

  Future<void> _applyQualityFormat(
    QualityPreset preset, {
    required bool requestRefresh,
  }) async {
    final transport = _transport;
    final decoder = _decoder;
    if (transport == null || decoder == null) return;

    _quality = preset;
    final pf = _pixelFormatForPreset(preset);
    decoder.updatePixelFormat(pf);

    // Send SetPixelFormat (20 bytes)
    final msg = Uint8List(20);
    msg[0] = RfbConstants.msgSetPixelFormat;
    msg.setRange(4, 20, pf.toBytes());
    transport.send(msg);

    // Send SetEncodings
    final encodings = <int>[
      RfbConstants.encCopyRect,
      RfbConstants.encZrle,
      RfbConstants.encZlib,
      RfbConstants.encHextile,
      RfbConstants.encRre,
      RfbConstants.encRaw,
      RfbConstants.encDesktopSize,
      RfbConstants.encCursor,
    ];
    final encBuf = ByteData(4 + encodings.length * 4);
    encBuf.setUint8(0, RfbConstants.msgSetEncodings);
    encBuf.setUint16(2, encodings.length, Endian.big);
    for (var i = 0; i < encodings.length; i++) {
      encBuf.setInt32(4 + i * 4, encodings[i], Endian.big);
    }
    transport.send(encBuf.buffer.asUint8List());
    await transport.flush();

    if (requestRefresh && _connected) {
      requestFramebufferUpdate(incremental: false);
    }
  }

  /// Dynamically changes image quality / pixel format during an active session.
  /// Queues the renegotiation if a FramebufferUpdate is currently in flight.
  Future<void> setQualityPreset(QualityPreset preset) async {
    if (!_connected) {
      _quality = preset;
      return;
    }
    if (_awaitingUpdate) {
      _pendingQuality = preset;
      _quality = preset;
      onStatsUpdated?.call(_buildStats());
      return;
    }
    await _applyQualityFormat(preset, requestRefresh: true);
    onStatsUpdated?.call(_buildStats());
  }

  void requestFramebufferUpdate({bool incremental = true}) {
    final transport = _transport;
    final decoder = _decoder;
    if (!_connected || transport == null || decoder == null) return;

    final bd = ByteData(10);
    bd.setUint8(0, RfbConstants.msgFramebufferUpdateRequest);
    bd.setUint8(1, incremental ? 1 : 0);
    bd.setUint16(2, 0, Endian.big);
    bd.setUint16(4, 0, Endian.big);
    bd.setUint16(6, decoder.width, Endian.big);
    bd.setUint16(8, decoder.height, Endian.big);
    _awaitingUpdate = true;
    _lastRequestSentAt = DateTime.now();
    transport.send(bd.buffer.asUint8List());
  }

  void sendPointerEvent(int x, int y, int buttonMask) {
    final transport = _transport;
    final decoder = _decoder;
    if (!_connected || transport == null || decoder == null) return;

    final cx = x.clamp(0, decoder.width > 0 ? decoder.width - 1 : 0);
    final cy = y.clamp(0, decoder.height > 0 ? decoder.height - 1 : 0);
    final bd = ByteData(6);
    bd.setUint8(0, RfbConstants.msgPointerEvent);
    bd.setUint8(1, buttonMask & 0xff);
    bd.setUint16(2, cx, Endian.big);
    bd.setUint16(4, cy, Endian.big);
    transport.send(bd.buffer.asUint8List());
  }

  void sendKeyEvent(int keySym, {required bool down}) {
    final transport = _transport;
    if (!_connected || transport == null) return;
    final bd = ByteData(8);
    bd.setUint8(0, RfbConstants.msgKeyEvent);
    bd.setUint8(1, down ? 1 : 0);
    bd.setUint32(4, keySym & 0xffffffff, Endian.big);
    transport.send(bd.buffer.asUint8List());
  }

  void sendKeyTap(int keySym) {
    sendKeyEvent(keySym, down: true);
    sendKeyEvent(keySym, down: false);
  }

  void sendKeyCombo(List<int> keySyms) {
    for (final k in keySyms) {
      sendKeyEvent(k, down: true);
    }
    for (final k in keySyms.reversed) {
      sendKeyEvent(k, down: false);
    }
  }

  void sendText(String text) {
    for (final rune in text.runes) {
      final keySym = RfbKeySyms.fromUnicode(rune);
      sendKeyTap(keySym);
    }
  }

  /// Sends clipboard text to the remote desktop (RFB ClientCutText).
  void sendClipboard(String text) {
    final transport = _transport;
    if (!_connected || transport == null) return;
    // RFC 6143 specifies ISO-8859-1, though many modern servers accept UTF-8.
    // Encode UTF-8 when non-Latin1 characters exist (e.g. Vietnamese text).
    final isLatin1 = text.runes.every((r) => r <= 0xff);
    final payload = isLatin1 ? latin1.encode(text) : utf8.encode(text);
    final msg = Uint8List(8 + payload.length);
    final bd = ByteData.sublistView(msg);
    bd.setUint8(0, RfbConstants.msgClientCutText);
    bd.setUint32(4, payload.length, Endian.big);
    msg.setRange(8, 8 + payload.length, payload);
    transport.send(msg);
  }

  Future<void> _readLoop() async {
    final reader = _reader!;
    final decoder = _decoder!;
    try {
      while (_connected && !_disconnecting) {
        final msgType = await reader.readUint8();
        switch (msgType) {
          case RfbConstants.msgFramebufferUpdate:
            await reader.readUint8(); // padding
            final numRects = await reader.readUint16();
            final prevW = decoder.width;
            final prevH = decoder.height;
            var pixelChanged = false;

            for (var i = 0; i < numRects; i++) {
              final rx = await reader.readUint16();
              final ry = await reader.readUint16();
              final rw = await reader.readUint16();
              final rh = await reader.readUint16();
              final encoding = await reader.readInt32();

              final cursor = await decoder.decodeRectangle(
                reader,
                x: rx,
                y: ry,
                rectW: rw,
                rectH: rh,
                encoding: encoding,
              );
              if (cursor != null) {
                onCursorUpdated?.call(cursor);
              } else if (encoding == RfbConstants.encDesktopSize) {
                if (decoder.width != prevW || decoder.height != prevH) {
                  onDesktopResized?.call(decoder.width, decoder.height);
                }
              } else {
                pixelChanged = true;
              }
            }

            _awaitingUpdate = false;
            if (_lastRequestSentAt != null) {
              _lastLatencyMs =
                  DateTime.now().difference(_lastRequestSentAt!).inMilliseconds;
            }
            if (pixelChanged) {
              _framesInWindow++;
              onFramebufferUpdated?.call(
                decoder.framebuffer,
                decoder.width,
                decoder.height,
              );
            }

            // Apply any queued quality change before requesting the next frame
            if (_connected && !_disconnecting) {
              final queued = _pendingQuality;
              if (queued != null) {
                _pendingQuality = null;
                await _applyQualityFormat(queued, requestRefresh: true);
                onStatsUpdated?.call(_buildStats());
              } else {
                requestFramebufferUpdate(incremental: true);
              }
            }

          case RfbConstants.msgSetColourMapEntries:
            await reader.readUint8(); // padding
            final firstColor = await reader.readUint16();
            final numColors = await reader.readUint16();
            final entries = List<int>.filled(numColors, 0);
            for (var i = 0; i < numColors; i++) {
              final r = (await reader.readUint16()) >> 8;
              final g = (await reader.readUint16()) >> 8;
              final b = (await reader.readUint16()) >> 8;
              entries[i] = (r << 24) | (g << 16) | (b << 8) | 0xff;
            }
            decoder.setColourMapEntries(firstColor, entries);

          case RfbConstants.msgBell:
            onBell?.call();

          case RfbConstants.msgServerCutText:
            await reader.readBytes(3); // padding
            final length = await reader.readUint32();
            final text = await reader.readUtf8OrLatin1String(length);
            onServerClipboard?.call(text);

          default:
            throw RfbException('Thông điệp RFB không xác định từ máy chủ: $msgType');
        }
      }
    } catch (e) {
      if (!_disconnecting) {
        final msg = e is RfbException ? e.message : 'Mất kết nối: $e';
        await disconnect(reason: msg, notify: true);
      }
    }
  }

  void _startStatsTimer() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_connected) return;
      final now = DateTime.now();
      final elapsedSec =
          now.difference(_lastStatsTick).inMilliseconds / 1000.0;
      if (elapsedSec > 0) {
        _currentFps = _framesInWindow / elapsedSec;
        final totalBytes = _reader?.totalBytesRead ?? _lastBytesRead;
        final bps = ((totalBytes - _lastBytesRead) / elapsedSec).round();
        _lastBytesRead = totalBytes;
        _framesInWindow = 0;
        _lastStatsTick = now;
        onStatsUpdated?.call(_buildStats(bytesPerSecond: bps));
      }
    });
  }

  VncSessionStats _buildStats({int bytesPerSecond = 0}) {
    return VncSessionStats(
      width: _decoder?.width ?? 0,
      height: _decoder?.height ?? 0,
      fps: _currentFps,
      latencyMs: _lastLatencyMs,
      bytesReceived: _reader?.totalBytesRead ?? 0,
      bytesPerSecond: bytesPerSecond,
      desktopName: _desktopName,
      protocolVersion: _protocolVersion,
      bitsPerPixel: _decoder?.pixelFormat.bitsPerPixel ?? 32,
    );
  }

  Future<void> disconnect({String? reason, bool notify = true}) async {
    if (_disconnecting && !_connected) return;
    _disconnecting = true;
    _connected = false;
    _statsTimer?.cancel();
    _statsTimer = null;

    await _reader?.dispose();
    _reader = null;
    await _transport?.close();
    _transport = null;

    if (notify) {
      onDisconnected?.call(reason);
    }
  }
}
