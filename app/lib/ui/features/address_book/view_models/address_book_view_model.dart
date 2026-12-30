import 'package:flutter/foundation.dart';

import '../../../../data/repositories/connection_repository.dart';
import '../../../../domain/connection_address.dart';
import '../../../../domain/models/connection_models.dart';

/// Saved computers, search and app settings for the home screen.
class AddressBookViewModel extends ChangeNotifier {
  AddressBookViewModel({required ConnectionRepository repository})
      : _repository = repository {
    // Also picks up what a remote session changes: last use, preview, password.
    _repository.addListener(_onRepositoryChanged);
  }

  static const String allGroups = 'Tất cả';

  final ConnectionRepository _repository;

  bool _isLoading = true;
  String _searchQuery = '';
  String _selectedGroup = allGroups;

  bool get isLoading => _isLoading;
  String get searchQuery => _searchQuery;
  String get selectedGroup => _selectedGroup;
  AppSettings get settings => _repository.settings;
  List<SavedConnection> get allConnections => _repository.connections;

  /// Group names in use, or empty when there is nothing to choose between.
  List<String> get groups {
    final names = <String>{
      for (final c in allConnections)
        if (c.mode != ConnectionMode.demo && c.group.trim().isNotEmpty)
          c.group.trim(),
    };
    return names.length < 2 ? const <String>[] : <String>[allGroups, ...names];
  }

  /// The computer used last, offered as the one-tap choice.
  SavedConnection? get mostRecent {
    SavedConnection? latest;
    for (final c in allConnections) {
      final at = c.lastConnectedAt;
      if (at == null) continue;
      if (latest == null || at.isAfter(latest.lastConnectedAt!)) latest = c;
    }
    return latest;
  }

  /// Computers matching the search box and the chosen group, last used first.
  List<SavedConnection> get filteredConnections {
    final q = _searchQuery.trim().toLowerCase();
    final result = allConnections.where((c) {
      if (_selectedGroup != allGroups && c.group.trim() != _selectedGroup) {
        return false;
      }
      return q.isEmpty ||
          <String>[c.name, c.displayTarget, c.relayRoomId, c.group, c.notes]
              .any((field) => field.toLowerCase().contains(q));
    }).toList();
    final order = <String, int>{
      for (final (i, c) in allConnections.indexed) c.id: i,
    };
    result.sort((a, b) {
      final at = a.lastConnectedAt;
      final bt = b.lastConnectedAt;
      if (at != null && bt != null) return bt.compareTo(at);
      if (at != null) return -1;
      if (bt != null) return 1;
      return order[a.id]!.compareTo(order[b.id]!);
    });
    return result;
  }

  /// What the search box text would connect to, if it reads as an address.
  ConnectionAddress? get typedAddress =>
      ConnectionAddress.tryParse(_searchQuery);

  Future<void> load() async {
    await _repository.initialize();
    _isLoading = false;
    notifyListeners();
  }

  void _onRepositoryChanged() {
    if (_selectedGroup != allGroups && !groups.contains(_selectedGroup)) {
      _selectedGroup = allGroups;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _repository.removeListener(_onRepositoryChanged);
    super.dispose();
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

  Future<void> saveConnection(SavedConnection connection) =>
      _repository.upsertConnection(connection);

  Future<void> deleteConnection(String id) => _repository.deleteConnection(id);

  Future<void> duplicateConnection(SavedConnection source) =>
      _repository.upsertConnection(
        source.copyWith(
          id: newId(),
          name: '${source.name} (bản sao)',
          clearLastConnectedAt: true,
          clearThumbnailPath: true,
        ),
      );

  Future<void> updateSettings(AppSettings next) =>
      _repository.updateSettings(next);

  static String newId() => 'conn-${DateTime.now().microsecondsSinceEpoch}';

  /// Finds the saved computer at [address], or describes a new one. A new one
  /// is only saved once it has connected successfully, so typos never pile up.
  SavedConnection connectionFor(ConnectionAddress address, {String name = ''}) {
    for (final c in allConnections) {
      if (address.matches(c)) return c;
    }
    final cleanName = name.trim();
    return SavedConnection(
      id: address.mode == ConnectionMode.demo ? 'demo-local-rfb' : newId(),
      name: cleanName.isNotEmpty
          ? cleanName
          : switch (address.mode) {
              ConnectionMode.demo => 'Máy tính dùng thử',
              ConnectionMode.relay => 'Máy ${address.label}',
              ConnectionMode.direct => address.label,
            },
      group: address.mode == ConnectionMode.demo ? 'Dùng thử' : 'Chung',
      mode: address.mode,
      host: address.host,
      port: address.port,
      relayRoomId: address.relayRoomId,
      relayServerUrl: address.mode == ConnectionMode.relay
          ? settings.defaultRelayUrl
          : '',
      password: address.mode == ConnectionMode.demo ? 'demo' : '',
      quality: settings.defaultQuality,
    );
  }
}
