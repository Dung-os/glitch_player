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
- `lib/main.dart` is the entry point: `main()` runs `AudioService.init(builder: () => CustomAudioHandler())` (the media session), then builds `GlitchPlayerApp`, which owns the app-wide `AudioPlayerHandler` (a ChangeNotifier) and `ThemeController`, and shows `SplashScreen` → `HomeScreen`.
- `lib/screens/home_screen.dart` scans local audio via `on_audio_query` (`OnAudioQuery`), lists Songs/Albums/Artists, hosts the `MiniPlayer`, and routes to Player / Playlists / Analytics.
- `lib/screens/player_screen.dart` is the now-playing screen: fetches artwork via `ArtworkService`, renders `GlitchCover`, syncs lyrics via `LyricsService`, and binds transport controls to `AudioPlayerHandler`.
- `lib/screens/playlists_screen.dart` + `playlist_detail_screen.dart` manage local folders and the Yandex Music import flow.
- Playback is two layers:
  - `lib/services/custom_audio_handler.dart` — `CustomAudioHandler extends BaseAudioHandler` (audio_service), wraps a single `just_audio AudioPlayer`, owns queue / current index / shuffle / repeat, and broadcasts `playbackState` + `mediaItem` to the Android media notification.
  - `lib/services/audio_player_handler.dart` — `AudioPlayerHandler extends ChangeNotifier`, a thin facade over `CustomAudioHandler` used by the widgets; it also does play analytics.
- `lib/services/db_helper.dart` — sqflite singleton (`DbHelper.instance`) for playlists and the `play_history` analytics table.
- `lib/services/artwork_service.dart` — embedded cover art via `on_audio_query`, cached; `lib/services/lyrics_service.dart` — synced lyrics from LRCLIB (`lrclib.net/api/get`); `lib/services/download_service.dart` — Jamendo track download; `lib/services/yandex_auth_service.dart` + `yandex_import_service.dart` — Yandex Music OAuth and playlist/track import.
- Models: `lib/models/song_model.dart` (`Song`), `lib/models/playlist_model.dart` (`Playlist`, `PlaylistSong extends Song`).

## Conventions
- Service singletons are either `abstract final class` with static methods (`ArtworkService`, `YandexImportService`, `LyricsService`) or explicit singletons (`DbHelper.instance`, `DownloadService()`). New stateless services follow this pattern.
- Theming: read the active palette via the `context.neonColors` extension (returns `NeonColors`); set text with `AppType.pixel` / `AppType.mono`; use `TerminalButton` / `TerminalIconButton` for controls (no raw `ElevatedButton` / `IconButton`).
- Use `Color.withValues(alpha:)` (current Flutter API), not the deprecated `withOpacity`.
- `analysis_options.yaml` is stock `flutter_lints` with no custom rules; it excludes `android/`, `ios/`, `web/`, `windows/`, `macos/`, `linux/`, `build/` from analysis.

## Pitfalls
- Local audio scanning requires a physical Android/iOS device; desktop and web builds intentionally show a "no media library" state — that is expected, not a bug.
- First launch needs network: `google_fonts` fetches VT323 + Share Tech Mono at runtime, and lyrics hit LRCLIB. Offline the player still works and shows `[ LYRICS NOT FOUND ]`.
- `flutter analyze` is not clean: there are pre-existing warnings/infos (unused `intl` import in `analytics_screen.dart`, a null-aware `?.` in `home_screen.dart`, null-comparison lints in `yandex_import_service.dart`, plus `info`s in `download_service.dart` / `playlists_screen.dart`). Leave unrelated files alone unless asked.
- Yandex-imported playlist tracks have an empty `data_path` (`Song.path == ''`); they cannot be played and the player filters them out (shows `STREAM / YANDEX`). Preserve that invariant when touching playlist code.
- Don't reach `just_audio` directly from widgets: go through `AudioPlayerHandler` (UI) → `CustomAudioHandler` (media session).
