# PROGRESS — glitch_player

Живой журнал проекта. Обновляется **после каждой итерации работы над кодом**
(правило зафиксировано 2026-12-06).

- Рабочая директория: `C:\Users\Stanislav\Desktop\VSproject\glitch_player`
- Flutter 3.47.5 stable / Dart 3.13.4
- Ветка: `main`, последний коммит — `29c177f Feat: advanced media notification, smooth lyrics, auto versioning`
- Версия в `pubspec.yaml`: `1.0.0+1` (номер сборки бампает `build_release.ps1`)

---

## 1. Текущее состояние проекта

### Ядро
- **Точка входа** `lib/main.dart`: `MediaKit.ensureInitialized()` → `DbHelper.ensureBackend()` →
  инициализация медиа-сессии (только Android/iOS) → регистрация изолят-порта оверлея →
  `GlitchPlayerApp` (владеет `AudioPlayerHandler` и `ThemeController`) → `SplashScreen` → `HomeScreen`.
- **Плеер**: `media_kit` (libmpv) — Play/Pause, Next/Prev, Shuffle, Repeat (off/all/one), Seek, громкость,
  очередь треков, обложка в уведомлении, автоматическое переключение на следующий трек.
- **Медиа-сессия / шторка Android**: `audio_service` (`CustomAudioHandler extends BaseAudioHandler`) —
  уведомление с обложкой, Prev/Play/Next + кастомные действия Shuffle и Repeat, тап по уведомлению
  открывает экран плеера. Это **основной** интерфейс управления.
- **Слои**: `widget → AudioPlayerHandler (ChangeNotifier, + аналитика) → CustomAudioHandler → media_kit`.
  Виджеты никогда не трогают движок напрямую.

### Библиотека треков
- **Android/iOS**: `on_audio_query` — треки, альбомы, артисты; фильтр по `isMusic`, размеру ≥ 500 КБ и
  исключённым расширениям (`amr/3gp/aac/opus/ogg`); разрешения `READ_MEDIA_AUDIO` (13+) /
  `READ_EXTERNAL_STORAGE` (≤12) через `permission_handler`.
- **Windows / Linux / macOS**: `DesktopLibraryService` — выбор папки (`file_selector`) или папка по
  умолчанию (`~/Music`, `~/Музыка`, `~/Downloads`, `Downloads/Music`), рекурсивный обход, собственный
  ридер тегов ID3v2 (TIT2/TPE1/TALB/TLEN, кодировки 0–3) и FLAC (STREAMINFO + Vorbis comments),
  оценка длительности для CBR/Xing, стабильный id из пути (FNV-1a).
- **Обложки**: `ArtworkService` — встроенная обложка через `on_audio_query` с кэшем; на десктопе
  `null` → генерируемая неоновая обложка (`GlitchCover`).

### Интерфейс
- Экран «сейчас играет»: размытая обложка на фоне, глитч-переходы обложки, неоновая рамка, дрейфующие
  каомодзи (`AsciiDrift`), скан-линии, W95-прогресс-бар из `█`/`░`, компактный и «крошечный» лейауты.
- **Темы** (4 пресета, `ThemeController` + `NeonColors`): `dark`, `crt`, `daycore`, `blackwall`;
  типографика VT323 / Share Tech Mono (`google_fonts`), контролы `TerminalButton` / `TerminalIconButton`.
- **Плейлисты**: `playlists_screen.dart` + `playlist_detail_screen.dart` поверх `DbHelper` (sqflite;
  на десктопе — `sqflite_common_ffi`), добавление/удаление треков, переименование, удаление.
- **Аналитика**: таблица `play_history`, `DbHelper.logPlay()` (порог 1000 мс), `analytics_screen.dart`
  (всего времени, прослушиваний, топ-треки).
- **Импорт Яндекс.Музыки**: `yandex_auth_service` (OAuth через `webview_flutter` + `flutter_secure_storage`)
  и `yandex_import_service` (`yandex_music`), импорт плейлистов. У импортированных треков пустой
  `Song.path == ''` → в плеере показываются как `STREAM / YANDEX` и не воспроизводятся (инвариант сохранён).
