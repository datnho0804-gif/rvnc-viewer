import '../connection_address.dart';

/// Connection transport mode for a remote desktop entry.
enum ConnectionMode {
  /// Direct TCP VNC/RFB connection over LAN or public IP:port.
  direct,

  /// Internet tunnel via RVNC Relay Server + Host Agent (no port forwarding).
  relay,

  /// Built-in local loopback RFB demo server for instant testing.
  demo;

  String get label => switch (this) {
        ConnectionMode.direct => 'Trực tiếp',
        ConnectionMode.relay => 'Qua Relay',
        ConnectionMode.demo => 'Dùng thử',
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
        QualityPreset.high => 'Cao nhất',
        QualityPreset.medium => 'Vừa',
        QualityPreset.low => 'Tiết kiệm',
      };

  String get description => switch (this) {
        QualityPreset.auto => 'Màu đầy đủ 32-bit, chỉ giảm xuống 16-bit khi mạng quá chậm',
        QualityPreset.high => 'Luôn giữ màu đầy đủ 32-bit',
        QualityPreset.medium => 'Màu 16-bit, tốn khoảng nửa dữ liệu so với cao nhất',
        QualityPreset.low => 'Màu 8-bit, dành cho mạng rất yếu',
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
        InputMode.touchpad => 'Bàn di chuột',
        InputMode.directTouch => 'Chạm trực tiếp',
      };

  String get hint => switch (this) {
        InputMode.touchpad =>
          'Vuốt để di con trỏ như bàn di chuột trên laptop',
        InputMode.directTouch =>
          'Chạm đâu nhấp đó, như màn hình cảm ứng',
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
        ScalingMode.actualSize => 'Điểm ảnh 1:1',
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
        ConnectionMode.direct => ConnectionAddress.formatHost(host, port),
        ConnectionMode.relay =>
          'Relay ${ConnectionAddress.formatRelayCode(relayRoomId)}',
        ConnectionMode.demo => 'Không cần mạng',
      };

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
}

/// Global application preferences persisted in local storage.
class AppSettings {
  const AppSettings({
    this.defaultRelayUrl = '',
    this.defaultInputMode = InputMode.touchpad,
    this.defaultQuality = QualityPreset.auto,
    this.autoSyncClipboard = true,
    this.themeModeIndex = 0, // 0: system, 1: light, 2: dark
    this.touchpadSensitivity = 1.35,
    this.listLayout = false,
  });

  /// Placeholder that versions up to 1.0.2 saved as if it were a real server.
  static const String _oldPlaceholderRelay = 'wss://relay.example.com/ws';

  /// Empty until the user sets up a relay server.
  final String defaultRelayUrl;
  final InputMode defaultInputMode;
  final QualityPreset defaultQuality;
  final bool autoSyncClipboard;
  final int themeModeIndex;
  final double touchpadSensitivity;

  /// Whether the home screen shows computers as rows instead of screens.
  final bool listLayout;

  AppSettings copyWith({
    String? defaultRelayUrl,
    InputMode? defaultInputMode,
    QualityPreset? defaultQuality,
    bool? autoSyncClipboard,
    int? themeModeIndex,
    double? touchpadSensitivity,
    bool? listLayout,
  }) {
    return AppSettings(
      defaultRelayUrl: defaultRelayUrl ?? this.defaultRelayUrl,
      defaultInputMode: defaultInputMode ?? this.defaultInputMode,
      defaultQuality: defaultQuality ?? this.defaultQuality,
      autoSyncClipboard: autoSyncClipboard ?? this.autoSyncClipboard,
      themeModeIndex: themeModeIndex ?? this.themeModeIndex,
      touchpadSensitivity: touchpadSensitivity ?? this.touchpadSensitivity,
      listLayout: listLayout ?? this.listLayout,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'defaultRelayUrl': defaultRelayUrl,
        'defaultInputMode': defaultInputMode.name,
        'defaultQuality': defaultQuality.name,
        'autoSyncClipboard': autoSyncClipboard,
        'themeModeIndex': themeModeIndex,
        'touchpadSensitivity': touchpadSensitivity,
        'listLayout': listLayout,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final relayUrl = (json['defaultRelayUrl'] as String?) ?? '';
    return AppSettings(
      defaultRelayUrl: relayUrl == _oldPlaceholderRelay ? '' : relayUrl,
      defaultInputMode: InputMode.fromName(json['defaultInputMode'] as String?),
      defaultQuality: QualityPreset.fromName(json['defaultQuality'] as String?),
      autoSyncClipboard: (json['autoSyncClipboard'] as bool?) ?? true,
      themeModeIndex: (json['themeModeIndex'] as num?)?.toInt() ?? 0,
      touchpadSensitivity:
          (json['touchpadSensitivity'] as num?)?.toDouble() ?? 1.35,
      listLayout: (json['listLayout'] as bool?) ?? false,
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
    this.canResizeDesktop = false,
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

  /// Whether the remote machine can change its resolution on request.
  final bool canResizeDesktop;

  String get formattedBandwidth {
    if (bytesPerSecond >= 1024 * 1024) {
      return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    if (bytesPerSecond >= 1024) {
      return '${(bytesPerSecond / 1024).toStringAsFixed(0)} KB/s';
    }
    return '$bytesPerSecond B/s';
  }

  String get latencyText => latencyMs < 1 ? '< 1 ms' : '$latencyMs ms';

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
    bool? canResizeDesktop,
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
      canResizeDesktop: canResizeDesktop ?? this.canResizeDesktop,
    );
  }
}
