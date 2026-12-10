import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/animation.dart' show Curves;
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/song_model.dart';
import 'app_settings.dart';
import 'artwork_service.dart';
import 'overlay_service.dart';

/// Runtime diagnostics for the platform media session and OS audio focus.
abstract final class MediaSessionDiagnostics {
  static bool initialized = false;
  static String? lastError;
  static bool audioFocusActive = false;
}

/// Repeat behaviour of the queue.
enum AudioRepeatMode { off, all, one }

/// Engine agnostic transport snapshot.
///
/// Widgets never import the playback package directly, they observe this
/// immutable value instead (it replaces just_audio's `PlayerState`, which was
/// the only thing tying the UI layer to a concrete engine).
class AudioEngineState {
  const AudioEngineState({
    this.playing = false,
    this.buffering = false,
    this.completed = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.error,
  });

  static const AudioEngineState idle = AudioEngineState();

  final bool playing;
  final bool buffering;
  final bool completed;
  final Duration position;
  final Duration duration;
  final String? error;

  AudioEngineState copyWith({
    bool? playing,
    bool? buffering,
    bool? completed,
    Duration? position,
    Duration? duration,
    String? error,
  }) {
    return AudioEngineState(
      playing: playing ?? this.playing,
      buffering: buffering ?? this.buffering,
      completed: completed ?? this.completed,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      error: error ?? this.error,
    );
  }

  @override
  String toString() =>
      'AudioEngineState(playing: $playing, buffering: $buffering, '
      'completed: $completed, position: $position, duration: $duration, '
      'error: $error)';
}

/// The single playback engine of the app.
///
/// It owns the media_kit [Player] (libmpv under the hood) and publishes the
/// Android media session (`playbackState` + `mediaItem`) consumed by
/// `audio_service`. The public surface is intentionally identical to the old
/// just_audio implementation so the rest of the app keeps working unchanged.
///
/// media_kit is cross-platform (Android, iOS, Windows, Linux, macOS), which is
/// what lets the desktop builds play audio at all.
class CustomAudioHandler extends BaseAudioHandler {
  CustomAudioHandler() {
    _subscriptions.addAll(<StreamSubscription<dynamic>>[
      _player.stream.playlist.listen(_handlePlaylistEvent),
      _player.stream.playing.listen((_) => _broadcastState()),
      _player.stream.buffering.listen((_) => _broadcastState()),
      _player.stream.completed.listen((_) => _broadcastState()),
      _player.stream.duration.listen(_handleDurationEvent),
      _player.stream.playlistMode.listen((_) => _broadcastState()),
      _player.stream.position.listen(_handlePositionEvent),
      _player.stream.error.listen(_handleEngineError),
    ]);
    _syncVolume(_volume);
    _applyGapless();
    _applyEqualizer();
    AppSettings.instance.addListener(_handleSettingsChanged);
  }

  // --- media_kit engine -----------------------------------------------------

  /// `MediaKit.ensureInitialized()` has to run *before* the first `Player` is
  /// constructed, so the native libmpv binary is loaded lazily here as well as
  /// eagerly from `main()`.
  late final Player _player = _createPlayer();

