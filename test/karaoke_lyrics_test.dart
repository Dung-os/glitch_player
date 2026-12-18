import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/models/lyrics_document.dart';
import 'package:glitch_player/theme/app_theme.dart';
import 'package:glitch_player/widgets/karaoke_lyrics.dart';

void main() {
  testWidgets('KaraokeLyrics wraps long lines cleanly without overflow', (
    WidgetTester tester,
  ) async {
    const String lrc = '''
[00:00.00]Short opening line
[00:04.00]This is a very long synchronized lyric line that must wrap cleanly across multiple centered visual lines instead of clipping off half of the text
[00:10.00]Another really long Russian line: очень длинная строчка текста песни которая раньше обрезалась ровно наполовину на узком экране телефона
''';
    final LyricsDocument? doc = LyricsDocument.parse(
      lrc,
      trackDuration: const Duration(seconds: 20),
    );
    expect(doc, isNotNull);

    final StreamController<Duration> positions =
        StreamController<Duration>.broadcast();
    addTearDown(positions.close);

    Duration? tappedAt;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 280,
              height: 170,
              child: KaraokeLyrics(
                document: doc!,
                positionStream: positions.stream,
                initialPosition: const Duration(seconds: 6),
                isPlaying: true,
                duration: const Duration(seconds: 20),
                textStyle: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 18,
                  height: 1.2,
                ),
                onLineTap: (Duration ts) => tappedAt = ts,
              ),
            ),
          ),
        ),
      ),
    );

    positions.add(const Duration(seconds: 7));
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);

    // Tap the centred active line and confirm seek callback fires.
    await tester.tap(find.byType(KaraokeLyrics));
    await tester.pump();
    expect(tappedAt, isNotNull);
  });
}
