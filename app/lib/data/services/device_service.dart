import 'package:flutter/services.dart';

/// Android features Flutter does not cover. Every call is a no-op on
/// platforms without the native side.
abstract final class DeviceService {
  static const MethodChannel _channel = MethodChannel('hp_viewer/device');

  /// Keeps the screen from turning off while watching a remote computer.
  static Future<void> setKeepAwake(bool on) => _call<void>('keepAwake', on);

  /// Saves a picture to the photo gallery. Returns the album name, or null
  /// when it could not be saved there.
  static Future<String?> saveToGallery(String fileName, Uint8List png) =>
      _call<String>('saveToGallery', <String, Object>{
        'name': fileName,
        'bytes': png,
      });

  static Future<T?> _call<T>(String method, Object argument) async {
    try {
      return await _channel.invokeMethod<T>(method, argument);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
