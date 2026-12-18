This file provides guidance to DeepSeek Harness (dsh) when working with code in this repository.

## Commands
All run from the repo root. There is no CI, Makefile, or custom build script — everything is the standard Flutter CLI.

- Install dependencies: `flutter pub get`
- Run (use a real Android/iOS device): `flutter run`
- Lint / analyze: `flutter analyze` (plain `dart analyze` also works)
- Test (all): `flutter test`
- Single test file: `flutter test test/lyrics_service_test.dart`
- Single test case: `flutter test test/lyrics_service_test.dart --plain-name "queries LRCLIB and returns synced LRC"`

Tests use `package:flutter_test` and live in `test/`; production imports use the package name `glitch_player`.

## Architecture
- `lib/main.dart` is the entry point: initializes `MediaKit.ensureInitialized()`, `AudioService.init(builder: () => CustomAudioHandler(), ...)` (channel `com.example.glitch_player.audio.v2`, icon `drawable/ic_stat_glitch`, `androidNotificationOngoing: true`, `androidStopForegroundOnPause: true`), and `AppSettings`, then mounts `GlitchPlayerApp` with `AudioPlayerHandler`, `ThemeController`, `OverlayController`, and a shared `GlobalKey<NavigatorState>` (`SplashScreen` → `HomeScreen`).
- `lib/screens/home_screen.dart` scans local audio via `on_audio_query` (mobile) or `DesktopLibraryService` (Windows/Linux/macOS), lists Songs/Albums/Artists/Favorites, requests `Permission.notification` independently of storage/audio permissions, hosts `MiniPlayer`, and routes to Player / Playlists / Analytics / Settings.
- `lib/screens/player_screen.dart` is the now-playing screen: fetches artwork via `ArtworkService`, renders `GlitchCover`, syncs multi-line `KaraokeLyrics` via `LyricsService`, and binds transport + `QueueScreen` (`lib/screens/queue_screen.dart`, drag-and-drop via `ReorderableListView.builder`) to `AudioPlayerHandler`.
- `lib/screens/settings_screen.dart` manages `AppSettings` (Audio: Crossfade 0–5s, Gapless `gapless-audio`, EQ presets via `libmpv` `af`; Appearance: Soft/Contrast intensity, 4 palettes, opacity, font preset, cover size; Library: incremental scan & cache clear; System: `MediaSessionDiagnostics` & Dynamic Island opt-in).
- `lib/screens/playlists_screen.dart` + `playlist_detail_screen.dart` manage local folders, Smart Collections, and the Yandex Music import flow.
- Playback is two layers:
  - `lib/services/custom_audio_handler.dart` — `CustomAudioHandler extends BaseAudioHandler` (`audio_service`), wraps `media_kit` (`Player` / `libmpv`) + `audio_session` (`AudioSessionConfiguration.music()`), owns queue / current index / shuffle / repeat / crossfade / EQ, and broadcasts `playbackState` + `mediaItem` to the OS media session.
  - `lib/services/audio_player_handler.dart` — `AudioPlayerHandler extends ChangeNotifier`, a thin facade over `CustomAudioHandler` used by widgets; also records play analytics.
- Floating Dynamic Island overlay (Android only): `lib/services/overlay_service.dart`, `lib/services/overlay_controller.dart`, `lib/widgets/overlay_widget.dart`, plus `MethodChannel('glitch_player/app_launcher')` in `MainActivity.kt` (extends `AudioServiceActivity`).
- `lib/services/db_helper.dart` — sqflite singleton (`DbHelper.instance`) for playlists, favorites, and the `play_history` analytics table.
- `lib/services/artwork_service.dart` — embedded cover art via `on_audio_query`, cached; `lib/services/lyrics_service.dart` — synced lyrics from LRCLIB (`lrclib.net/api/get`); `lib/services/download_service.dart` — Jamendo track download; `lib/services/yandex_auth_service.dart` + `yandex_import_service.dart` — Yandex Music OAuth and playlist/track import.
- Models: `lib/models/song_model.dart` (`Song`), `lib/models/playlist_model.dart` (`Playlist`, `PlaylistSong extends Song`).