- **Загрузки**: `download_service.dart` (Jamendo).

### Оверлей (плавающий островок) — Android
- `system_alert_window` + отдельный Flutter-движок, entry point `overlayMain()` в `lib/main.dart`.
- UI `lib/widgets/overlay_widget.dart`: обложка, название, артист, прогресс, кнопки Prev / Play-Pause /
  Next / Close.
- `OverlayService` (`lib/services/overlay_service.dart`): проверка и запрос
  `Settings.ACTION_MANAGE_OVERLAY_PERMISSION`, показ/обновление/скрытие окна, мост команд
  (overlay → app через `IsolateNameServer`, app → overlay через `sendMessageToOverlay`),
  `OverlayController` синхронизирует состояние плеера ~2.5 раза в секунду.
- Оверлей **опционален**: любая ошибка/отказ системы → `false`, плеер и шторка работают дальше.
- HyperOS/MIUI обход: всегда `SystemWindowPrefMode.OVERLAY`, pre-check `canDrawOverlays` (без нативного
  Toast), повторная проверка после возврата из настроек, подсказка пользователю про «Автозапуск» и
  «Отображение поверх других окон».

### Текст песен
- `LyricsService` → LRCLIB (`lrclib.net/api/get`), таймаут 10 с, ошибки → `null`.
- `LyricsDocument` (`lib/models/lyrics_document.dart`) — свой парсер LRC: несколько меток на строку,
  `mm:ss`, `mm:ss.S/SS/SSS`, `[offset:±ms]`, срезание enhanced-LRC word-тегов, бинарный поиск строки.
- `KaraokeLyrics` (`lib/widgets/karaoke_lyrics.dart`) — посимвольная караоке-подсветка: `Ticker`
  экстраполирует позицию между событиями `positionStream`, экспоненциальное сглаживание (τ ≈ 45 мс),
  `Curves.easeOut` внутри символа, `CustomPainter` режет текст `clipRect` по кернинг-осознанному
  смещению (`getOffsetForCaret`), сыгранное — `accentCyan` со свечением, несыгранное — `textSecondary`;
  `RepaintBoundary` + `ValueNotifier<KaraokeFrame>` + `shouldRepaint` → перерисовывается только слой текста.
- `LyricsPanel` сохраняет «терминальную» рамку, скан-линии и статусы `scanning / ready / notFound`;
  тап по строке → seek.

### Настройки и предпочтения
- `AppSettings` (`lib/services/app_settings.dart`) — единственный источник пользовательских настроек на
  `shared_preferences`, `ChangeNotifier`, читается один раз в `main()` до первого кадра.
- Ключи: тема, кроссфейд (вкл + секунды 1–12), гэплесс, папка загрузок, папка библиотеки, набор кнопок
  шторки, авто-показ оверлея. `resetToDefaults()` возвращает всё к заводским значениям.
- `SettingsScreen` (`lib/screens/settings_screen.dart`) — экран в стиле остального UI: темы, аудио,
  библиотека/загрузки, оверлей (только Android), кнопки шторки, «О приложении» со статистикой и сбросом.
- `ThemeController` персистит выбранную палитру через `AppSettings` (тема восстанавливается до splash).

### Избранное
- Таблица `favorites` (миграция схемы v2 → v3) с уникальным индексом `(song_id, data_path)` и `added_at`.
- `DbHelper.favoriteKey(song)` = `id|path`, чтобы Android-треки и десктопные файлы не конфликтовали.
- Вкладка `[ FAVORITES ]` на главном экране + сердечко в каждой строке трека; треки из избранного
  играются как обычная очередь.

### Кэш библиотеки и инкрементальный скан
- `LibraryCacheService` — снапшот списка треков (`library.songs.<scope>`) и отпечатков файлов
  (`library.files.<scope>` = `mtime:size` + теги) в `shared_preferences`.
