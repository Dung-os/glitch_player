import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/dsp_profile.dart';
import 'dsp_filter_builder.dart';

/// Persistent singleton controller for DSP Studio settings: 10-band EQ,
/// custom user profiles, playback speed / pitch lock, spatial audio, and reverb.
class DspSettingsController extends ChangeNotifier {
  DspSettingsController._();

  static final DspSettingsController instance = DspSettingsController._();

  static const String _kEnabled = 'dsp.enabled';
  static const String _kActiveProfileId = 'dsp.active_profile_id';
  static const String _kBands = 'dsp.bands';
  static const String _kCustomProfiles = 'dsp.custom_profiles';
  static const String _kPlaybackSpeed = 'dsp.playback_speed';
  static const String _kPreservePitch = 'dsp.preserve_pitch';
  static const String _kSpatialMode = 'dsp.spatial_mode';
  static const String _kReverbAmount = 'dsp.reverb_amount';

  static const double _speedEpsilon = 0.005;

  SharedPreferences? _prefs;
  Future<void>? _loading;
  bool _isLoaded = false;

  bool _enabled = true;
  String _activeProfileId = DspProfile.flat.id;
  List<double> _bands = List<double>.filled(kDspBandCount, 0.0);
  List<DspProfile> _customProfiles = <DspProfile>[];
  double _playbackSpeed = 1.0;
  bool _preservePitch = true;
  SpatialMode _spatialMode = SpatialMode.normal;
  double _reverbAmount = 0.0;

  bool get isLoaded => _isLoaded;
  bool get enabled => _enabled;
  String get activeProfileId => _activeProfileId;
  List<double> get bands => List<double>.unmodifiable(_bands);
  List<DspProfile> get customProfiles =>
      List<DspProfile>.unmodifiable(_customProfiles);
  List<DspProfile> get allProfiles => List<DspProfile>.unmodifiable(
    <DspProfile>[...DspProfile.builtInPresets, ..._customProfiles],
  );
  double get playbackSpeed => _playbackSpeed;
  bool get preservePitch => _preservePitch;
  SpatialMode get spatialMode => _spatialMode;
  double get reverbAmount => _reverbAmount;

  /// Resolves the active [SpeedPreset] from [playbackSpeed] and [preservePitch].
  SpeedPreset get currentSpeedPreset {
    if ((_playbackSpeed - 0.85).abs() < _speedEpsilon && !_preservePitch) {
      return SpeedPreset.slowed;
    }
    if ((_playbackSpeed - 1.0).abs() < _speedEpsilon && _preservePitch) {
      return SpeedPreset.normal;
    }
    if ((_playbackSpeed - 1.2).abs() < _speedEpsilon && _preservePitch) {
      return SpeedPreset.speedUp;
    }
    if ((_playbackSpeed - 1.25).abs() < _speedEpsilon && !_preservePitch) {
      return SpeedPreset.nightcore;
    }
    return SpeedPreset.custom;
  }

  /// Finds the currently active [DspProfile], or `null` when manually edited.
  DspProfile? get activeProfile {
    final DspProfile? builtIn = DspProfile.builtInById(_activeProfileId);
    if (builtIn != null) return builtIn;
    for (final DspProfile profile in _customProfiles) {
      if (profile.id == _activeProfileId) return profile;
    }
    return null;
  }

  /// True when any audio shaping parameter deviates from stock flat 1.0x output.
  bool get hasActiveEffects {
    if (!_enabled) return false;
    if (_spatialMode != SpatialMode.normal) return true;
    if (_reverbAmount > 0.01) return true;
    if ((_playbackSpeed - 1.0).abs() >= _speedEpsilon || !_preservePitch) {
      return true;
    }
    for (final double db in _bands) {
      if (db.abs() >= 0.05) return true;
    }
    return false;
  }

  /// Loads persisted DSP settings from [SharedPreferences]. Safe to call
  /// multiple times; subsequent calls return the same initialization future.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _prefs = prefs;

      _enabled = prefs.getBool(_kEnabled) ?? true;
      _playbackSpeed = DspFilterBuilder.effectiveSpeed(
        prefs.getDouble(_kPlaybackSpeed) ?? 1.0,
      );
      _preservePitch = prefs.getBool(_kPreservePitch) ?? true;
      _spatialMode = _decodeEnum<SpatialMode>(
        prefs.getString(_kSpatialMode),
        SpatialMode.values,
        SpatialMode.normal,
      );
      _reverbAmount = _clampReverb(prefs.getDouble(_kReverbAmount) ?? 0.0);
      _customProfiles = _decodeCustomProfiles(prefs.getString(_kCustomProfiles));
      _activeProfileId =
          prefs.getString(_kActiveProfileId) ?? DspProfile.flat.id;