## Conventions
- Service singletons are either `abstract final class` with static methods (`ArtworkService`, `YandexImportService`, `LyricsService`) or explicit singletons (`DbHelper.instance`, `DownloadService()`). New stateless services follow this pattern.
- Theming: support both `ThemeIntensity.soft` and `ThemeIntensity.contrast` via `AppTheme.colorsFor(...)` / `context.neonColors`; set text with `AppType.pixel` / `AppType.mono`; use `TerminalButton` / `TerminalIconButton` for controls (no raw `ElevatedButton` / `IconButton`).
- Lyrics rendering: keep `KaraokeLyrics` (`lib/widgets/karaoke_lyrics.dart`) multi-line center-wrapped using `TextPainter.computeLineMetrics()` — never cap lines with `maxLines: 1` or `ellipsis: '…'`.
- Use `Color.withValues(alpha:)` (current Flutter API), not the deprecated `withOpacity`.
- `analysis_options.yaml` is stock `flutter_lints` with no custom rules; it excludes `android/`, `ios/`, `web/`, `windows/`, `macos/`, `linux/`, `build/` from analysis.

## Pitfalls
- Local audio scanning requires a physical Android/iOS device; desktop and web builds intentionally show a "no media library" state — that is expected, not a bug.
- First launch needs network: `google_fonts` fetches VT323 + Share Tech Mono at runtime, and lyrics hit LRCLIB. Offline the player still works and shows `[ LYRICS NOT FOUND ]`.
- `flutter analyze` is not clean: there are pre-existing warnings/infos (unused `intl` import in `analytics_screen.dart`, a null-aware `?.` in `home_screen.dart`, null-comparison lints in `yandex_import_service.dart`, plus `info`s in `download_service.dart` / `playlists_screen.dart`). Leave unrelated files alone unless asked.
- Yandex-imported playlist tracks have an empty `data_path` (`Song.path == ''`); they cannot be played and the player filters them out (shows `STREAM / YANDEX`). Preserve that invariant when touching playlist code.
- Don't reach `media_kit` directly from widgets: go through `AudioPlayerHandler` (UI) → `CustomAudioHandler` (media session).
- **R8 Resource Shrinker + `audio_service` dynamic icons:** `audio_service` resolves notification and custom-action icons via `Resources.getIdentifier(...)`. Every icon referenced in `AudioServiceConfig` or `MediaControl.custom` (`ic_stat_glitch`, `ic_shuffle`, `ic_repeat`, `ic_repeat_one`, `audio_service_*`, `ic_launcher`) MUST be listed in `android/app/src/main/res/raw/keep.xml`; otherwise release APKs strip them and throw `IllegalArgumentException: You must specify an icon resource id to build a CustomAction`, breaking the notification shade.
- **Android 13–16 / HyperOS Media Notification:** always acquire `audio_session` Audio Focus (`AudioSessionConfiguration.music()` + `setActive(true)`) on `play()`/`playAt()`, request `Permission.notification` separately from storage permissions, use a monochrome 24dp vector small icon (`drawable/ic_stat_glitch`, never adaptive `mipmap/ic_launcher`), and keep `androidNotificationOngoing: true` + `androidStopForegroundOnPause: true`.
- **HyperOS `system_alert_window` overlay safety:** never pass `MATCH_PARENT` or `WRAP_CONTENT` to `SystemAlertWindow.showSystemWindow` (it expands `FlutterView` fullscreen and locks touches). Always pass explicit dp bounds (`184×38` compact / `344×158` expanded) with both `FLAG_NOT_FOCUSABLE` and `FLAG_NOT_TOUCH_MODAL`, guard `_permissionRequestInFlight`, and hide the overlay in `resumed` / `detached` / `stop()` / `onTaskRemoved()`.
- **Desktop CI / CMake invariants:** keep `-D_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS` in `windows/CMakeLists.txt` (MSVC 14.52+ / `permission_handler_windows`), keep `-Wall -Wno-error` in `linux/CMakeLists.txt` (Clang 18+ / `flutter_secure_storage_linux` `json.hpp`), and keep `CMAKE_POLICY_VERSION_MINIMUM=3.5` in `.github/workflows/release.yml` (`media_kit_libs_linux` `mimalloc-2.1.2`). When introducing a new tag-triggered workflow, push the workflow commit to `main` before pushing the release tag.
- **Local code navigation tooling:** `TokenZero` (`0.1.10`) does not parse `.dart` files; use `codegraph` and `flutter_dart-mcp-server` for Dart symbol navigation.
