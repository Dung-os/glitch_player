import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../models/song_model.dart';
import 'artwork_service.dart';

/// Repeat mode used by the player UI. Kept distinct from
/// [AudioServiceRepeatMode] because the app cycles through `off → all → one`.
enum AudioRepeatMode { off, all, one }

/// The [AudioHandler] that powers the Android media session / notification.
///
/// It wraps a single [AudioPlayer] from just_audio and is the single source of
/// truth for the playback queue, the current index and the shuffle/repeat
/// state. Everything the media notification shows is broadcast through
/// [playbackState] and [mediaItem].
class CustomAudioHandler extends BaseAudioHandler {
  final AudioPlayer _player = AudioPlayer();

  final List<Song> _songs = <Song>[];
  int _currentIndex = -1;
  AudioRepeatMode _repeatMode = AudioRepeatMode.off;
  bool _shuffleEnabled = false;
  String? _error;

  StreamSubscription<int?>? _indexSub;
  StreamSubscription<PlaybackEvent>? _eventSub;
  StreamSubscription<ProcessingState>? _processingSub;

  CustomAudioHandler() {
    _indexSub = _player.currentIndexStream.listen((int? index) {
      if (index != null && index != _currentIndex) {
        _currentIndex = index;
        _broadcastMediaItem();
      }
    });

    _eventSub = _player.playbackEventStream.listen(_broadcastState);

    _processingSub = _player.processingStateStream.listen((ProcessingState state) {
      // just_audio handles normal auto-advance through its playlist, but a
      // "repeat one" needs a manual rewind at completion.
      if (state == ProcessingState.completed &&
          _repeatMode == AudioRepeatMode.one) {
        _player.seek(Duration.zero);
        _player.play();
      }
    });
  }

  // --- Read-only surface consumed by AudioPlayerHandler / the UI ---

  List<Song> get songs => List<Song>.unmodifiable(_songs);
  int get currentIndex => _currentIndex;
  Song? get currentSong =>
      (_currentIndex >= 0 && _currentIndex < _songs.length)
          ? _songs[_currentIndex]
          : null;

  bool get playing => _player.playing;
  bool get hasTrack => _player.audioSource != null;
  String? get error => _error;
  Duration get position => _player.position;
  Duration get duration => _player.duration ?? Duration.zero;
  AudioRepeatMode get repeatMode => _repeatMode;
  bool get isShuffleEnabled => _shuffleEnabled;
  bool get isRepeatEnabled => _repeatMode != AudioRepeatMode.off;

  bool get hasNext => _currentIndex < _songs.length - 1;
  bool get hasPrevious => _currentIndex > 0;

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;

  // --- Queue management ---

  void setQueue(List<Song> newQueue) {
    _songs
      ..clear()
      ..addAll(newQueue);
    if (_shuffleEnabled) {
      _songs.shuffle();
    }
    _currentIndex = -1;
    queue.add(_songs.map(_toMediaItem).toList(growable: false));
  }

  Future<void> playAt(int index) async {
    if (index < 0 || index >= _songs.length) return;

    _error = null;
    _currentIndex = index;

    try {
      final List<AudioSource> sources =
          _songs.map((Song song) => AudioSource.file(song.path)).toList();
      await _player.setAudioSource(
        ConcatenatingAudioSource(children: sources),
        initialIndex: index,
      );
      _broadcastMediaItem();
      unawaited(_player.play());
    } catch (e) {
      _error = e.toString();
      playbackState.add(playbackState.value.copyWith(
        processingState: AudioProcessingState.error,
        errorMessage: _error,
      ));
    }
  }

  // --- Transport ---

  @override
  Future<void> play() async {
    await _player.play();
  }

  @override
  Future<void> pause() async {
    await _player.pause();
  }