  Player _createPlayer() {
    MediaKit.ensureInitialized();
    return Player(
      configuration: const PlayerConfiguration(
        title: 'GL1TCH PLAYER',
        bufferSize: 32 * 1024 * 1024,
      ),
    );
  }

  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];

  final StreamController<AudioEngineState> _engineState =
      StreamController<AudioEngineState>.broadcast();

  List<Song> _songs = <Song>[];
  int _currentIndex = -1;
  AudioRepeatMode _repeatMode = AudioRepeatMode.off;
  bool _shuffleEnabled = false;
  String? _error;
  double _volume = 100.0;
  bool _disposed = false;

  /// Multiplier applied on top of [_volume] while the crossfade tail is running.
  /// `1.0` means "no fade"; the user's volume is never overwritten by it.
  double _fadeMultiplier = 1.0;

  /// Multiplier applied during transient OS audio focus ducking.
  double _duckMultiplier = 1.0;

  AudioSession? _audioSession;
  Future<AudioSession?>? _audioSessionInit;
  bool _resumeAfterInterruption = false;
  bool _ducked = false;

  static bool get _supportsAudioSession =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  // --- exposed state --------------------------------------------------------

  List<Song> get songs => List<Song>.unmodifiable(_songs);

  int get currentIndex => _currentIndex;

  Song? get currentSong {
    if (_currentIndex < 0 || _currentIndex >= _songs.length) return null;
    return _songs[_currentIndex];
  }

  bool get playing => _player.state.playing;

  bool get hasTrack => _player.state.playlist.medias.isNotEmpty;

  String? get error => _error;

  Duration get position => _player.state.position;

  Duration get duration => _player.state.duration;

  AudioRepeatMode get repeatMode => _repeatMode;

  bool get isShuffleEnabled => _shuffleEnabled;

  bool get isRepeatEnabled => _repeatMode != AudioRepeatMode.off;

  bool get hasNext => _currentIndex >= 0 && _currentIndex < _songs.length - 1;

  bool get hasPrevious => _currentIndex > 0;

  double get volume => _volume;

  Stream<Duration> get positionStream => _player.stream.position;

  /// Kept nullable to match the previous just_audio shaped API.
  Stream<Duration?> get durationStream =>
      _player.stream.duration.map((Duration value) =>
          value == Duration.zero ? null : value);

  Stream<AudioEngineState> get playerStateStream => _engineState.stream;

  // --- queue ----------------------------------------------------------------

  /// Replaces the queue, keeping the shuffle order when it is enabled. No
  /// media is opened until [playAt] is called.
  void setQueue(List<Song> songs) {
    _songs = List<Song>.of(songs);
    if (_shuffleEnabled) {
      _songs.shuffle();
    }
    _currentIndex = -1;
    _error = null;
    queue.add(_songs.map(_toMediaItem).toList(growable: false));
    _broadcastState();
  }

  /// Reorders an item in the active queue using Flutter `ReorderableListView`
  /// `onReorder(oldIndex, newIndex)` semantics.
  Future<void> moveQueueItem(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _songs.length) return;
    if (newIndex < 0 || newIndex > _songs.length) return;

    final int target = oldIndex < newIndex ? newIndex - 1 : newIndex;
    if (oldIndex == target) return;

    final Song moved = _songs.removeAt(oldIndex);
    _songs.insert(target, moved);

    if (_currentIndex == oldIndex) {
      _currentIndex = target;
    } else if (oldIndex < _currentIndex && target >= _currentIndex) {
      _currentIndex -= 1;
    } else if (oldIndex > _currentIndex && target <= _currentIndex) {
      _currentIndex += 1;
    }

    if (hasTrack) {
      await _player.move(oldIndex, newIndex);
    }

    queue.add(_songs.map(_toMediaItem).toList(growable: false));
    _broadcastState();
  }

  /// Removes the track at [index] from the active queue.
  @override
  Future<void> removeQueueItemAt(int index) async {
    if (index < 0 || index >= _songs.length) return;

    if (_songs.length == 1) {
      await stop();
      _songs.clear();
      _currentIndex = -1;
      queue.add(const <MediaItem>[]);
      _broadcastState();
      return;
    }

    final bool removingCurrent = index == _currentIndex;
    final bool wasPlaying = playing;
    _songs.removeAt(index);

    if (index < _currentIndex) {
      _currentIndex -= 1;
    } else if (removingCurrent && _currentIndex >= _songs.length) {
      _currentIndex = _songs.length - 1;
    }

    if (hasTrack) {
      await _player.remove(index);
    }

    queue.add(_songs.map(_toMediaItem).toList(growable: false));

    if (removingCurrent) {
      _releaseFade();
      _broadcastMediaItem();
      if (wasPlaying && _currentIndex >= 0) {
        await playAt(_currentIndex);
        return;
      }
    }

    _broadcastState();
  }

  /// Opens the queue at [index] and starts playback.
  Future<void> playAt(int index) async {
    if (index < 0 || index >= _songs.length) return;

    _error = null;
    _currentIndex = index;
    _broadcastMediaItem();

    await _activateAudioSession();

    try {
      final List<Media> medias = <Media>[
        for (final Song song in _songs) Media(song.path),
      ];
      // `Playlist.index` makes libmpv start on the requested entry, exactly
      // like just_audio's `initialIndex`.
      await _player.open(Playlist(medias, index: index), play: true);
      await _applyRepeatMode();
    } catch (exception) {
      _fail(exception);
      return;
    }

    _broadcastState(forcePlaying: true);
  }

  // --- transport ------------------------------------------------------------

  @override
  Future<void> play() async {
    if (!hasTrack) return;
    if (mediaItem.value == null && currentSong != null) {
      _broadcastMediaItem();
    }
    await _activateAudioSession();
    await _player.play();
    _broadcastState(forcePlaying: true);
  }

  @override
  Future<void> pause() async {
    await _player.pause();
    _broadcastState();
  }

  Future<void> togglePlay() async {
    if (!hasTrack) return;
    if (playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration position) async {
    final Duration total = duration;
    Duration clamped = position;
    if (clamped < Duration.zero) clamped = Duration.zero;
    if (total > Duration.zero && clamped > total) clamped = total;
    await _player.seek(clamped);
    _broadcastState();
  }

  Future<void> next() async {
    if (_songs.isEmpty) return;
    final int target =
        _currentIndex < 0 ? 0 : (_currentIndex + 1) % _songs.length;
    await playAt(target);
  }

  Future<void> previous() async {
    if (_songs.isEmpty) return;
    final int target = _currentIndex <= 0 ? _songs.length - 1 : _currentIndex - 1;
    await playAt(target);
  }

  @override
  Future<void> skipToNext() => next();

  @override
  Future<void> skipToPrevious() => previous();

  @override
  Future<void> stop() async {
    _resumeAfterInterruption = false;
    if (_ducked) {
      _ducked = false;
      _duckMultiplier = 1.0;
      _applyVolume();
    }
    await _player.stop();
    await _deactivateAudioSession();
    unawaited(OverlayService.hide());
    await super.stop();
    _broadcastState();
  }

  @override
  Future<void> onTaskRemoved() async {
    await OverlayService.hide();
    await stop();
    await super.onTaskRemoved();
  }

  /// Re-publishes the current [MediaItem] and [PlaybackState] so Android 13/14
  /// immediately shows/updates the media notification (e.g. after runtime
  /// `POST_NOTIFICATIONS` permission is granted mid-session).
  void refreshMediaSession() {
    if (_disposed) return;
    _broadcastMediaItem();
    _broadcastState();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeatMode = switch (repeatMode) {
      AudioServiceRepeatMode.none => AudioRepeatMode.off,
      AudioServiceRepeatMode.one => AudioRepeatMode.one,
      AudioServiceRepeatMode.all || AudioServiceRepeatMode.group =>
        AudioRepeatMode.all,
    };
    await _applyRepeatMode();
    _broadcastState();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    _shuffleEnabled = shuffleMode != AudioServiceShuffleMode.none;
    _broadcastState();
  }

  /// Cycles OFF -> ALL -> ONE, used by both the player screen and the media
  /// notification action.
  Future<void> cycleRepeatMode() async {
    _repeatMode = switch (_repeatMode) {
      AudioRepeatMode.off => AudioRepeatMode.all,
      AudioRepeatMode.all => AudioRepeatMode.one,
      AudioRepeatMode.one => AudioRepeatMode.off,
    };
    await _applyRepeatMode();
    _broadcastState();
  }

  /// Toggles shuffle. The current track is preserved and moved to the head of
  /// the new order, so the user keeps listening to it while the rest of the
  /// queue is reshuffled.
  Future<void> toggleShuffleMode() async {
    _shuffleEnabled = !_shuffleEnabled;
    if (!_shuffleEnabled || _songs.isEmpty) {
      _broadcastState();
      return;
    }

    final Song? current = currentSong;
    _songs.shuffle();
    if (current != null) {
      final int index = _songs.indexWhere(
        (Song song) => song.id == current.id && song.path == current.path,
      );
      if (index > 0) {
        final Song moved = _songs.removeAt(index);
        _songs.insert(0, moved);
      }
    }

    queue.add(_songs.map(_toMediaItem).toList(growable: false));
    _currentIndex = 0;
    await playAt(0);
  }

  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 100.0);
    final double target =
        (_volume * _fadeMultiplier * _duckMultiplier).clamp(0.0, 100.0);
    final double delta = (target - _player.state.volume).abs();
    if (delta > 30) {
      // libmpv's volume is a percentage; large jumps are applied over a few
      // steps so the output does not clip.
      _syncVolume(target);
    } else {
      await _player.setVolume(target);
    }
    _broadcastState();
  }

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    switch (name) {
      case 'shuffle':
        await toggleShuffleMode();
        return null;
      case 'repeat':
        await cycleRepeatMode();
        return null;
      default:
        return super.customAction(name, extras);
    }
  }

  // --- engine plumbing ------------------------------------------------------

  void _syncVolume(double value) {
    unawaited(_player.setVolume(value));
  }

  /// Effective engine volume: the user's level scaled by crossfade & ducking.
  void _applyVolume() {
    _syncVolume((_volume * _fadeMultiplier * _duckMultiplier).clamp(0.0, 100.0));
  }

  Future<AudioSession?> _ensureAudioSession() {
    if (!_supportsAudioSession) return Future<AudioSession?>.value(null);
    if (_audioSession != null) return Future<AudioSession?>.value(_audioSession);
    return _audioSessionInit ??= _initAudioSession();
  }

  Future<AudioSession?> _initAudioSession() async {
    try {
      final AudioSession session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      _subscriptions.addAll(<StreamSubscription<dynamic>>[
        session.becomingNoisyEventStream.listen((_) {
          unawaited(pause());
        }),
        session.interruptionEventStream.listen(_handleAudioInterruption),
      ]);
      _audioSession = session;
      return session;
    } catch (error) {
      debugPrint('[AUDIO] audio_session init failed: $error');
      _audioSessionInit = null;
      return null;
    }
  }

  void _handleAudioInterruption(AudioInterruptionEvent event) {
    if (event.begin) {
      switch (event.type) {
        case AudioInterruptionType.duck:
          _ducked = true;
          _duckMultiplier = 0.35;
          _applyVolume();
        case AudioInterruptionType.pause:
        case AudioInterruptionType.unknown:
          _resumeAfterInterruption = playing;
          unawaited(pause());
      }
    } else {
      if (_ducked) {
        _ducked = false;
        _duckMultiplier = 1.0;
        _applyVolume();
      }
      if (event.type == AudioInterruptionType.unknown) {
        _resumeAfterInterruption = false;
      } else if (_resumeAfterInterruption) {
        _resumeAfterInterruption = false;
        unawaited(play());
      }
    }
  }

  Future<void> _activateAudioSession() async {
    final AudioSession? session = await _ensureAudioSession();
    if (session == null) return;
    try {
      final bool granted = await session.setActive(true);
      MediaSessionDiagnostics.audioFocusActive = granted;
    } catch (error) {
      MediaSessionDiagnostics.audioFocusActive = false;
      debugPrint('[AUDIO] audio_session setActive(true) failed: $error');
    }
  }

  Future<void> _deactivateAudioSession() async {
    final AudioSession? session = _audioSession;
    MediaSessionDiagnostics.audioFocusActive = false;
    if (session == null) return;
    try {
      await session.setActive(false);
    } catch (error) {
      debugPrint('[AUDIO] audio_session setActive(false) failed: $error');
    }
  }

  void _handleSettingsChanged() {
    _applyGapless();
    _applyEqualizer();
    // The notification layout follows the "шторка" switches, so the state has
    // to be republished for Android to rebuild it.
    _broadcastState();
  }

  /// Applies the selected equalizer preset to libmpv via its `af` filter chain.
  void _applyEqualizer() {
    final PlatformPlayer? platform = _player.platform;
    if (platform is! NativePlayer) return;
    final String filter = switch (AppSettings.instance.equalizerPreset) {
      EqualizerPreset.flat => '',
      EqualizerPreset.bass =>
        'lavfi=[equalizer=f=60:width_type=o:width=1.5:g=6,equalizer=f=150:width_type=o:width=1.5:g=4]',
      EqualizerPreset.vocal =>
        'lavfi=[equalizer=f=1000:width_type=o:width=1.5:g=4,equalizer=f=3000:width_type=o:width=1.5:g=5,equalizer=f=120:width_type=o:width=1.5:g=-2]',
    };
    unawaited(() async {
      try {
        await platform.setProperty('af', filter);
      } catch (error) {
        debugPrint('[AUDIO] equalizer property failed: $error');
      }
    }());
  }

  /// libmpv concatenates playlist entries without gaps by default, which is what
  /// the Gapless switch now controls: `yes` keeps the seamless behaviour,
  /// `no` restarts the pipe between files (a short hiccup, like classic players).
  void _applyGapless() {
    final PlatformPlayer? platform = _player.platform;
    if (platform is! NativePlayer) return; // web build: no libmpv properties
    final bool enabled = AppSettings.instance.gaplessEnabled;
    unawaited(() async {
      try {
        await platform.setProperty('gapless-audio', enabled ? 'yes' : 'no');
      } catch (error) {
        debugPrint('[AUDIO] gapless property failed: $error');
      }
    }());
  }

  /// Crossfade tail: while the last N seconds of a track play, the volume is
  /// ramped down with a curve instead of being cut at the file boundary. The
  /// next track starts at the user's normal level because [_fadeMultiplier] is
  /// restored as soon as the playlist index changes.
  void _handlePositionEvent(Duration position) {
    final AppSettings settings = AppSettings.instance;
    final Duration total = _player.state.duration;
    final bool playingNow =
        _player.state.playing && !_player.state.completed && _error == null;

    final bool fading = playingNow &&
        settings.crossfadeEnabled &&
        settings.crossfadeSeconds > 0 &&
        _repeatMode != AudioRepeatMode.one &&
        hasNext &&
        total > Duration.zero;

    if (!fading) {
      _releaseFade();
      return;
    }

    final Duration window = Duration(seconds: settings.crossfadeSeconds);
    final Duration remaining = total - position;
    if (remaining >= window || remaining <= Duration.zero) {
      _releaseFade();
      return;
    }

    final double raw = remaining.inMilliseconds / window.inMilliseconds;
    // easeIn keeps the volume near full for most of the window and drops it
    // quickly at the end, which sounds like a fade instead of a slow duck.
    final double multiplier = Curves.easeIn.transform(raw.clamp(0.0, 1.0));
    if ((multiplier - _fadeMultiplier).abs() < 0.02) return;

    _fadeMultiplier = multiplier < 0.02 ? 0.02 : multiplier;
    _applyVolume();
  }

  void _releaseFade() {
    if (_fadeMultiplier == 1.0) return;
    _fadeMultiplier = 1.0;
    _applyVolume();
  }

  PlaylistMode _playlistModeFor(AudioRepeatMode mode) {
    return switch (mode) {
      AudioRepeatMode.off => PlaylistMode.none,
      AudioRepeatMode.all => PlaylistMode.loop,
      AudioRepeatMode.one => PlaylistMode.single,
    };
  }

  Future<void> _applyRepeatMode() async {
    if (!hasTrack) return;
    await _player.setPlaylistMode(_playlistModeFor(_repeatMode));
  }

  void _handlePlaylistEvent(Playlist playlist) {
    final int index = playlist.index;
    if (index >= 0 && index < _songs.length && index != _currentIndex) {
      _currentIndex = index;
      // A new track always starts at the user's level, never mid-fade.
      _releaseFade();
      _broadcastMediaItem();
    }
    _broadcastState();
  }

  /// libmpv knows the real length of the file as soon as it is opened, while the
  /// tag-based length is often missing (desktop rips) or wrong (VBR MP3).
  /// `MediaItem.duration` is what the notification and the lock-screen scrubber
  /// draw, so it is refreshed as soon as the engine reports a better value.
  void _handleDurationEvent(Duration value) {
    _broadcastState();
    if (value <= Duration.zero) return;
    final MediaItem? item = mediaItem.value;
    if (item == null) return;
    if (((item.duration ?? Duration.zero) - value).abs() < const Duration(seconds: 1)) {
      return;
    }
    mediaItem.add(item.copyWith(duration: value));
  }

  void _handleEngineError(String message) {
    if (message.trim().isEmpty) return;
    _fail(message);
  }

  void _fail(Object error) {
    _error = error.toString();
    playbackState.add(
      playbackState.value.copyWith(
        controls: _controlsFor(false),
        processingState: AudioProcessingState.error,
        playing: false,
        errorMessage: _error,
        errorCode: 1,
      ),
    );
    if (!_engineState.isClosed) {
      _engineState.add(
        AudioEngineState(
          position: position,
          duration: duration,
          error: _error,
        ),
      );
    }
  }

  void _broadcastState({bool forcePlaying = false}) {
    if (_disposed) return;

    final PlayerState state = _player.state;
    final bool isPlaying = forcePlaying || state.playing;
    final AudioProcessingState processingState;
    if (_error != null) {
      processingState = AudioProcessingState.error;
    } else if (forcePlaying) {
      processingState = AudioProcessingState.ready;
    } else if (state.buffering) {
      processingState = AudioProcessingState.buffering;
    } else if (state.completed) {
      processingState = AudioProcessingState.completed;
    } else if (state.playlist.medias.isEmpty) {
      processingState = AudioProcessingState.idle;
    } else {
      processingState = AudioProcessingState.ready;
    }

    final List<MediaControl> controls = _controlsFor(isPlaying);

    playbackState.add(
      playbackState.value.copyWith(
        controls: controls,
        systemActions: const <MediaAction>{
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.play,
          MediaAction.pause,
          MediaAction.playPause,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.stop,
        },
        // Compact indices must stay inside `controls`, otherwise Android
        // throws while inflating the notification.
        androidCompactActionIndices: _compactIndices(controls),
        processingState: processingState,
        playing: isPlaying,
        updatePosition: state.position,
        bufferedPosition: state.buffer,
        speed: state.rate,
        errorMessage: _error,
        queueIndex: _currentIndex >= 0 ? _currentIndex : null,
        repeatMode: _serviceRepeatMode(),
        shuffleMode: _serviceShuffleMode(),
      ),
    );

    if (!_engineState.isClosed) {
      _engineState.add(
        AudioEngineState(
          playing: isPlaying,
          buffering: state.buffering,
          completed: state.completed,
          position: state.position,
          duration: state.duration,
          error: _error,
        ),
      );
    }
  }

  AudioServiceRepeatMode _serviceRepeatMode() {
    return switch (_repeatMode) {
      AudioRepeatMode.off => AudioServiceRepeatMode.none,
      AudioRepeatMode.all => AudioServiceRepeatMode.all,
      AudioRepeatMode.one => AudioServiceRepeatMode.one,
    };
  }

  AudioServiceShuffleMode _serviceShuffleMode() {
    return _shuffleEnabled
        ? AudioServiceShuffleMode.all
        : AudioServiceShuffleMode.none;
  }

  /// Transport row of the notification / lock-screen player.
  ///
  /// Play-pause is always present; the four optional actions come from the
  /// "шторка" switches in settings. Order matters: Android shows at most three
  /// collapsed actions, taken from [_compactIndices].
  List<MediaControl> _controlsFor(bool playing) {
    final AppSettings settings = AppSettings.instance;
    final String repeatIcon = _repeatMode == AudioRepeatMode.one
        ? 'drawable/ic_repeat_one'
        : 'drawable/ic_repeat';

    return <MediaControl>[
      if (settings.notificationButtonEnabled(NotificationButton.previous))
        MediaControl.skipToPrevious,
      playing ? MediaControl.pause : MediaControl.play,
      if (settings.notificationButtonEnabled(NotificationButton.next))
        MediaControl.skipToNext,
      if (settings.notificationButtonEnabled(NotificationButton.shuffle))
        MediaControl.custom(
          androidIcon: 'drawable/ic_shuffle',
          label: 'Shuffle',
          name: 'shuffle',
        ),
      if (settings.notificationButtonEnabled(NotificationButton.repeat))
        MediaControl.custom(
          androidIcon: repeatIcon,
          label: 'Repeat',
          name: 'repeat',
        ),
    ];
  }

  /// Indices of the play-pause control plus its neighbours, clamped to the
  /// actual list because every optional button can be switched off.
  List<int> _compactIndices(List<MediaControl> controls) {
    if (controls.isEmpty) return const <int>[];
    int playIndex = controls.indexWhere(
      (MediaControl control) =>
          control.action == MediaAction.play ||
          control.action == MediaAction.pause,
    );
    if (playIndex < 0) playIndex = 0;

    final List<int> indices = <int>[];
    for (int i = playIndex - 1; i <= playIndex + 1; i++) {
      if (i >= 0 && i < controls.length) indices.add(i);
    }
    return indices;
  }

  // --- media session --------------------------------------------------------

  MediaItem _toMediaItem(Song song) {
    return MediaItem(
      id: song.id.toString(),
      title: song.title,
      artist: song.artist,
      album: song.album,
      duration: song.duration,
    );
  }

  void _broadcastMediaItem() {
    final Song? song = currentSong;
    if (song == null) return;
    final MediaItem item = _toMediaItem(song);
    mediaItem.add(item);
    unawaited(_loadArtwork(item, song));
  }

  /// audio_service renders the notification from `artUri`, which has to be a
  /// real file the system process can read — hence the temporary copy.
  Future<void> _loadArtwork(MediaItem item, Song song) async {
    try {
      final dynamic bytes = await ArtworkService.artworkFor(song.id);
      if (bytes == null) return;

      final Directory directory = await getTemporaryDirectory();
      final File file = File(p.join(directory.path, 'art_${song.id}.jpg'));
      await file.writeAsBytes(bytes as List<int>, flush: true);
      mediaItem.add(item.copyWith(artUri: Uri.file(file.path)));
    } catch (_) {
      // Artwork is cosmetic: never break playback because of it.
    }
  }

  Future<void> disposePlayer() async {
    _disposed = true;
    AppSettings.instance.removeListener(_handleSettingsChanged);
    for (final StreamSubscription<dynamic> subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _engineState.close();
    await _player.dispose();
  }
}
