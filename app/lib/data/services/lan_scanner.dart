import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

/// A VNC server found on the local network.
class LanHost {
  const LanHost({required this.address, required this.port, this.name = ''});

  final String address;
  final int port;

  /// Computer name from reverse DNS, or empty when the router knows none.
  final String name;
}

/// Finds computers running a VNC server on the Wi-Fi network this device is on.
///
/// Every check opens and drops a connection. VNC servers count those as failed
/// logins and block the caller after about five (verified with TigerVNC, whose
/// code RealVNC shares). So this only ever runs when the user asks for it, and
/// computers found recently are listed again without being contacted.
class LanScanner {
  LanScanner({
    this.ports = const <int>[5900, 5901],
    this.timeout = const Duration(milliseconds: 700),
    this.parallel = 80,
  });

  static const Duration _rememberFor = Duration(minutes: 3);
  static final Map<String, (LanHost, DateTime)> _recent =
      <String, (LanHost, DateTime)>{};

  final List<int> ports;
  final Duration timeout;
  final int parallel;

  bool _cancelled = false;
  void cancel() => _cancelled = true;

  /// The first three octets of each home or office network we are on.
  static Future<List<String>> localPrefixes() async {
    final prefixes = <String>{};
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    for (final interface in interfaces) {
      // Mobile data and VPN links are not local networks.
      if (RegExp(r'^(rmnet|ccmni|pdp|tun|ppp|docker|veth|br-)')
          .hasMatch(interface.name)) {
        continue;
      }
      for (final address in interface.addresses) {
        if (isPrivate(address.rawAddress)) {
          prefixes.add(address.rawAddress.take(3).join('.'));
        }
      }
    }
    return prefixes.take(2).toList();
  }

  static bool isPrivate(List<int> ip) =>
      ip[0] == 10 ||
      (ip[0] == 172 && ip[1] >= 16 && ip[1] <= 31) ||
      (ip[0] == 192 && ip[1] == 168);

  /// Checks every address, reporting computers and progress (0 to 1) as it
  /// goes. Pass [prefixes] to override the detected networks.
  Future<void> scan({
    required void Function(LanHost host) onFound,
    void Function(double progress)? onProgress,
    List<String>? prefixes,
  }) async {
    final networks = prefixes ?? await localPrefixes();
    final queue = Queue<(String, int)>();
    for (final port in ports) {
      for (final prefix in networks) {
        for (var i = 1; i < 255; i++) {
          queue.add(('$prefix.$i', port));
        }
      }
    }
    final total = queue.length;
    if (total == 0) return;
    var done = 0;

    Future<void> worker() async {
      while (queue.isNotEmpty && !_cancelled) {
        final (address, port) = queue.removeFirst();
        final host = await _check(address, port);
        if (_cancelled) return;
        done++;
        if (host != null) onFound(host);
        onProgress?.call(done / total);
      }
    }

    await Future.wait(List<Future<void>>.generate(parallel, (_) => worker()));
  }

  Future<LanHost?> _check(String address, int port) async {
    final key = '$address:$port';
    final known = _recent[key];
    if (known != null && DateTime.now().difference(known.$2) < _rememberFor) {
      return known.$1;
    }

    Socket? socket;
    try {
      socket = await Socket.connect(address, port, timeout: timeout);
      final greeting = await socket.first.timeout(timeout);
      if (!latin1.decode(greeting, allowInvalid: true).startsWith('RFB ')) {
        return null;
      }
    } catch (_) {
      return null;
    } finally {
      socket?.destroy();
    }

    final host =
        LanHost(address: address, port: port, name: await _lookUpName(address));
    _recent[key] = (host, DateTime.now());
    return host;
  }

  static Future<String> _lookUpName(String address) async {
    try {
      final result = await InternetAddress(address)
          .reverse()
          .timeout(const Duration(seconds: 1));
      final name = result.host;
      return name == address ? '' : name.split('.').first;
    } catch (_) {
      return '';
    }
  }
}
