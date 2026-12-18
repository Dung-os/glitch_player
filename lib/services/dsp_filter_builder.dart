import '../models/dsp_profile.dart';

/// Pure builder translating DSP Studio parameters into a `libmpv` `af`
/// `lavfi=[...]` audio filter graph.
abstract final class DspFilterBuilder {
  static const double minSpeed = 0.5;
  static const double maxSpeed = 2.0;

  static const double _bandActiveThresholdDb = 0.05;
  static const double _reverbActiveThreshold = 0.01;

  /// Builds a valid `libmpv` `lavfi=[...]` audio filter chain combining active
  /// 10-band EQ stages, spatial panning (`apulsator`), and echo/reverb (`aecho`).
  ///
  /// Returns `''` when [enabled] is `false` or when no DSP stages are active.
  static String buildAudioFilter({
    required bool enabled,
    required List<double> bands,
    required SpatialMode spatialMode,
    required double reverbAmount,
  }) {
    if (!enabled) return '';

    final List<String> stages = <String>[];

    final int count = bands.length < kDspBandFrequencies.length
        ? bands.length
        : kDspBandFrequencies.length;
    for (int i = 0; i < count; i++) {
      final double raw = bands[i];
      if (!raw.isFinite) continue;
      final double gain = raw.clamp(kDspMinGainDb, kDspMaxGainDb).toDouble();
      if (gain.abs() < _bandActiveThresholdDb) continue;
      stages.add(
        'equalizer=f=${kDspBandFrequencies[i]}:width_type=o:w=1.0:g=${gain.toStringAsFixed(2)}',
      );
    }

    switch (spatialMode) {
      case SpatialMode.normal:
        break;
      case SpatialMode.spatial8d:
        stages.add('apulsator=hz=0.125:amount=0.85');
      case SpatialMode.spatial16d:
        stages.add('apulsator=hz=0.25:amount=0.95');
    }

    final double amount = reverbAmount.isFinite
        ? reverbAmount.clamp(0.0, 1.0).toDouble()
        : 0.0;
    if (amount > _reverbActiveThreshold) {
      final int delayMs = (35.0 + amount * (110.0 - 35.0)).round();
      final double decay = 0.15 + amount * (0.62 - 0.15);
      stages.add('aecho=0.8:0.88:$delayMs:${decay.toStringAsFixed(2)}');
    }

    if (stages.isEmpty) return '';
    return 'lavfi=[${stages.join(',')}]';
  }

  /// Clamps playback [speed] to `[0.5, 2.0]` (falling back to `1.0` on NaN/Inf).
  static double effectiveSpeed(double speed) {
    if (!speed.isFinite) return 1.0;
    return speed.clamp(minSpeed, maxSpeed).toDouble();
  }
}
