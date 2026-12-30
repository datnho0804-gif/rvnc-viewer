import 'dart:convert';

/// Connection transport mode for a remote desktop entry.
enum ConnectionMode {
  /// Direct TCP VNC/RFB connection over LAN or public IP:port.
  direct,

  /// Internet tunnel via RVNC Relay Server + Host Agent (no port forwarding).
  relay,

  /// Built-in local loopback RFB demo server for instant testing.
  demo;

  String get label => switch (this) {
        ConnectionMode.direct => 'Trực tiếp (IP/LAN)',
        ConnectionMode.relay => 'Relay (Internet)',
        ConnectionMode.demo => 'Mô phỏng (Demo)',
      };

  String get shortBadge => switch (this) {
        ConnectionMode.direct => 'LAN',
        ConnectionMode.relay => 'RELAY',
        ConnectionMode.demo => 'DEMO',
      };

  static ConnectionMode fromName(String? value) {
    return ConnectionMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ConnectionMode.direct,
    );
  }
}

/// Image quality & color depth preset negotiated via RFB SetPixelFormat.
enum QualityPreset {
  auto,
  high,
  medium,
  low;

  String get label => switch (this) {
        QualityPreset.auto => 'Tự động',
        QualityPreset.high => 'Cao (32-bit)',
        QualityPreset.medium => 'Trung bình (16-bit)',
        QualityPreset.low => 'Tiết kiệm (8-bit)',
      };

  String get description => switch (this) {
        QualityPreset.auto => 'Cân bằng độ nét và tốc độ theo băng thông thực tế',
        QualityPreset.high => 'Màu chuẩn 32-bit sắc nét, phù hợp mạng LAN/Wi-Fi mạnh',
        QualityPreset.medium => 'Màu 16-bit RGB565, giảm ~50% lưu lượng mạng',
        QualityPreset.low => 'Màu 8-bit RGB332, mượt ngay cả trên 4G/Relay chậm',
      };

  static QualityPreset fromName(String? value) {
    return QualityPreset.values.firstWhere(
      (e) => e.name == value,
      orElse: () => QualityPreset.auto,
    );
  }
}

/// Touch interaction style inside the remote desktop canvas.
enum InputMode {
  touchpad,
  directTouch;

  String get label => switch (this) {
        InputMode.touchpad => 'Bàn di chuột (Touchpad)',
        InputMode.directTouch => 'Chạm trực tiếp',
      };

  String get hint => switch (this) {
        InputMode.touchpad =>
          'Vuốt để di con trỏ • Chạm 1 ngón: chuột trái • 2 ngón: chuột phải • Kéo 2 ngón: cuộn',
        InputMode.directTouch =>
          'Chạm trực tiếp vào vị trí trên màn hình • Chụm 2 ngón để thu phóng',
      };

  static InputMode fromName(String? value) {
    return InputMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => InputMode.touchpad,
    );
  }
}

/// Viewport scaling mode for the remote desktop screen.
enum ScalingMode {
  fit,
  actualSize,
  fill;

  String get label => switch (this) {
        ScalingMode.fit => 'Vừa màn hình',
        ScalingMode.actualSize => 'Tỷ lệ 1:1',
        ScalingMode.fill => 'Lấp đầy',
      };

  static ScalingMode fromName(String? value) {
    return ScalingMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ScalingMode.fit,
    );
  }
}

/// A saved remote computer entry in the Address Book.
class SavedConnection {
  const SavedConnection({
    required this.id,
    required this.name,
    this.group = 'Chung',
    this.mode = ConnectionMode.direct,
    this.host = '',
    this.port = 5900,
    this.relayServerUrl = '',
    this.relayRoomId = '',
    this.relayAccessCode = '',
    this.password = '',
    this.savePassword = true,
    this.viewOnly = false,
    this.quality = QualityPreset.auto,
    this.lastConnectedAt,
    this.thumbnailPath,
    this.notes = '',
  });

  final String id;
  final String name;
  final String group;
  final ConnectionMode mode;
  final String host;
  final int port;
  final String relayServerUrl;
  final String relayRoomId;
  final String relayAccessCode;
  final String password;
  final bool savePassword;
  final bool viewOnly;
  final QualityPreset quality;
  final DateTime? lastConnectedAt;
  final String? thumbnailPath;
  final String notes;

