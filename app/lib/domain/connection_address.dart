import 'dart:io';

import 'models/connection_models.dart';

/// What the user typed into an address field, understood as a place to
/// connect to.
///
/// Accepts everything people copy from other VNC viewers:
/// - `192.168.1.25` or `may-tinh.local`, default port 5900
/// - `192.168.1.25::5901`, an exact TCP port
/// - `192.168.1.25:1`, a display number (below 100), or `:5901`, a port
/// - `[fe80::1]::5900` and bare IPv6 addresses
/// - `vnc://192.168.1.25:5900`
/// - `482-915-307`, a nine-digit relay code
/// - `demo`, the built-in demo computer
class ConnectionAddress {
  const ConnectionAddress._({
    required this.mode,
    this.host = '',
    this.port = defaultPort,
    this.relayRoomId = '',
  });

  static const int defaultPort = 5900;

  final ConnectionMode mode;
  final String host;
  final int port;
  final String relayRoomId;

  static final RegExp _hostName =
      RegExp(r'^[a-zA-Z0-9]([a-zA-Z0-9_-]*[a-zA-Z0-9])?'
          r'(\.[a-zA-Z0-9]([a-zA-Z0-9_-]*[a-zA-Z0-9])?)*\.?$');

  /// Returns null when [input] cannot be an address, for example because it is
  /// a sentence or an IP that is not finished yet.
  static ConnectionAddress? tryParse(String input) {
    var text = input.trim();
    if (text.isEmpty) return null;
    if (text.toLowerCase() == 'demo') {
      return const ConnectionAddress._(
        mode: ConnectionMode.demo,
        host: '127.0.0.1',
      );
    }

    final digits = text.replaceAll(RegExp(r'[\s-]'), '');
    if (RegExp(r'^\d{9}$').hasMatch(digits)) {
      return ConnectionAddress._(
        mode: ConnectionMode.relay,
        relayRoomId: digits,
      );
    }

    if (text.toLowerCase().startsWith('vnc://')) {
      text = text.substring(6);
      if (text.endsWith('/')) text = text.substring(0, text.length - 1);
    }

    // A bare IPv6 address is full of colons that are not port separators.
    if (InternetAddress.tryParse(text)?.type == InternetAddressType.IPv6) {
      return ConnectionAddress._(mode: ConnectionMode.direct, host: text);
    }

    final match =
        RegExp(r'^(\[[^\]]+\]|[^:\[\]]+)(?:(::?)(\d+))?$').firstMatch(text);
    if (match == null) return null;

    var host = match.group(1)!.trim();
    if (host.startsWith('[')) {
      host = host.substring(1, host.length - 1);
      if (InternetAddress.tryParse(host) == null) return null;
    } else if (RegExp(r'^[\d.]+$').hasMatch(host)) {
      if (InternetAddress.tryParse(host) == null) return null;
    } else if (!_hostName.hasMatch(host)) {
      return null;
    }

    var port = defaultPort;
    final rawPort = match.group(3);
    if (rawPort != null) {
      port = int.parse(rawPort);
      if (match.group(2) == ':' && port < 100) port += defaultPort;
      if (port < 1 || port > 65535) return null;
    }
    return ConnectionAddress._(
      mode: ConnectionMode.direct,
      host: host,
      port: port,
    );
  }

  /// Whether [connection] already points at this address.
  bool matches(SavedConnection connection) {
    if (connection.mode != mode) return false;
    return switch (mode) {
      ConnectionMode.demo => true,
      ConnectionMode.relay => connection.relayRoomId == relayRoomId,
      ConnectionMode.direct =>
        connection.host.toLowerCase() == host.toLowerCase() &&
            connection.port == port,
    };
  }

  /// The address in the form this app shows and accepts.
  String get label => switch (mode) {
        ConnectionMode.demo => 'demo',
        ConnectionMode.relay => formatRelayCode(relayRoomId),
        ConnectionMode.direct => formatHost(host, port),
      };

  static String formatHost(String host, int port) {
    if (port == defaultPort) return host;
    return host.contains(':') ? '[$host]::$port' : '$host::$port';
  }

  static String formatRelayCode(String code) {
    final clean = code.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    if (clean.length != 9) return code;
    return '${clean.substring(0, 3)}-${clean.substring(3, 6)}-'
        '${clean.substring(6)}';
  }
}