      final List<double>? storedBands = _decodeBands(prefs.getString(_kBands));
      if (storedBands != null) {
        _bands = storedBands;
      } else {
        final DspProfile? matched = activeProfile;
        _bands = matched != null
            ? List<double>.of(matched.bands)
            : List<double>.filled(kDspBandCount, 0.0);
      }

      _isLoaded = true;
      notifyListeners();
    } catch (error) {
      debugPrint('[DSP] load failed: $error');
    }
  }

  Future<SharedPreferences?> _ensurePrefs() async {
    if (_prefs != null) return _prefs;
    try {
      _prefs = await SharedPreferences.getInstance();
      return _prefs;
    } catch (error) {
      debugPrint('[DSP] prefs unavailable: $error');
      return null;
    }
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setBool(_kEnabled, value);
  }

  Future<void> selectProfile(String id) async {
    final DspProfile? target = _findProfile(id);
    if (target == null) return;
    _activeProfileId = target.id;
    _bands = List<double>.of(target.bands);
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kActiveProfileId, _activeProfileId);
    await prefs?.setString(_kBands, jsonEncode(_bands));
  }

  Future<void> setBandGain(int index, double db) async {
    if (index < 0 || index >= kDspBandCount) return;
    final double clamped = db.isFinite
        ? db.clamp(kDspMinGainDb, kDspMaxGainDb).toDouble()
        : 0.0;
    if ((_bands[index] - clamped).abs() < 1e-9 &&
        _activeProfileId == 'custom') {
      return;
    }
    _bands[index] = clamped;
    _activeProfileId = 'custom';
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kActiveProfileId, _activeProfileId);
    await prefs?.setString(_kBands, jsonEncode(_bands));
  }

  /// Saves the current 10-band curve as a new custom [DspProfile] and activates
  /// it. Returns `null` if [name] is blank.
  Future<DspProfile?> saveCustomProfile(String name) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) return null;

    final String baseId = 'custom_${DateTime.now().microsecondsSinceEpoch}';
    String candidateId = baseId;
    int suffix = 1;
    while (_findProfile(candidateId) != null) {
      candidateId = '${baseId}_$suffix';
      suffix++;
    }

    final DspProfile profile = DspProfile(
      id: candidateId,
      name: trimmed,
      isBuiltIn: false,
      bands: List<double>.of(_bands),
    );
    _customProfiles = <DspProfile>[..._customProfiles, profile];
    _activeProfileId = profile.id;
    notifyListeners();

    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kCustomProfiles, _encodeProfiles(_customProfiles));
    await prefs?.setString(_kActiveProfileId, _activeProfileId);
    return profile;
  }

  /// Removes a user-saved custom profile by [id]. Built-in presets are ignored.
  Future<void> deleteCustomProfile(String id) async {
    if (DspProfile.builtInById(id) != null) return;
    final int before = _customProfiles.length;
    final List<DspProfile> next = _customProfiles
        .where((DspProfile profile) => profile.id != id)
        .toList(growable: false);
    if (next.length == before) return;

    _customProfiles = next;
    final bool wasActive = _activeProfileId == id;
    if (wasActive) {
      _activeProfileId = DspProfile.flat.id;
      _bands = List<double>.of(DspProfile.flat.bands);
    }
    notifyListeners();

    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kCustomProfiles, _encodeProfiles(_customProfiles));
    if (wasActive) {
      await prefs?.setString(_kActiveProfileId, _activeProfileId);
      await prefs?.setString(_kBands, jsonEncode(_bands));
    }
  }

  Future<void> applySpeedPreset(SpeedPreset preset) async {
    switch (preset) {
      case SpeedPreset.slowed:
        await setPlaybackSpeed(0.85, preservePitch: false);
      case SpeedPreset.normal:
        await setPlaybackSpeed(1.0, preservePitch: true);
      case SpeedPreset.speedUp:
        await setPlaybackSpeed(1.2, preservePitch: true);
      case SpeedPreset.nightcore:
        await setPlaybackSpeed(1.25, preservePitch: false);
      case SpeedPreset.custom:
        return;
    }
  }

  Future<void> setPlaybackSpeed(double speed, {bool? preservePitch}) async {
    final double clamped = DspFilterBuilder.effectiveSpeed(speed);
    final bool nextPitch = preservePitch ?? _preservePitch;
    if ((_playbackSpeed - clamped).abs() < 1e-6 &&
        _preservePitch == nextPitch) {
      return;
    }
    _playbackSpeed = clamped;
    _preservePitch = nextPitch;
    notifyListeners();

    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setDouble(_kPlaybackSpeed, _playbackSpeed);
    await prefs?.setBool(_kPreservePitch, _preservePitch);
  }

  Future<void> setPreservePitch(bool value) {
    return setPlaybackSpeed(_playbackSpeed, preservePitch: value);
  }

  Future<void> setSpatialMode(SpatialMode mode) async {
    if (_spatialMode == mode) return;
    _spatialMode = mode;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kSpatialMode, mode.name);
  }

  Future<void> setReverbAmount(double amount) async {
    final double clamped = _clampReverb(amount);
    if ((_reverbAmount - clamped).abs() < 1e-6) return;
    _reverbAmount = clamped;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setDouble(_kReverbAmount, clamped);
  }

  /// Resets live DSP parameters back to neutral defaults while preserving
  /// saved [customProfiles].
  Future<void> resetAll() async {
    _enabled = true;
    _activeProfileId = DspProfile.flat.id;
    _bands = List<double>.filled(kDspBandCount, 0.0);
    _playbackSpeed = 1.0;
    _preservePitch = true;
    _spatialMode = SpatialMode.normal;
    _reverbAmount = 0.0;
    notifyListeners();

    final SharedPreferences? prefs = await _ensurePrefs();
    if (prefs == null) return;
    await prefs.setBool(_kEnabled, _enabled);
    await prefs.setString(_kActiveProfileId, _activeProfileId);
    await prefs.setString(_kBands, jsonEncode(_bands));
    await prefs.setDouble(_kPlaybackSpeed, _playbackSpeed);
    await prefs.setBool(_kPreservePitch, _preservePitch);
    await prefs.setString(_kSpatialMode, _spatialMode.name);
    await prefs.setDouble(_kReverbAmount, _reverbAmount);
  }

  /// Builds the `libmpv` `af` filter string for the current DSP state.
  String buildCurrentFilterGraph() {
    return DspFilterBuilder.buildAudioFilter(
      enabled: _enabled,
      bands: _bands,
      spatialMode: _spatialMode,
      reverbAmount: _reverbAmount,
    );
  }

  /// Resets in-memory singleton state without wiping [SharedPreferences] so
  /// tests can simulate fresh app launches and isolate test cases.
  @visibleForTesting
  void resetForTesting() {
    _prefs = null;
    _loading = null;
    _isLoaded = false;
    _enabled = true;
    _activeProfileId = DspProfile.flat.id;
    _bands = List<double>.filled(kDspBandCount, 0.0);
    _customProfiles = <DspProfile>[];
    _playbackSpeed = 1.0;
    _preservePitch = true;
    _spatialMode = SpatialMode.normal;
    _reverbAmount = 0.0;
  }

  DspProfile? _findProfile(String id) {
    final DspProfile? builtIn = DspProfile.builtInById(id);
    if (builtIn != null) return builtIn;
    for (final DspProfile profile in _customProfiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  static double _clampReverb(double value) {
    if (!value.isFinite) return 0.0;
    return value.clamp(0.0, 1.0).toDouble();
  }

  static T _decodeEnum<T extends Enum>(
    String? raw,
    List<T> values,
    T fallback,
  ) {
    if (raw == null || raw.isEmpty) return fallback;
    for (final T value in values) {
      if (value.name == raw) return value;
    }
    return fallback;
  }

  static List<double>? _decodeBands(String? encoded) {
    if (encoded == null || encoded.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(encoded);
      if (decoded is! List<dynamic>) return null;
      final List<num> nums = <num>[];
      for (final Object? entry in decoded) {
        if (entry is num) {
          nums.add(entry);
        } else {
          nums.add(0.0);
        }
      }
      return normalizeDspBands(nums);
    } catch (_) {
      return null;
    }
  }

  static String _encodeProfiles(List<DspProfile> profiles) {
    return jsonEncode(
      profiles.map((DspProfile p) => p.toJson()).toList(growable: false),
    );
  }

  static List<DspProfile> _decodeCustomProfiles(String? encoded) {
    if (encoded == null || encoded.isEmpty) return <DspProfile>[];
    try {
      final Object? decoded = jsonDecode(encoded);
      if (decoded is! List<dynamic>) return <DspProfile>[];
      final List<DspProfile> result = <DspProfile>[];
      for (final Object? entry in decoded) {
        if (entry is Map<String, dynamic>) {
          final DspProfile profile = DspProfile.fromJson(entry);
          if (!profile.isBuiltIn) {
            result.add(profile);
          }
        }
      }
      return result;
    } catch (_) {
      return <DspProfile>[];
    }
  }
}