  Future<void> togglePlay() async {
    if (_player.playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  Future<void> next() async {
    if (_songs.isEmpty) return;
    if (hasNext) {
      await playAt(_currentIndex + 1);
    } else {
      await playAt(0);
    }
  }

  Future<void> previous() async {
    if (_songs.isEmpty) return;
    if (hasPrevious) {
      await playAt(_currentIndex - 1);
    } else {
      await playAt(_songs.length - 1);
    }
  }

  @override
  Future<void> seek(Duration position) async {
    await _player.seek(position);
  }

  @override
  Future<void> skipToNext() => next();

  @override
  Future<void> skipToPrevious() => previous();

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  // --- Shuffle / repeat ---

  void toggleShuffleMode() {
    _shuffleEnabled = !_shuffleEnabled;
    if (_shuffleEnabled) {
      final Song? current = currentSong;
      _songs.shuffle();
      if (current != null) {
        _currentIndex = _songs.indexOf(current);
      }
    }
    queue.add(_songs.map(_toMediaItem).toList(growable: false));
    _broadcastState(_player.playbackEvent);
  }

  void cycleRepeatMode() {
    _repeatMode = switch (_repeatMode) {
      AudioRepeatMode.off => AudioRepeatMode.all,
      AudioRepeatMode.all => AudioRepeatMode.one,
      AudioRepeatMode.one => AudioRepeatMode.off,
    };
    _player.setLoopMode(_loopModeFor(_repeatMode));
    _broadcastState(_player.playbackEvent);
  }

  LoopMode _loopModeFor(AudioRepeatMode mode) {
    switch (mode) {
      case AudioRepeatMode.off:
        return LoopMode.off;
      case AudioRepeatMode.all:
        return LoopMode.all;
      case AudioRepeatMode.one:
        return LoopMode.one;
    }
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final bool enabled = shuffleMode == AudioServiceShuffleMode.all;
    if (enabled != _shuffleEnabled) {
      toggleShuffleMode();
    }
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final AudioRepeatMode target = switch (repeatMode) {
      AudioServiceRepeatMode.one => AudioRepeatMode.one,
      AudioServiceRepeatMode.all => AudioRepeatMode.all,
      _ => AudioRepeatMode.off,
    };
    if (target == _repeatMode) return;
    _repeatMode = target;
    _player.setLoopMode(_loopModeFor(target));
    _broadcastState(_player.playbackEvent);
  }

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    switch (name) {
      case 'shuffle':
        toggleShuffleMode();
        break;
      case 'repeat':
        cycleRepeatMode();
        break;
    }
    return null;
  }

  // --- Media session broadcasting ---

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
    if (song == null) {
      mediaItem.add(null);
      return;
    }
    final MediaItem item = _toMediaItem(song);
    mediaItem.add(item);
    unawaited(_loadArtwork(song, item));
  }

  Future<void> _loadArtwork(Song song, MediaItem item) async {
    try {
      final Uint8List? bytes = await ArtworkService.artworkFor(song.id);
      if (bytes == null || bytes.isEmpty) return;
      if (currentSong?.id != song.id) return;

      final Directory dir = await getTemporaryDirectory();
      final File file = File('${dir.path}/art_${song.id}.jpg');
      await file.writeAsBytes(bytes);

      if (currentSong?.id != song.id) return;
      mediaItem.add(item.copyWith(artUri: Uri.file(file.path)));
    } catch (_) {
      // Artwork in the notification is best-effort; never break playback.
    }
  }

  List<MediaControl> _controlsFor(bool playing) {
    return <MediaControl>[
      MediaControl.skipToPrevious,
      if (playing) MediaControl.pause else MediaControl.play,
      MediaControl.skipToNext,
      MediaControl.custom(
        androidIcon: 'drawable/ic_shuffle',
        label: _shuffleEnabled ? 'Shuffle: ON' : 'Shuffle: OFF',
        name: 'shuffle',
      ),
      MediaControl.custom(
        androidIcon: _repeatMode == AudioRepeatMode.one
            ? 'drawable/ic_repeat_one'
            : 'drawable/ic_repeat',
        label: switch (_repeatMode) {
          AudioRepeatMode.off => 'Repeat: OFF',
          AudioRepeatMode.all => 'Repeat: ALL',
          AudioRepeatMode.one => 'Repeat: ONE',
        },
        name: 'repeat',
      ),
    ];
  }

  void _broadcastState(PlaybackEvent event) {
    final AudioProcessingState processingState = switch (_player.processingState) {
      ProcessingState.idle => AudioProcessingState.idle,
      ProcessingState.loading => AudioProcessingState.loading,
      ProcessingState.buffering => AudioProcessingState.buffering,
      ProcessingState.ready => AudioProcessingState.ready,
      ProcessingState.completed => AudioProcessingState.completed,
    };

    playbackState.add(
      playbackState.value.copyWith(
        controls: _controlsFor(_player.playing),
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: processingState,
        playing: _player.playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: _currentIndex >= 0 ? _currentIndex : null,
        repeatMode: switch (_repeatMode) {
          AudioRepeatMode.off => AudioServiceRepeatMode.none,
          AudioRepeatMode.all => AudioServiceRepeatMode.all,
          AudioRepeatMode.one => AudioServiceRepeatMode.one,
        },
        shuffleMode: _shuffleEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
      ),
    );
  }

  Future<void> disposePlayer() async {
    await _indexSub?.cancel();
    await _eventSub?.cancel();
    await _processingSub?.cancel();
    await _player.dispose();
  }
}