  /// Human-readable target subtitle shown on address book cards.
  String get displayTarget => switch (mode) {
        ConnectionMode.direct => port == 5900 ? host : '$host::$port',
        ConnectionMode.relay =>
          'ID ${_formatRoomId(relayRoomId)}${relayServerUrl.isNotEmpty ? ' • ${_hostFromUrl(relayServerUrl)}' : ''}',
        ConnectionMode.demo => '127.0.0.1 (Máy chủ RFB mô phỏng nội bộ)',
      };

  static String _formatRoomId(String raw) {
    final clean = raw.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    if (clean.length == 9) {
      return '${clean.substring(0, 3)}-${clean.substring(3, 6)}-${clean.substring(6)}';
    }
    return raw.isEmpty ? 'Chưa đặt ID' : raw;
  }

  static String _hostFromUrl(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.host.isNotEmpty ? uri.host : url;
    } catch (_) {
      return url;
    }
  }

  SavedConnection copyWith({
    String? id,
    String? name,
    String? group,
    ConnectionMode? mode,
    String? host,
    int? port,
    String? relayServerUrl,
    String? relayRoomId,
    String? relayAccessCode,
    String? password,
    bool? savePassword,
    bool? viewOnly,
    QualityPreset? quality,
    DateTime? lastConnectedAt,
    bool clearLastConnectedAt = false,
    String? thumbnailPath,
    bool clearThumbnailPath = false,
    String? notes,
  }) {
    return SavedConnection(
      id: id ?? this.id,
      name: name ?? this.name,
      group: group ?? this.group,
      mode: mode ?? this.mode,
      host: host ?? this.host,
      port: port ?? this.port,
      relayServerUrl: relayServerUrl ?? this.relayServerUrl,
      relayRoomId: relayRoomId ?? this.relayRoomId,
      relayAccessCode: relayAccessCode ?? this.relayAccessCode,
      password: password ?? this.password,
      savePassword: savePassword ?? this.savePassword,
      viewOnly: viewOnly ?? this.viewOnly,
      quality: quality ?? this.quality,
      lastConnectedAt: clearLastConnectedAt
          ? null
          : (lastConnectedAt ?? this.lastConnectedAt),
      thumbnailPath: clearThumbnailPath
          ? null
          : (thumbnailPath ?? this.thumbnailPath),
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'group': group,
      'mode': mode.name,
      'host': host,
      'port': port,
      'relayServerUrl': relayServerUrl,
      'relayRoomId': relayRoomId,
      'relayAccessCode': relayAccessCode,
      'password': savePassword ? password : '',
      'savePassword': savePassword,
      'viewOnly': viewOnly,
      'quality': quality.name,
      'lastConnectedAt': lastConnectedAt?.toIso8601String(),
      'thumbnailPath': thumbnailPath,
      'notes': notes,
    };
  }

  factory SavedConnection.fromJson(Map<String, dynamic> json) {
    return SavedConnection(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Máy không tên',
      group: (json['group'] as String?) ?? 'Chung',
      mode: ConnectionMode.fromName(json['mode'] as String?),
      host: (json['host'] as String?) ?? '',
      port: (json['port'] as num?)?.toInt() ?? 5900,
      relayServerUrl: (json['relayServerUrl'] as String?) ?? '',
      relayRoomId: (json['relayRoomId'] as String?) ?? '',
      relayAccessCode: (json['relayAccessCode'] as String?) ?? '',
      password: (json['password'] as String?) ?? '',
      savePassword: (json['savePassword'] as bool?) ?? true,
      viewOnly: (json['viewOnly'] as bool?) ?? false,
      quality: QualityPreset.fromName(json['quality'] as String?),
      lastConnectedAt: json['lastConnectedAt'] != null
          ? DateTime.tryParse(json['lastConnectedAt'] as String)
          : null,
      thumbnailPath: json['thumbnailPath'] as String?,
      notes: (json['notes'] as String?) ?? '',
    );
  }

  String toJsonString() => jsonEncode(toJson());
}