- Главный экран сначала рисует снапшот, затем уточняет его реальным сканом — список не пустует на
  холодном старте.
- `DesktopLibraryService.scanWithCache()` переиспользует закэшированные теги для неизменившихся файлов
  (size + mtime), парсит только новые и заодно вычищает удалённые (`reusedCount` / `parsedCount` в логе).
- Быстрые выборки аналитики ускорены индексами `idx_play_history_played_at`, `idx_play_history_song`,
  `idx_playlist_songs_playlist` (создаются идемпотентно при открытии БД).

---

## 2. Последние изменения — итерация 2026-12-07 (Stage 1)

Настройки с персистом, избранное, индексы БД и инкрементальный скан библиотеки.

### Новые файлы
| Файл | Что это |
|---|---|
| `lib/services/app_settings.dart` | `AppSettings` + `NotificationButton` — все пользовательские настройки на `shared_preferences` |
| `lib/services/library_cache_service.dart` | `LibraryCache`, `LibraryCacheService` — снапшот библиотеки и отпечатки файлов |
| `lib/screens/settings_screen.dart` | экран настроек (темы, аудио, пути, оверлей, шторка, о приложении) |

### Изменённые файлы
| Файл | Ключевые изменения |
|---|---|
| `lib/services/db_helper.dart` | схема v3: таблица `favorites` + индексы; `getFavoriteKeys/getFavorites/isFavorite/toggleFavorite/addFavorite/removeFavorite/getStorageStats`, `favoriteKey()` |
| `lib/services/desktop_library_service.dart` | `CachedTrack`, `DesktopScanResult`, `scanWithCache()` (переиспользование тегов по `mtime:size`) |
| `lib/services/custom_audio_handler.dart` | кроссфейд-затухание по `positionStream` (`Curves.easeIn`, отдельный множитель, не трогает громкость пользователя), `gapless-audio` для libmpv через `NativePlayer.setProperty`, состав кнопок шторки и `androidCompactActionIndices` из настроек |
| `lib/services/download_service.dart` | `resolveDownloadDirectory()` — папка из настроек либо `<documents>/downloads` |
| `lib/services/overlay_service.dart` | авто-показ оверлея уважает настройку «ПОКАЗЫВАТЬ В ФОНЕ» |
| `lib/theme/theme_controller.dart` | тема пишется в `AppSettings` и восстанавливается на старте (`restoreTheme`) |
| `lib/screens/home_screen.dart` | вкладка `[ FAVORITES ]`, сердечко в строке трека, кнопка настроек, горизонтально прокручиваемые табы, кэш-первый рендер, `scanWithCache` на десктопе, папка библиотеки из настроек |
| `lib/main.dart` | `AppSettings.load()` до первого кадра |

### Проверки
- `dart analyze`: **0 ошибок**. Остались 8 давних warning/info в файлах, которые не трогались
  (`analytics_screen`, `yandex_import_service` ×2, `playlist_model`, `playlist_detail_screen` ×2,
  `playlists_screen` ×2).
- `flutter test`: 11/11 тестов проходят.
- `flutter build apk --debug`: собрался — `build\app\outputs\flutter-apk\app-debug.apk`.
- Не проверено на устройстве: реальный кроссфейд на слух, поведение `gapless-audio` в libmpv,
  настройки шторки на HyperOS, скорость инкрементального скана на большой фонотеке.

---

## 2a. Итерация 2026-12-06 — оверлей, караоке, media_kit

