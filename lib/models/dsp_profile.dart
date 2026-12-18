import 'package:flutter/foundation.dart';

/// Standard 10-band center frequencies (Hz) for the DSP equalizer.
const List<int> kDspBandFrequencies = <int>[
  31,
  62,
  125,
  250,
  500,
  1000,
  2000,
  4000,
  8000,
  16000,
];

/// Compact frequency labels matching [kDspBandFrequencies].
const List<String> kDspBandLabels = <String>[
  '31',
  '62',
  '125',
  '250',
  '500',
  '1k',
  '2k',
  '4k',
  '8k',
  '16k',
];

const int kDspBandCount = 10;
const double kDspMinGainDb = -12.0;
const double kDspMaxGainDb = 12.0;

/// Spatial panning modes rendered via libavfilter `apulsator`.
enum SpatialMode { normal, spatial8d, spatial16d }

extension SpatialModeX on SpatialMode {
  String get label => switch (this) {
    SpatialMode.normal => 'ОБЫЧНЫЙ',
    SpatialMode.spatial8d => '8D',
    SpatialMode.spatial16d => '16D',
  };
}

/// Playback speed / pitch-lock presets exposed by DSP Studio.
enum SpeedPreset { slowed, normal, speedUp, nightcore, custom }

extension SpeedPresetX on SpeedPreset {
  String get label => switch (this) {
    SpeedPreset.slowed => 'SLOWED',
    SpeedPreset.normal => 'DEFAULT',
    SpeedPreset.speedUp => 'SPEED',
    SpeedPreset.nightcore => 'NIGHTCORE',
    SpeedPreset.custom => 'СВОЯ',
  };
}

/// Normalizes an arbitrary gain list to exactly [kDspBandCount] finite values
/// clamped to `[kDspMinGainDb, kDspMaxGainDb]`.
List<double> normalizeDspBands(Iterable<num> raw) {
  final List<double> result = List<double>.filled(kDspBandCount, 0.0);
  int i = 0;
  for (final num value in raw) {
    if (i >= kDspBandCount) break;
    final double asDouble = value.toDouble();
    result[i] = asDouble.isFinite
        ? asDouble.clamp(kDspMinGainDb, kDspMaxGainDb).toDouble()
        : 0.0;
    i++;
  }
  return result;
}

/// Immutable 10-band EQ profile (built-in or user-saved).
@immutable
class DspProfile {
  factory DspProfile({
    required String id,
    required String name,
    bool isBuiltIn = false,
    required List<double> bands,
  }) {
    return DspProfile._raw(
      id: id,
      name: name,
      isBuiltIn: isBuiltIn,
      bands: List<double>.unmodifiable(normalizeDspBands(bands)),
    );
  }

  const DspProfile._raw({
    required this.id,
    required this.name,
    required this.isBuiltIn,
    required this.bands,
  });

  final String id;
  final String name;
  final bool isBuiltIn;
  final List<double> bands;

  static const DspProfile flat = DspProfile._raw(
    id: 'flat',
    name: 'НЕЙТРАЛЬНЫЙ',
    isBuiltIn: true,
    bands: <double>[0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
  );

  static const DspProfile cyberBass = DspProfile._raw(
    id: 'cyber_bass',
    name: 'CYBER BASS',
    isBuiltIn: true,
    bands: <double>[6.5, 5.5, 4.0, 2.0, 0.0, -0.5, 0.5, 1.5, 2.5, 3.0],
  );

  static const DspProfile vocal = DspProfile._raw(
    id: 'vocal',
    name: 'ВОКАЛ',
    isBuiltIn: true,
    bands: <double>[-2.0, -1.5, -0.5, 1.5, 3.5, 4.5, 3.5, 2.0, 0.5, -0.5],
  );

  static const DspProfile highs = DspProfile._raw(
    id: 'highs',
    name: 'ВЫСОКИЕ',
    isBuiltIn: true,
    bands: <double>[-1.0, -0.5, 0.0, 0.0, 0.5, 1.5, 3.0, 4.5, 5.5, 6.0],
  );

  static const DspProfile nightcore = DspProfile._raw(
    id: 'nightcore',
    name: 'NIGHTCORE',
    isBuiltIn: true,
    bands: <double>[3.5, 2.5, 1.0, 0.5, 1.5, 2.5, 3.5, 4.0, 4.5, 4.0],
  );

  static const List<DspProfile> builtInPresets = <DspProfile>[
    flat,
    cyberBass,
    vocal,
    highs,
    nightcore,
  ];

  static DspProfile? builtInById(String id) {
    for (final DspProfile preset in builtInPresets) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  DspProfile copyWith({
    String? id,
    String? name,
    bool? isBuiltIn,
    List<double>? bands,
  }) {
    return DspProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      bands: bands ?? this.bands,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'isBuiltIn': isBuiltIn,
      'bands': List<double>.of(bands),
    };
  }

  factory DspProfile.fromJson(Map<String, dynamic> json) {
    final Object? rawBands = json['bands'];
    final List<num> parsedBands = <num>[];
    if (rawBands is List<dynamic>) {
      for (final Object? entry in rawBands) {
        if (entry is num) {
          parsedBands.add(entry);
        } else if (entry is String) {
          parsedBands.add(double.tryParse(entry) ?? 0.0);
        } else {
          parsedBands.add(0.0);
        }
      }
    }

    final String rawId = (json['id'] as String?)?.trim() ?? '';
    final String rawName = (json['name'] as String?)?.trim() ?? '';

    return DspProfile(
      id: rawId.isEmpty ? 'custom' : rawId,
      name: rawName.isEmpty ? 'CUSTOM' : rawName,
      isBuiltIn: json['isBuiltIn'] == true,
      bands: parsedBands.map((num n) => n.toDouble()).toList(growable: false),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DspProfile &&
        other.id == id &&
        other.name == name &&
        other.isBuiltIn == isBuiltIn &&
        listEquals(other.bands, bands);
  }

  @override
  int get hashCode => Object.hash(id, name, isBuiltIn, Object.hashAll(bands));

  @override
  String toString() =>
      'DspProfile(id: $id, name: $name, isBuiltIn: $isBuiltIn, bands: $bands)';
}
