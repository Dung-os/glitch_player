# GL1TCH//PLAYER

Atmospheric local music player for Flutter with a **Dark Minimalist** base and
**Weirdcore / Glitch** details. Runs on Android (media-store library) and on
Windows / Linux / macOS (folder-based library).

## Features

- Android/iOS local audio discovery through `on_audio_query`; desktop builds scan
  a folder instead (folder picker via `file_selector`, tags read with a built-in
  ID3v2 / FLAC metadata parser).
- Cross-platform playback engine powered by `media_kit` (libmpv) with play,
  pause, next, previous, shuffle, repeat-one/repeat-all and seek support.
- Blurred full-screen artwork, glitching cover transitions, neon frame and
  drifting kaomoji (`( ﾟ∀ﾟ)`).
- VT323 display type and Share Tech Mono interface type via `google_fonts`.
- Windows 95-inspired segmented seek bar made from `█` / `░`.
- Automatic synchronized lyrics from the LRCLIB API via `http`, parsed by the
  in-house `LyricsDocument` (LRC `[mm:ss.xx]`, multi-timestamp lines, `[offset:]`)
  and drawn by `KaraokeLyrics`, a custom painter with **per-character karaoke
  highlighting**: the sung part of the active line is `accentCyan`, the rest is
  `textSecondary`, interpolated per frame with `Curves.easeOut` so the wipe stays
  smooth without jitter. Unavailable lyrics show `[ LYRICS NOT FOUND ]`.
- Floating island overlay (`system_alert_window`) with cover, title, progress and
  Prev / Play / Next / Close buttons — Android only, and fully optional.
- Runtime audio permission flow:
  - Android 13+: `READ_MEDIA_AUDIO` (`Permission.audio`).
  - Android 12 and below: `READ_EXTERNAL_STORAGE` (`Permission.storage`).
  - iOS: media library access (`Permission.mediaLibrary`).

## Overlay (floating island)

The overlay is drawn by a second Flutter engine (`overlayMain` entry point) in a
`SYSTEM_ALERT_WINDOW` window. It never blocks playback:

1. In the player screen tap the picture-in-picture button in the transport row.
2. The app asks for the "Display over other apps" permission
   (`Settings.ACTION_MANAGE_OVERLAY_PERMISSION`).
3. If the permission is missing or the system refuses to add the window,
   `OverlayService` silently returns `false`, shows a short hint and the player
   keeps working — the media notification stays the primary control surface.

### Xiaomi / Poco / Redmi (HyperOS & MIUI)

HyperOS and MIUI ship an extra per-app switch that is not part of standard
Android and silently suppresses overlays even when the system-wide overlay
permission is granted. For the floating island to appear on these devices you
must also enable, in the phone settings for **Glitch Player**:

- **Автозапуск** (Autostart),
- **Отображение поверх других окон** (Display pop-up windows while running in
  the background),
- and allow the app to stay in the background (battery saver: **No
  restrictions**).

The same text is shown inside the app when the overlay cannot be created.

## Run

```bash
flutter pub get
flutter run
```

Android needs a real device for library scanning. On Windows/Linux the app opens
with an empty library and a `[ CHOOSE FOLDER ]` button.

The first launch needs internet access because `google_fonts` fetches VT323 and
Share Tech Mono. Lyrics lookup also uses the network. Android's `INTERNET`
permission is included for both. Without a connection (or when LRCLIB has no
synced text for a track), the player remains fully usable and shows
`[ LYRICS NOT FOUND ]`.

## Build

```powershell
# Android APK only
.\build_release.ps1 -Target apk

# Everything this host can produce (APK + Windows bundle on Windows; APK + Linux
# bundle on Linux), bumping the build number in pubspec.yaml once
.\build_release.ps1 -Target all

# Bump the version without building
.\build_release.ps1 -SkipVersionBump -Target apk
```

Desktop bundles cannot be cross-compiled: `flutter build windows` needs a Windows
host and `flutter build linux` needs a Linux host. Unsupported targets are skipped
with a warning.

## Structure

```text
lib/
  main.dart
  models/lyrics_document.dart
  models/song_model.dart
  screens/home_screen.dart
  screens/player_screen.dart
  services/audio_player_handler.dart
  services/artwork_service.dart
  services/custom_audio_handler.dart
  services/db_helper.dart
  services/desktop_library_service.dart
  services/lyrics_service.dart
  services/overlay_service.dart
  theme/app_theme.dart
  utils/formatters.dart
  widgets/karaoke_lyrics.dart
  widgets/lyrics_panel.dart
  widgets/overlay_widget.dart
  widgets/...
```

### Playback layers

- `lib/services/custom_audio_handler.dart` — `CustomAudioHandler extends
  BaseAudioHandler` (audio_service), owns the `media_kit` player, the queue,
  shuffle/repeat and broadcasts `playbackState` + `mediaItem` to the Android
  media notification.
- `lib/services/audio_player_handler.dart` — `AudioPlayerHandler extends
  ChangeNotifier`, the UI facade that also records play analytics.

Widgets never touch the player package directly: `widget → AudioPlayerHandler →
CustomAudioHandler → media_kit`.

### Overlay layers

- `lib/services/overlay_service.dart` — `OverlayService` (permission checks,
  show/hide/update, the main-isolate side of the message bridge, and
  `OverlayController` which mirrors the player state into the island).
- `lib/widgets/overlay_widget.dart` — `OverlayApp` / `OverlayWidget`, the UI that
  runs in the overlay engine; `overlayMain()` in `lib/main.dart` is its entry
  point.
