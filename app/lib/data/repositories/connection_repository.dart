import 'dart:io';
import 'dart:typed_data';

import '../../domain/models/connection_models.dart';
import '../services/storage_service.dart';

/// Repository acting as the single source of truth for Address Book & Settings.
class ConnectionRepository {
  ConnectionRepository({required StorageService storageService})
      : _storageService = storageService;

  final StorageService _storageService;

  List<SavedConnection> _connections = <SavedConnection>[];
  AppSettings _settings = const AppSettings();
  bool _initialized = false;

  List<SavedConnection> get connections =>
      List<SavedConnection>.unmodifiable(_connections);
  AppSettings get settings => _settings;

  Future<void> initialize() async {
    if (_initialized) return;
    _connections = List<SavedConnection>.from(
      await _storageService.loadConnections(),
    );
    _settings = await _storageService.loadSettings();
    _initialized = true;
  }

  Future<void> upsertConnection(SavedConnection connection) async {
    final idx = _connections.indexWhere((c) => c.id == connection.id);
    if (idx >= 0) {
      _connections[idx] = connection;
    } else {
      _connections.insert(0, connection);
    }
    await _storageService.saveConnections(_connections);
  }

  Future<void> deleteConnection(String id) async {
    _connections.removeWhere((c) => c.id == id);
    await _storageService.saveConnections(_connections);
  }

  Future<void> markConnected(
    String id, {
    Uint8List? previewPng,
  }) async {
    final idx = _connections.indexWhere((c) => c.id == id);
    if (idx < 0) return;

    String? thumbPath = _connections[idx].thumbnailPath;
    if (previewPng != null && previewPng.isNotEmpty) {
      thumbPath = await _storageService.saveThumbnail(id, previewPng) ?? thumbPath;
    }
    _connections[idx] = _connections[idx].copyWith(
      lastConnectedAt: DateTime.now(),
      thumbnailPath: thumbPath,
    );
    await _storageService.saveConnections(_connections);
  }

  Future<File?> saveScreenshot(String connectionName, Uint8List pngBytes) {
    return _storageService.saveScreenshot(connectionName, pngBytes);
  }

  Future<void> updateSettings(AppSettings next) async {
    _settings = next;
    await _storageService.saveSettings(next);
  }
}
