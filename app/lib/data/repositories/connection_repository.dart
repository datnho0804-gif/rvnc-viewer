import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../domain/models/connection_models.dart';
import '../services/storage_service.dart';

/// Single source of truth for saved computers and app settings. Notifies as
/// soon as the data in memory changes, without waiting for the disk.
class ConnectionRepository extends ChangeNotifier {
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
    notifyListeners();
  }

  SavedConnection? findById(String id) {
    for (final c in _connections) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<void> upsertConnection(SavedConnection connection) async {
    final idx = _connections.indexWhere((c) => c.id == connection.id);
    if (idx >= 0) {
      _connections[idx] = connection;
    } else {
      _connections.insert(0, connection);
    }
    notifyListeners();
    await _storageService.saveConnections(_connections);
  }

  Future<void> deleteConnection(String id) async {
    final thumbnail = findById(id)?.thumbnailPath;
    _connections.removeWhere((c) => c.id == id);
    notifyListeners();
    await _storageService.saveConnections(_connections);
    if (thumbnail != null) await _storageService.deleteThumbnail(thumbnail);
  }

  Future<void> markConnected(
    String id, {
    Uint8List? previewPng,
  }) async {
    String? newThumbnail;
    if (previewPng != null && previewPng.isNotEmpty) {
      newThumbnail = await _storageService.saveThumbnail(id, previewPng);
    }
    // The list may have changed while the picture was being written.
    final current = findById(id);
    if (current == null) return;
    _connections[_connections.indexOf(current)] = current.copyWith(
      lastConnectedAt: DateTime.now(),
      thumbnailPath: newThumbnail,
    );
    notifyListeners();
    await _storageService.saveConnections(_connections);
    final old = current.thumbnailPath;
    if (newThumbnail != null && old != null && old != newThumbnail) {
      await _storageService.deleteThumbnail(old);
    }
  }

  Future<File?> saveScreenshot(String connectionName, Uint8List pngBytes) {
    return _storageService.saveScreenshot(connectionName, pngBytes);
  }

  Future<void> updateSettings(AppSettings next) async {
    _settings = next;
    notifyListeners();
    await _storageService.saveSettings(next);
  }
}
