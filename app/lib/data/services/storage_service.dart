import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/connection_models.dart';

/// Persists saved VNC connections, app preferences, preview thumbnails,
/// and captured remote screenshots on local storage.
class StorageService {
  static const String _connectionsKey = 'rvnc_saved_connections_v1';
  static const String _settingsKey = 'rvnc_app_settings_v1';

  Future<List<SavedConnection>> loadConnections() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_connectionsKey);
    if (raw == null || raw.isEmpty) {
      return _seedDefaultConnections();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(SavedConnection.fromJson)
            .toList();
      }
    } catch (_) {}
    return _seedDefaultConnections();
  }

  Future<void> saveConnections(List<SavedConnection> connections) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(connections.map((c) => c.toJson()).toList());
    await prefs.setString(_connectionsKey, encoded);
  }

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppSettings.fromJson(decoded);
      }
    } catch (_) {}
    return const AppSettings();
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  /// Saves the preview shown on the home screen and returns its path.
  ///
  /// Each save uses a new file name, because Flutter caches images by path and
  /// would otherwise keep showing the previous picture.
  Future<String?> saveThumbnail(String connectionId, Uint8List pngBytes) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final thumbDir = Directory('${dir.path}/thumbnails');
      await thumbDir.create(recursive: true);
      final safeId = connectionId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final file = File('${thumbDir.path}/thumb_${safeId}_$stamp.png');
      await file.writeAsBytes(pngBytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteThumbnail(String path) async {
    try {
      await File(path).delete();
    } catch (_) {}
  }

  /// Fallback for devices where the screenshot cannot go to the photo gallery.
  Future<File?> saveScreenshot(String connectionName, Uint8List pngBytes) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final shotDir = Directory('${dir.path}/screenshots');
      if (!shotDir.existsSync()) {
        shotDir.createSync(recursive: true);
      }
      final safeName = connectionName
          .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
          .toLowerCase();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final file = File('${shotDir.path}/hp_viewer_${safeName}_$ts.png');
      await file.writeAsBytes(pngBytes, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  List<SavedConnection> _seedDefaultConnections() {
    return <SavedConnection>[
      const SavedConnection(
        id: 'demo-local-rfb',
        name: 'Máy tính dùng thử',
        group: 'Dùng thử',
        mode: ConnectionMode.demo,
        host: '127.0.0.1',
        port: 5900,
        password: 'demo',
        savePassword: true,
      ),
    ];
  }
}