**23 файла** (5 новых, 16 изменённых вручную, 2+ платформенных registrant'а перегенерированы `flutter pub get`).
Итог: оверлей восстановлен с учётом ограничений Android/HyperOS, появилась караоке-подсветка,
аудио-движок переведён на `media_kit`, приложение запускается на Windows и Linux.

### Пакеты
Добавлены: `media_kit ^1.2.6`, `media_kit_libs_audio ^1.0.7`, `system_alert_window ^2.0.11`,
`file_selector ^1.1.0`, `sqflite_common_ffi ^2.4.7`.
Удалены: `just_audio`, `flutter_lyric` (импортов в `lib/` больше нет).
`audio_service` оставлен — рисует Android-шторку поверх `media_kit`.

### Новые файлы
| Файл | Что это |
|---|---|
| `lib/services/overlay_service.dart` | `OverlayService`, `OverlayController`, `OverlayBridge`, `OverlaySnapshot`, `OverlayAction`, `OverlayStatus` — вся логика плавающего окна и его необязательности |
| `lib/widgets/overlay_widget.dart` | `OverlayApp` / `OverlayWidget` — UI островка, работает во втором движке |
| `lib/widgets/karaoke_lyrics.dart` | караоке-рендер (`KaraokeFrame`, painter, `_LineLayout` с кернингом) |
| `lib/models/lyrics_document.dart` | парсер LRC независимый от пакетов (`LyricsDocument`, `LyricsLine`) |
| `lib/services/desktop_library_service.dart` | скан папок + чтение тегов MP3/FLAC + генерация id для десктопа |

### Изменённые файлы
| Файл | Ключевые изменения |
|---|---|
| `lib/services/custom_audio_handler.dart` | переписан на `media_kit`: `Player`/`Playlist`, `PlaylistMode.none/single/loop`, свой `AudioEngineState`; сохранены очередь, shuffle c удержанием текущего трека, repeat off/all/one, seek с клампом, громкость 0–100, `MediaItem` + обложка, `PlaybackState`, `customAction` |
| `lib/services/audio_player_handler.dart` | фасад 1:1 (включая аналитику `logPlay`), без just_audio |
| `lib/main.dart` | `MediaKit.ensureInitialized()`, `DbHelper.ensureBackend()`, `overlayMain()` с `@pragma('vm:entry-point')`, `AudioService.init` только Android/iOS, регистрация порта оверлея, attach/detach контроллера |
| `lib/screens/player_screen.dart` | `LyricController` → `LyricsDocument` + `KaraokeLyrics`; кнопка островка в транспортном ряду; подсказка HyperOS |
| `lib/widgets/lyrics_panel.dart` | та же рамка/скан-линии, внутри `KaraokeLyrics` |
| `lib/screens/home_screen.dart` | `on_audio_query` только Android; на десктопе `DesktopLibraryService` + `[ CHOOSE FOLDER ]`; альбомы/артисты через офлайн-группировку `_AlbumEntry`/`_ArtistEntry` |
| `lib/services/db_helper.dart` | `ensureBackend()` c `sqfliteFfiInit()` и `databaseFactory` на десктопе, путь в `getApplicationSupportDirectory()`; схема БД и версия не менялись |
| `lib/services/artwork_service.dart` | на не-мобильных платформах сразу `null` |
| `android/app/src/main/AndroidManifest.xml` | возвращён `SYSTEM_ALERT_WINDOW` (остальные разрешения уже были) |
| `build_release.ps1` | `-Target apk/windows/linux/all`, `-SkipVersionBump`; bump версии один раз за прогон; чужие таргеты пропускаются с warning |
| `pubspec.yaml`, `pubspec.lock` | состав зависимостей выше |
| `README.md` | раздел про оверлей и HyperOS, описания media_kit-слоёв, караоке, десктопной библиотеки, новые ключи сборки |
| `windows/flutter/generated_plugin_registrant.cc`, `windows/flutter/generated_plugins.cmake`, `linux/flutter/generated_plugin_registrant.cc`, `linux/flutter/generated_plugins.cmake`, `macos/Flutter/GeneratedPluginRegistrant.swift` | перегенерированы автоматически (`flutter pub get`) под новые плагины |

### Проверки
- `dart analyze`: **0 ошибок**; 10 давних warning/info остались в файлах, которые не трогались
  (`analytics_screen`, `yandex_import_service`, `playlist_model`, `playlist_detail_screen`,
  `playlists_screen`, `download_service`).
- Сборки (`flutter build ...`) и `flutter test` **не запускались** — по условию задачи.
- Не проверено на устройстве: оверлей на реальном HyperOS/MIUI, нативные либы `media_kit`,
  чтение тегов ID3/FLAC на реальных файлах, визуальная плавность караоке.

---

## 3. Инструкция по сборке

### Подготовка (любая платформа)
```powershell
flutter pub get
dart analyze
```

### Android (APK)
```powershell
flutter build apk --release
# или скрипт с бампом номера сборки:
.\build_release.ps1 -Target apk
```
Артефакт: `build\app\outputs\flutter-apk\app-release.apk`.
Нужен physical device для проверки сканирования медиатеки.

### Windows
```powershell
flutter build windows --release
# или:
.\build_release.ps1 -Target windows
```
Артефакт: `build\windows\x64\runner\Release\`.
Требуется Windows-хост, Visual Studio с C++ toolchain, CMake/Ninja (ставится Flutter SDK).

### Linux (запускать на Linux-хосте — кросс-компиляции нет)
```bash
sudo apt install libmpv-dev mpv            # libmpv для media_kit
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev
flutter build linux --release
# или:
pwsh ./build_release.ps1 -Target linux
```
Артефакт: `build/linux/x64/release/bundle/`.

### Всё сразу
```powershell
.\build_release.ps1 -Target all        # APK + то, что умеет текущий хост
.\build_release.ps1 -SkipVersionBump -Target apk
```

---

## 4. Заметки и ограничения
- Сборку запускать только по запросу пользователя.
- **Кроссфейд — это затухание хвоста трека**, а не наложение двух дорожек: у `media_kit` один `Player`
  на очередь, поэтому одновременно звучит только один файл. Настройка «CROSSFADE 1–12 с» задаёт длину
  затухания перед сменой трека; кнопка `GAPLESS` переключает `gapless-audio` libmpv (`weak`/`no`).
- Настройки читаются из `AppSettings`, поэтому вид шторки и видимость оверлея меняются без перезапуска.
- Не трогать pre-existing проблемы analyze в перечисленных выше файлах.
- `Song.path == ''` для Яндекс-треков → фильтр `STREAM / YANDEX` не ломать.
- `overlayMain()` переименовывать нельзя: имя entry point жёстко зашито в `system_alert_window`.
- Оверлей — только Android; на десктопе кнопка не показывается (`OverlayService.isSupported`).
- HyperOS: без «Автозапуска» и «Отображения поверх других окон» окно молча не появится — это
  документировано в README и подсказывается в приложении.
- Правило ведения документации: после каждой итерации обновлять этот файл и выдавать краткий отчёт в чат.

## 5. Установленные плагины, MCP и проектные субагенты

Конфигурация окружения Antigravity для работы над `glitch_player` (инициализировано 2026-12-08).

### Экономия токенов и батчинг
- **agy-fast** (`0.3.4`, `~/.gemini/config/plugins/agy-fast`) — нативный плагин: `SessionStart`-снапшот репозитория, `quick_outline` и правила маршрутизации чтения/редактирования.
- **ag-cache** (`1.0.0`, pip) — дедупликация повторных команд сборки/тестов; хуки `PreToolUse` / `PostToolUse` для `run_command` установлены в `.agents/hooks.json` (и `.claude/settings.json`).
- **TokenZero** (`0.1.10`, pip) — MCP-сервер `tokenzero`, проинициализирован в zero-file stealth mode (`tokenzero init`, кэш в `~/.tokenzero/cache/`, 0 файлов в репозитории). *Ограничение v0.1.10*: AST-парсер не индексирует `.dart` (проиндексирован только `ios/Flutter/ephemeral/flutter_lldb_helper.py`); для навигации по Dart используются `CodeGraph` и `flutter_dart-mcp-server`.

### Логика, граф кода и инженерия
- **CodeGraph** (`@colbymchenry/codegraph` `1.6.7`) — MCP-сервер `codegraph` (`serve --mcp --no-telemetry`). Проинициализирован командой `codegraph init --yes --local-only` (`.codegraph/` самоигнорируется в git): **77 файлов, 1 228 узлов, 3 324 ребра**; `codegraph_explore` подтверждён на Dart-символах (`AudioPlayerHandler` / `CustomAudioHandler`).
- **Superpowers** (`obra/superpowers`) — плагин из Antigravity Marketplace (brainstorming, TDD, systematic-debugging, plans, verification).
- **Conductor** (`gemini-cli-extensions/conductor`) — нативный плагин для ведения треков, спецификаций и ревью.
- **Flutter / Dart MCP** (`flutter_dart-mcp-server`) — LSP, статический анализ и встроенные Flutter-скиллы.

### Визуал и управление разрешениями
- **Pixcel MCP** (`pixcel-mcp` `0.1.4`) — подключён как MCP `pixcel` (требует замены `UI_COMPILER_KEY` в `~/.gemini/config/mcp_config.json` на ключ Pixcel Pro). До активации доступны встроенный `image-generator` и плагин `Chrome DevTools`.
- **Orbiter Dev MCP** (`@orbiterdev/mcp-server` `0.1.13`) — подключён как MCP `orbiter-dev` (требует привязки телефона по pairing-коду либо OAuth).
- **Antigravity Permissions (`allow / ask / deny`)** — настраиваются пользователем в UI Settings → Global/Project permissions (агент не редактирует `config.json` напрямую).

### Проектные субагенты (`.agents/agents/`)
Установлены выборочно через `agents-united` (`0.14.0`, без загрузки нецелевых скиллов из бандлов, чтобы не переполнять контекстный бюджет Antigravity) и дополнены специализированными субагентами под домен `glitch_player`:

| Субагент | Источник | Роль |
|---|---|---|
| `glitch-audio-overlay-specialist` | Проектный | `media_kit` + `audio_service`, `overlayMain()` / HyperOS, `DesktopLibraryService`, `DbHelper` v3, `AppSettings`, инвариант `STREAM / YANDEX` |
| `glitch-ui-neon-specialist` | Проектный | `NeonColors` / 4 пресета, `AppType.pixel`/`mono`, `TerminalButton`, `KaraokeLyrics`, `Color.withValues(alpha:)` |
| `subagent-cross-platform-specialist` | `agents-united` | Flutter и кросс-платформенная архитектура (Android / desktop) |
| `subagent-android-architect` | `agents-united` | Нативная интеграция Android, уведомления, разрешения |
| `subagent-code-reviewer` | `agents-united` | Read-only аудит безопасности, утечек памяти и регрессий |
| `subagent-ui-designer` | `agents-united` | UI/UX-компоненты и композиция экранов |

---

## 6. Журнал итераций
- **2026-12-08** — настройка проектной инфраструктуры агента: инициализированы `CodeGraph` (`--local-only`, 77 файлов / 1 228 узлов / 3 324 ребра), `ag-cache` (хуки в `.agents/hooks.json`) и `TokenZero` (zero-file stealth mode); в `.agents/agents/` развёрнуты 6 проектных субагентов (4 из `agents-united` + 2 доменных под `glitch_player`), обновлён `docs/PROGRESS.md`. Код приложения не изменялся.
- **2026-12-07 (Stage 1)** — экран настроек с персистом (`AppSettings`), настройки аудио (кроссфейд-затухание,
  гэплесс через `gapless-audio`), настройка кнопок шторки, избранное с отдельной таблицей, индексы
  `play_history`/`playlist_songs`, кэш библиотеки и инкрементальный скан десктопа, папки загрузок и
  библиотеки. `dart analyze` — 0 ошибок, `flutter test` — 11/11, `flutter build apk --debug` — успешно.
- **2026-12-06** — восстановлен оверлей (system_alert_window, обход HyperOS), реализована посимвольная
  караоке-подсветка (`KaraokeLyrics` + `LyricsDocument`), аудио-движок переведён с `just_audio` на
  `media_kit`, добавлена библиотека для десктопа, расширен `build_release.ps1`. `dart analyze` — 0 ошибок.
