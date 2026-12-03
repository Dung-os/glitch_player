import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/models/song_model.dart';
import 'package:glitch_player/utils/formatters.dart';

void main() {
  group('duration formatting', () {
    test('formats short durations as mm:ss', () {
      expect(formatDuration(Duration.zero), '00:00');
      expect(formatDuration(const Duration(seconds: 65)), '01:05');
      expect(formatDuration(const Duration(minutes: 12, seconds: 7)), '12:07');
    });

    test('formats hour-long durations as h:mm:ss', () {
      expect(
        formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });
  });

  test('Song exposes a formatted duration label', () {
    const Song song = Song(
      id: 7,
      title: 'NEON RAIN',
      artist: 'SIGNAL GHOST',
      album: 'DARK MINIMAL',
      duration: Duration(minutes: 3, seconds: 42),
      path: '/music/neon_rain.mp3',
    );

    expect(song.durationLabel, '03:42');
    expect(song.title, 'NEON RAIN');
  });
}
