import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

import '../models/song_model.dart';
import 'custom_audio_handler.dart';
import 'db_helper.dart';

export 'custom_audio_handler.dart'
    show AudioEngineState, AudioRepeatMode, MediaSessionDiagnostics;

/// UI-facing facade over [CustomAudioHandler].
///
/// The actual playback, queue and media-session work live in the audio service
/// handler; this class simply forwards calls and turns the handler's streams
/// into [ChangeNotifier] notifications so the widget tree can rebuild. Play
/// analytics (listened milliseconds) are tracked here.
class AudioPlayerHandler extends ChangeNotifier {
  final CustomAudioHandler _handler;

  final StreamController<void> _timelineController =
      StreamController<void>.broadcast();

  StreamSubscription<PlaybackState>? _playbackStateSub;
  StreamSubscription<Duration>? _positionSub;

  bool _isLoading = false;
  Song? _trackedSong;
  DateTime? _playStartTime;

  AudioPlayerHandler({CustomAudioHandler? handler})
      : _handler = handler ?? CustomAudioHandler() {
    _playbackStateSub = _handler.playbackState.listen(_handlePlaybackState);
    _positionSub = _handler.positionStream.listen((_) {
      _timelineController.add(null);
    });
  }

  // --- Forwarded state ---

  List<Song> get queue => _handler.songs;
  int get currentIndex => _handler.currentIndex;
  Song? get currentSong => _handler.currentSong;

  bool get isPlaying => _handler.playing;
  bool get hasNext => _handler.hasNext;
  bool get hasPrevious => _handler.hasPrevious;
  bool get isLoading => _isLoading;
  String? get error => _handler.error;
  Duration get position => _handler.position;
  Duration get duration => _handler.duration;
  bool get hasTrack => _handler.hasTrack;
  bool get canPlay => hasTrack && error == null;

  bool get isShuffleEnabled => _handler.isShuffleEnabled;
  AudioRepeatMode get repeatMode => _handler.repeatMode;
  bool get isRepeatEnabled => _handler.isRepeatEnabled;
  double get volume => _handler.volume;

  bool get isAdvancing => _handler.playing;
  Stream<void> get timelineChanges => _timelineController.stream;

  Stream<Duration> get positionStream => _handler.positionStream;
  Stream<Duration?> get durationStream => _handler.durationStream;
  Stream<AudioEngineState> get playerStateStream => _handler.playerStateStream;

  // --- Forwarded commands ---

  void setQueue(List<Song> newQueue) => _handler.setQueue(newQueue);

  Future<void> addToQueueNext(Song song) => _handler.addToQueueNext(song);

  Future<void> moveQueueItem(int oldIndex, int newIndex) =>
      _handler.moveQueueItem(oldIndex, newIndex);

  Future<void> removeQueueItem(int index) => _handler.removeQueueItemAt(index);

  Future<void> playAt(int index) => _handler.playAt(index);

  Future<void> play() => _handler.play();

  Future<void> pause() => _handler.pause();

  Future<void> togglePlay() => _handler.togglePlay();

  Future<void> next() => _handler.next();

  Future<void> previous() => _handler.previous();

  Future<void> seek(Duration position) => _handler.seek(position);

  void toggleShuffleMode() => unawaited(_handler.toggleShuffleMode());

  void cycleRepeatMode() => unawaited(_handler.cycleRepeatMode());

  Future<void> setVolume(double volume) => _handler.setVolume(volume);

  void refreshMediaSession() => _handler.refreshMediaSession();

  void notifyFavoriteChanged(Song song, bool isFavorite) =>
      _handler.notifyFavoriteChanged(song, isFavorite);

  // --- Play analytics ---

  void _handlePlaybackState(PlaybackState state) {
    final bool playing = state.playing;
    final Song? song = _handler.currentSong;

    // A different track started: close out the previous one first.
    if (_trackedSong != null &&
        (song == null || song.id != _trackedSong!.id)) {
      unawaited(_logTrackedPlay());
    }

    if (song != null &&
        (_trackedSong == null || song.id != _trackedSong!.id)) {
      _trackedSong = song;
      _playStartTime = playing ? DateTime.now() : null;
    }

    if (playing) {
      if (_playStartTime == null && _trackedSong != null) {
        _playStartTime = DateTime.now();
      }
    } else {
      if (_playStartTime != null) {
        unawaited(_logTrackedPlay());
      }
    }

    _isLoading = state.processingState == AudioProcessingState.loading ||
        state.processingState == AudioProcessingState.buffering;

    notifyListeners();
  }

  Future<void> _logTrackedPlay() async {
    final Song? song = _trackedSong;
    final DateTime? start = _playStartTime;
    _playStartTime = null;
    if (song == null || start == null) return;

    final int elapsed = DateTime.now().difference(start).inMilliseconds;
    if (elapsed > 200) {
      await DbHelper.instance.logPlay(song, elapsed);
    }
  }

  @override
  void dispose() {
    unawaited(_logTrackedPlay());
    _playbackStateSub?.cancel();
    _positionSub?.cancel();
    _timelineController.close();
    unawaited(_handler.disposePlayer());
    super.dispose();
  }
}
