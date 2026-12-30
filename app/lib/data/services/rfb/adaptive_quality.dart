import '../../../domain/models/connection_models.dart';

/// Picks the colour depth for [QualityPreset.auto] from measured throughput.
///
/// Starts at full colour and only falls back to 16-bit when the link proves
/// too slow. The gap between the two thresholds stops it from flip-flopping.
class AdaptiveQuality {
  static const double slowMbps = 3;
  static const double fastMbps = 8;
  static const int _minSampleBytes = 192 * 1024;

  QualityPreset _level = QualityPreset.high;
  int _bytes = 0;
  int _waitedMicros = 0;

  /// Colour depth to use right now: [QualityPreset.high] or `medium`.
  QualityPreset get level => _level;

  /// Feeds one framebuffer update. [waitedMicros] is the time spent waiting
  /// for the network while reading it, not the time spent decoding.
  /// Returns the new level when it changes, otherwise null.
  QualityPreset? addSample({required int bytes, required int waitedMicros}) {
    // Tiny updates say nothing about bandwidth.
    if (bytes < 8 * 1024) return null;
    _bytes += bytes;
    _waitedMicros += waitedMicros;
    if (_bytes < _minSampleBytes) return null;

    final mbps =
        _waitedMicros <= 0 ? double.infinity : _bytes * 8 / _waitedMicros;
    _bytes = 0;
    _waitedMicros = 0;

    final next = switch (_level) {
      QualityPreset.high when mbps < slowMbps => QualityPreset.medium,
      QualityPreset.medium when mbps > fastMbps => QualityPreset.high,
      _ => _level,
    };
    if (next == _level) return null;
    _level = next;
    return next;
  }

  void reset() {
    _level = QualityPreset.high;
    _bytes = 0;
    _waitedMicros = 0;
  }
}
