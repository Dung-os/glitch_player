# GL1TCH//PLAYER

Atmospheric local music player for Flutter with a **Dark Minimalist** base and
**Weirdcore / Glitch** details.

## Features

- Android/iOS local audio discovery through `on_audio_query`.
- Playback engine powered by `just_audio` with play, pause, next, previous and
  seek support.
- Blurred full-screen artwork, glitching cover transitions, neon frame and
  drifting kaomoji (`( ﾟ∀ﾟ)`).
- VT323 display type and Share Tech Mono interface type via `google_fonts`.
- Windows 95-inspired segmented seek bar made from `█` / `░`.
- Automatic synchronized lyrics from the LRCLIB API via `http`, parsed and
  rendered with `flutter_lyric` (`LyricController` + `LyricView`). The active
  line glows in neon, follows playback and scrolls smoothly; unavailable
  lyrics show `[ LYRICS NOT FOUND ]`.
- Runtime audio permission flow:
  - Android 13+: `READ_MEDIA_AUDIO` (`Permission.audio`).
  - Android 12 and below: `READ_EXTERNAL_STORAGE` (`Permission.storage`).
  - iOS: media library access (`Permission.mediaLibrary`).

## Run

```bash
flutter pub get
flutter run
```

Use a real Android or iOS device for library scanning. Desktop and web builds
show an intentional "no media library" screen.

The first launch needs internet access because `google_fonts` fetches VT323 and
Share Tech Mono. Lyrics lookup also uses the network. Android's `INTERNET`
permission is included for both. Without a connection (or when LRCLIB has no
synced text for a track), the player remains fully usable and shows
`[ LYRICS NOT FOUND ]`.

## Structure

```text
lib/
  main.dart
  models/song_model.dart
  screens/home_screen.dart
  screens/player_screen.dart
  services/audio_player_handler.dart
  services/artwork_service.dart
  services/lyrics_service.dart
  theme/app_theme.dart
  utils/formatters.dart
  widgets/lyrics_panel.dart
  widgets/...
```