/// Global application preferences persisted in local storage.
class AppSettings {
  const AppSettings({
    this.defaultRelayUrl = 'wss://relay.example.com/ws',
    this.defaultInputMode = InputMode.touchpad,
    this.defaultQuality = QualityPreset.auto,
    this.autoSyncClipboard = true,
    this.themeModeIndex = 0, // 0: system, 1: light, 2: dark
    this.touchpadSensitivity = 1.35,
  });

  final String defaultRelayUrl;
  final InputMode defaultInputMode;
  final QualityPreset defaultQuality;
  final bool autoSyncClipboard;
  final int themeModeIndex;
  final double touchpadSensitivity;

  AppSettings copyWith({
    String? defaultRelayUrl,
    InputMode? defaultInputMode,
    QualityPreset? defaultQuality,
    bool? autoSyncClipboard,
    int? themeModeIndex,
    double? touchpadSensitivity,
  }) {
    return AppSettings(
      defaultRelayUrl: defaultRelayUrl ?? this.defaultRelayUrl,
      defaultInputMode: defaultInputMode ?? this.defaultInputMode,
      defaultQuality: defaultQuality ?? this.defaultQuality,
      autoSyncClipboard: autoSyncClipboard ?? this.autoSyncClipboard,
      themeModeIndex: themeModeIndex ?? this.themeModeIndex,
      touchpadSensitivity: touchpadSensitivity ?? this.touchpadSensitivity,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'defaultRelayUrl': defaultRelayUrl,
        'defaultInputMode': defaultInputMode.name,
        'defaultQuality': defaultQuality.name,
        'autoSyncClipboard': autoSyncClipboard,
        'themeModeIndex': themeModeIndex,
        'touchpadSensitivity': touchpadSensitivity,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      defaultRelayUrl:
          (json['defaultRelayUrl'] as String?) ?? 'wss://relay.example.com/ws',
      defaultInputMode: InputMode.fromName(json['defaultInputMode'] as String?),
      defaultQuality: QualityPreset.fromName(json['defaultQuality'] as String?),
      autoSyncClipboard: (json['autoSyncClipboard'] as bool?) ?? true,
      themeModeIndex: (json['themeModeIndex'] as num?)?.toInt() ?? 0,
      touchpadSensitivity:
          (json['touchpadSensitivity'] as num?)?.toDouble() ?? 1.35,
    );
  }
}

/// Live telemetry snapshot for an active remote desktop session.
class VncSessionStats {
  const VncSessionStats({
    this.width = 0,
    this.height = 0,
    this.fps = 0,
    this.latencyMs = 0,
    this.bytesReceived = 0,
    this.bytesPerSecond = 0,
    this.desktopName = '',
    this.protocolVersion = '',
    this.bitsPerPixel = 32,
  });

  final int width;
  final int height;
  final double fps;
  final int latencyMs;
  final int bytesReceived;
  final int bytesPerSecond;
  final String desktopName;
  final String protocolVersion;
  final int bitsPerPixel;

  String get formattedBandwidth {
    if (bytesPerSecond >= 1024 * 1024) {
      return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    if (bytesPerSecond >= 1024) {
      return '${(bytesPerSecond / 1024).toStringAsFixed(0)} KB/s';
    }
    return '$bytesPerSecond B/s';
  }

  VncSessionStats copyWith({
    int? width,
    int? height,
    double? fps,
    int? latencyMs,
    int? bytesReceived,
    int? bytesPerSecond,
    String? desktopName,
    String? protocolVersion,
    int? bitsPerPixel,
  }) {
    return VncSessionStats(
      width: width ?? this.width,
      height: height ?? this.height,
      fps: fps ?? this.fps,
      latencyMs: latencyMs ?? this.latencyMs,
      bytesReceived: bytesReceived ?? this.bytesReceived,
      bytesPerSecond: bytesPerSecond ?? this.bytesPerSecond,
      desktopName: desktopName ?? this.desktopName,
      protocolVersion: protocolVersion ?? this.protocolVersion,
      bitsPerPixel: bitsPerPixel ?? this.bitsPerPixel,
    );
  }
}
