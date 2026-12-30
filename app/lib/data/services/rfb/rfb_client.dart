import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../domain/models/connection_models.dart';
import 'adaptive_quality.dart';
import 'des_auth.dart';
import 'dirty_region.dart';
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
    this.onPointerMoved,
    this.onStatsUpdated,
    this.onDisconnected,
  });

  final void Function(Uint8List rgbaPixels, int width, int height)?
      onFramebufferUpdated;
  final void Function(int width, int height)? onDesktopResized;
  final void Function(String text)? onServerClipboard;
  final void Function()? onBell;
  final void Function(RfbCursor cursor)? onCursorUpdated;
  final void Function(RfbPointerPosition position)? onPointerMoved;
  final void Function(VncSessionStats stats)? onStatsUpdated;
  final void Function(String? reason)? onDisconnected;

  RfbTransport? _transport;
  RfbByteReader? _reader;
  RfbDecoder? _decoder;

  bool _connected = false;
  bool _disconnecting = false;
  bool _awaitingUpdate = false;
  bool _paused = false;
  bool _formatChangePending = false;
  String _protocolVersion = '3.8';
  String _desktopName = '';
  QualityPreset _quality = QualityPreset.auto;
  final AdaptiveQuality _adaptive = AdaptiveQuality();

  /// Screen layout from the server's ExtendedDesktopSize message, needed to
  /// ask for another resolution. Null until the server says it supports that.
  Uint8List? _screenLayout;

  // A probe is a full request for the top-left pixel. The server answers it at
  // once even when nothing on screen changes, so it measures the real response
  // time and lets a queued format change go through on a static screen.
  static const Duration _probeInterval = Duration(seconds: 3);
  bool _probeOutstanding = false;
  final Stopwatch _probeClock = Stopwatch();
  int _secondsSinceProbe = 0;

  // Telemetry
  int _framesInWindow = 0;
  int _lastBytesRead = 0;
  DateTime _lastStatsTick = DateTime.now();
  int _lastLatencyMs = 0;
  double _currentFps = 0;
  Timer? _statsTimer;

  bool get isConnected => _connected;
  int get width => _decoder?.width ?? 0;
  int get height => _decoder?.height ?? 0;
  String get desktopName => _desktopName;
  Uint8List? get framebuffer => _decoder?.framebuffer;
  QualityPreset get quality => _quality;

  /// Whether the server accepts [requestDesktopSize].
  bool get canResizeDesktop => _screenLayout != null;

  /// Changed areas not yet collected by the caller.
  DirtyRegion? get dirty => _decoder?.dirty;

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
        throw const RfbException(
          'Cổng này không phải VNC Server. Kiểm tra lại số cổng.',
        );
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
      _paused = false;
      _adaptive.reset();

      // Start background receive loop
      unawaited(_readLoop());

      // Request initial full framebuffer update
      requestFramebufferUpdate(incremental: false);

      return _buildStats();
    } catch (e) {
      await disconnect(notify: false);
      if (e is RfbException) rethrow;
      throw RfbException('Không bắt tay được với VNC Server: $e');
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
        throw _refusal(reason);
      }
    } else {
      // RFB 3.7 / 3.8: server sends list of supported security types
      final count = await reader.readUint8();
      if (count == 0) {
        final reasonLen = await reader.readUint32();
        final reason = await reader.readUtf8OrLatin1String(reasonLen);
        throw _refusal(reason);
      }
      final types = await reader.readBytes(count);
      if (types.contains(RfbConstants.secNone)) {
        chosenType = RfbConstants.secNone;
      } else if (types.contains(RfbConstants.secVncAuth)) {
        chosenType = RfbConstants.secVncAuth;
      } else {
        throw RfbException(
          'VNC Server đang dùng kiểu bảo mật mà ứng dụng chưa hỗ trợ '
          '(mã ${types.join(', ')}). Trên máy đích, mở phần Security của VNC '
          'Server, chọn xác thực "VNC password" và đặt Encryption là '
          '"Prefer off".',
          kind: RfbErrorKind.unsupportedSecurity,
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
          throw const RfbException(
            'Bạn đã hủy nhập mật khẩu.',
            kind: RfbErrorKind.cancelled,
          );
        }
        effectivePassword = entered;
      }
      final response =
          VncDesAuth.encryptVncChallenge(challenge, effectivePassword);
      transport.send(response);
      await transport.flush();
    } else if (chosenType != RfbConstants.secNone) {
      throw RfbException(
        'VNC Server đang dùng kiểu bảo mật mà ứng dụng chưa hỗ trợ '
        '(mã $chosenType).',
        kind: RfbErrorKind.unsupportedSecurity,
      );
    }

    // SecurityResult is sent in 3.8 always, and in 3.3/3.7 for VNC Auth
    final expectsSecurityResult =
        minor >= 8 || chosenType == RfbConstants.secVncAuth;
    if (expectsSecurityResult) {
      final status = await reader.readUint32();
      if (status != 0) {
        var reason = '';
        if (minor >= 8) {
          try {
            final len = await reader.readUint32();
            if (len > 0 && len < 4096) {
              reason = await reader.readUtf8OrLatin1String(len);
            }
          } catch (_) {}
        }
        if (_looksLockedOut(reason)) throw _refusal(reason);
        throw const RfbException(
          'Mật khẩu VNC chưa đúng.',
          kind: RfbErrorKind.wrongPassword,
        );
      }
    }
  }

  static bool _looksLockedOut(String reason) =>
      reason.toLowerCase().contains('too many');

  static RfbException _refusal(String reason) {
    if (_looksLockedOut(reason)) {
      return const RfbException(
        'Máy đích tạm khóa vì có quá nhiều lần kết nối không thành công. '
        'Chờ khoảng 10 giây rồi thử lại.',
        kind: RfbErrorKind.lockedOut,
      );
    }
    return RfbException('Máy đích từ chối kết nối: $reason');
  }

  RfbPixelFormat _pixelFormatForPreset(QualityPreset preset) => switch (preset) {
        QualityPreset.high => RfbPixelFormat.rgba32,
        QualityPreset.auto => _pixelFormatForPreset(_adaptive.level),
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
    _formatChangePending = false;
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
      RfbConstants.encExtendedDesktopSize,
      RfbConstants.encCursor,
      RfbConstants.encPointerPos,
      RfbConstants.encVmwareCursorPosition,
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

  /// Changes image quality during an active session.
  ///
  /// The pixel format may only change between updates, otherwise the bytes in
  /// flight would be read with the wrong size. The change is applied as soon as
  /// the outstanding request has been answered, and a probe makes sure that
  /// happens promptly on a static screen.
  Future<void> setQualityPreset(QualityPreset preset) async {
    _quality = preset;
    if (!_connected) return;
    if (_awaitingUpdate) {
      _formatChangePending = true;
      _sendProbe();
    } else {
      await _applyQualityFormat(preset, requestRefresh: !_paused);
    }
    onStatsUpdated?.call(_buildStats());
  }

  /// Stops asking for new frames, for example while the app is in background.
  void setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    if (!paused && !_awaitingUpdate) requestFramebufferUpdate();
  }

  void _sendUpdateRequest(int w, int h, {required bool incremental}) {
    final bd = ByteData(10);
    bd.setUint8(0, RfbConstants.msgFramebufferUpdateRequest);
    bd.setUint8(1, incremental ? 1 : 0);
    bd.setUint16(6, w, Endian.big);
    bd.setUint16(8, h, Endian.big);
    _transport?.send(bd.buffer.asUint8List());
  }

  void requestFramebufferUpdate({bool incremental = true}) {
    final decoder = _decoder;
    if (!_connected || _transport == null || decoder == null) return;
    _awaitingUpdate = true;
    _sendUpdateRequest(decoder.width, decoder.height, incremental: incremental);
  }

  void _sendProbe() {
    if (!_connected || _probeOutstanding) return;
    _probeOutstanding = true;
    _secondsSinceProbe = 0;
    _probeClock
      ..reset()
      ..start();
    _sendUpdateRequest(1, 1, incremental: false);
  }

  void _finishProbe() {
    _probeOutstanding = false;
    _probeClock.stop();
    _lastLatencyMs = _probeClock.elapsedMilliseconds;
  }

  /// Asks the server to change its own resolution. The result arrives through
  /// [onDesktopResized]. Does nothing when [canResizeDesktop] is false.
  void requestDesktopSize(int width, int height) {
    final layout = _screenLayout;
    final transport = _transport;
    if (!_connected || transport == null || layout == null) return;

    // Keep the first screen's id and flags, stretched over the new desktop.
    final msg = Uint8List(24);
    final bd = ByteData.sublistView(msg);
    bd.setUint8(0, RfbConstants.msgSetDesktopSize);
    bd.setUint16(2, width, Endian.big);
    bd.setUint16(4, height, Endian.big);
    bd.setUint8(6, 1);
    msg.setRange(8, 12, layout);
    bd.setUint16(16, width, Endian.big);
    bd.setUint16(18, height, Endian.big);
    msg.setRange(20, 24, layout, 12);
    transport.send(msg);
  }

  Future<void> _readExtendedDesktopSize(
    RfbByteReader reader,
    RfbDecoder decoder, {
    required int reason,
    required int status,
    required int width,
    required int height,
  }) async {
    final count = await reader.readUint8();
    await reader.readBytes(3);
    final screens = await reader.readBytes(count * 16);
    _screenLayout =
        count > 0 ? Uint8List.sublistView(screens, 0, 16) : Uint8List(16);
    // Reason 1 with a status other than 0 means our own request was refused.
    if (reason == 1 && status != 0) return;
    decoder.resize(width, height);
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
            final startBytes = reader.totalBytesRead;
            final startWait = reader.waitedMicros;
            await reader.readUint8(); // padding
            final numRects = await reader.readUint16();
            final prevW = decoder.width;
            final prevH = decoder.height;
            var changedArea = 0;
            var probeAnswered = false;

            for (var i = 0; i < numRects; i++) {
              final rx = await reader.readUint16();
              final ry = await reader.readUint16();
              final rw = await reader.readUint16();
              final rh = await reader.readUint16();
              final encoding = await reader.readInt32();

              if (encoding == RfbConstants.encExtendedDesktopSize) {
                await _readExtendedDesktopSize(
                  reader,
                  decoder,
                  reason: rx,
                  status: ry,
                  width: rw,
                  height: rh,
                );
                continue;
              }
              if (encoding == RfbConstants.encPointerPos ||
                  encoding == RfbConstants.encVmwareCursorPosition) {
                onPointerMoved?.call(RfbPointerPosition(rx, ry));
                continue;
              }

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
              } else if (encoding != RfbConstants.encDesktopSize) {
                changedArea += rw * rh;
                if (rx == 0 && ry == 0) probeAnswered = true;
              }
            }

            _awaitingUpdate = false;
            if (_probeOutstanding && probeAnswered) _finishProbe();
            final resized = decoder.width != prevW || decoder.height != prevH;
            if (resized) {
              onDesktopResized?.call(decoder.width, decoder.height);
            }
            if (changedArea > 0) {
              // A lone probe answer is not a new frame.
              if (changedArea > 1) _framesInWindow++;
              onFramebufferUpdated?.call(
                decoder.framebuffer,
                decoder.width,
                decoder.height,
              );
            }

            if (_quality == QualityPreset.auto &&
                _adaptive.addSample(
                      bytes: reader.totalBytesRead - startBytes,
                      waitedMicros: reader.waitedMicros - startWait,
                    ) !=
                    null) {
              _formatChangePending = true;
            }

            if (_connected && !_disconnecting) {
              // Hold the change back while a probe answer is still on its way.
              if (_formatChangePending && !_probeOutstanding) {
                await _applyQualityFormat(_quality, requestRefresh: true);
                onStatsUpdated?.call(_buildStats());
              } else if (!_paused) {
                requestFramebufferUpdate(incremental: !resized);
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
            throw RfbException(
              'VNC Server gửi dữ liệu không đúng chuẩn (mã $msgType).',
            );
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
      _secondsSinceProbe++;
      if (!_paused && _secondsSinceProbe >= _probeInterval.inSeconds) {
        _sendProbe();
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
      canResizeDesktop: canResizeDesktop,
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
