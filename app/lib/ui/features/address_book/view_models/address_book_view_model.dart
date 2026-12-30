import 'package:flutter/foundation.dart';

import '../../../../data/repositories/connection_repository.dart';
import '../../../../domain/models/connection_models.dart';

/// ViewModel managing the Address Book list, filtering, Quick Connect parsing,
/// and persisted application settings.
class AddressBookViewModel extends ChangeNotifier {
  AddressBookViewModel({required ConnectionRepository repository})
      : _repository = repository;

  final ConnectionRepository _repository;

  bool _isLoading = true;
  String _searchQuery = '';
  String _selectedGroup = 'Tất cả';
  bool _isGridView = false;

  bool get isLoading => _isLoading;
  String get searchQuery => _searchQuery;
  String get selectedGroup => _selectedGroup;
  bool get isGridView => _isGridView;
  AppSettings get settings => _repository.settings;
  List<SavedConnection> get allConnections => _repository.connections;

  List<String> get groups {
    final unique = <String>{};
    for (final conn in _repository.connections) {
      if (conn.group.trim().isNotEmpty) {
        unique.add(conn.group.trim());
      }
    }
    return <String>['Tất cả', ...unique];
  }

  List<SavedConnection> get filteredConnections {
    final q = _searchQuery.trim().toLowerCase();
    return _repository.connections.where((conn) {
      if (_selectedGroup != 'Tất cả' && conn.group != _selectedGroup) {
        return false;
      }
      if (q.isEmpty) return true;
      return conn.name.toLowerCase().contains(q) ||
          conn.host.toLowerCase().contains(q) ||
          conn.relayRoomId.toLowerCase().contains(q) ||
          conn.group.toLowerCase().contains(q) ||
          conn.notes.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> load() async {
    _isLoading = true;
    notifyListeners();
    await _repository.initialize();
    _isLoading = false;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  void setSelectedGroup(String group) {
    if (_selectedGroup == group) return;
    _selectedGroup = group;
    notifyListeners();
  }

  void toggleLayout() {
    _isGridView = !_isGridView;
    notifyListeners();
  }

  Future<void> saveConnection(SavedConnection connection) async {
    await _repository.upsertConnection(connection);
    notifyListeners();
  }

  Future<void> deleteConnection(String id) async {
    await _repository.deleteConnection(id);
    if (_selectedGroup != 'Tất cả' && !groups.contains(_selectedGroup)) {
      _selectedGroup = 'Tất cả';
    }
    notifyListeners();
  }

  Future<void> duplicateConnection(SavedConnection source) async {
    final copy = source.copyWith(
      id: 'conn-${DateTime.now().millisecondsSinceEpoch}',
      name: '${source.name} (Bản sao)',
      clearLastConnectedAt: true,
      clearThumbnailPath: true,
    );
    await _repository.upsertConnection(copy);
    notifyListeners();
  }

  Future<void> markConnected(
    String id, {
    Uint8List? previewPng,
  }) async {
    await _repository.markConnected(id, previewPng: previewPng);
    notifyListeners();
  }

  Future<void> updateSettings(AppSettings next) async {
    await _repository.updateSettings(next);
    notifyListeners();
  }

  /// Parses Quick Connect / RealVNC-style address input into a [SavedConnection]:
  /// - `demo` -> built-in Demo RFB Server
  /// - 9-digit Relay ID (`482-915-307` or `482915307`) -> Relay Internet mode
  /// - `host::port` (RealVNC double-colon exact TCP port, e.g. `192.0.2.1::80`)
  /// - `host:display` (`< 100` -> `5900 + display`) or `host:port` (`>= 100`)
  /// - `host` -> Direct IP/LAN on default port 5900
  SavedConnection? parseQuickConnect(
    String rawInput, {
    String? customName,
    String group = 'Chung',
  }) {
    final text = rawInput.trim();
    if (text.isEmpty) return null;
    final cleanCustomName = customName?.trim() ?? '';

    if (text.toLowerCase() == 'demo') {
      return SavedConnection(
        id: 'demo-local-rfb',
        name: cleanCustomName.isNotEmpty
            ? cleanCustomName
            : 'Máy tính mô phỏng (Demo RFB)',
        group: 'Dùng thử',
        mode: ConnectionMode.demo,
        host: '127.0.0.1',
        port: 5900,
        password: 'demo',
        quality: settings.defaultQuality,
      );
    }

    // Check if it's a 9-digit Relay Room ID (with optional dashes/spaces)
    final digitsOnly = text.replaceAll(RegExp(r'[\s-]'), '');
    if (RegExp(r'^\d{9}$').hasMatch(digitsOnly)) {
      return SavedConnection(
        id: 'conn-relay-$digitsOnly-${DateTime.now().millisecondsSinceEpoch}',
        name: cleanCustomName.isNotEmpty ? cleanCustomName : 'Relay $digitsOnly',
        group: group == 'Chung' ? 'Relay Internet' : group,
        mode: ConnectionMode.relay,
        relayServerUrl: settings.defaultRelayUrl,
        relayRoomId: digitsOnly,
        quality: settings.defaultQuality,
      );
    }

    // Direct IP / Hostname with RealVNC `::port`, `:display`, or `:port`
    var host = text;
    var port = 5900;
    final doubleColonIdx = text.lastIndexOf('::');
    if (doubleColonIdx > 0) {
      final maybePort = int.tryParse(text.substring(doubleColonIdx + 2).trim());
      if (maybePort != null && maybePort >= 1 && maybePort <= 65535) {
        host = text.substring(0, doubleColonIdx).trim();
        port = maybePort;
      }
    } else {
      final colonIdx = text.lastIndexOf(':');
      if (colonIdx > 0 && !text.contains(']')) {
        final maybePort = int.tryParse(text.substring(colonIdx + 1).trim());
        if (maybePort != null && maybePort >= 0 && maybePort <= 65535) {
          host = text.substring(0, colonIdx).trim();
          port = maybePort < 100 ? (5900 + maybePort) : maybePort;
        }
      }
    }

    if (host.isEmpty) return null;

    return SavedConnection(
      id: 'conn-${host}_${port}_${DateTime.now().millisecondsSinceEpoch}',
      name: cleanCustomName.isNotEmpty
          ? cleanCustomName
          : (port == 5900 ? host : '$host::$port'),
      group: group,
      mode: ConnectionMode.direct,
      host: host,
      port: port,
      quality: settings.defaultQuality,
    );
  }
}
