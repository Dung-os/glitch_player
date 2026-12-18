# PROGRESS — glitch_player

Живой журнал проекта. Обновляется **после каждой итерации работы над кодом**
(правило зафиксировано 2026-12-06).

- Рабочая директория: `C:\Users\Stanislav\Desktop\VSproject\glitch_player`
- Flutter 3.47.5 stable / Dart 3.13.4
- Ветка: `main`, бэкап-коммит — `da00b7e` (тег `backup-pre-hyperos-2026-12-08`)
- Версия в `pubspec.yaml`: `1.1.0+1` (номер сборки бампает `build_release.ps1`)

---

## 0. Итерация 2026-12-19 (Stage 6: Настоящий онлайн-поиск YT/SC/Deezer + живой стриминг, HD-обложки везде, Глобальные обои и 5-вкладочная Визуальная Студия)

Глубокая переработка онлайн-поиска, системы обложек и кастомизации визуала по итогам детальной инспекции 37 экранов Dotify (включая все 7 подменю настроек: `Аудио`, `Вид`, `Плеер`, `Мини плеер`, `Жесты`, `Кастомизация`, `Мастерская`).

- **Настоящий многоисточниковый онлайн-поиск, живой стриминг и скачивание (`pubspec.yaml`, `lib/models/song_model.dart`, `lib/services/online_music_service.dart`, `lib/screens/search_screen.dart`, `lib/services/custom_audio_handler.dart`, `lib/services/audio_player_handler.dart`)**:
  - Добавлены чистые Dart-библиотеки `youtube_explode_dart ^3.1.0` и `soundcloud_explode_dart ^1.1.0` + Deezer/iTunes Public API.
  - Параллельный поиск по **YouTube + SoundCloud + Deezer + Локальная медиатека + Яндекс** с изоляцией ошибок и 9-секундными таймаутами, дедупликацией и релевантным ранжированием.
  - **Мгновенное потоковое воспроизведение** прямо в `media_kit` (`libmpv`) через 25-минутный TTL-кэш резолвера `OnlineMusicService.resolveStreamUrl` + автопереход по онлайн-очереди + `addToQueueNext`.
  - **Реальное скачивание в офлайн** с живым `%` прогрессом, безопасным `.part` → финальный файл и сохранением HD-обложки.
- **Умный движок HD-обложек (`lib/services/artwork_service.dart`, `lib/widgets/artwork_thumb.dart`, `lib/services/notification_art_service.dart`)**:
  - 5-ступенчатый приоритет для каждого трека: кастомная обложка из галереи (`custom_art/`) → `coverUrl` онлайн-трека → встроенная обложка MediaStore → **автопоиск HD-обложек Deezer/iTunes (600–1000px) с вечным дисковым кэшем** (`art_cache/`, лимит 3 параллельных запроса) → глобальная обложка по умолчанию.
  - Подключён во всех экранах (список треков, волна, альбомы в Медиатеке, поиск, мини-плеер, плеер и даже системная шторка Android/HyperIsland!).
  - В меню плеера (`⋮`) и долгом нажатии на трек добавлены: **«Сменить обложку (Галерея)»**, **«Найти HD обложку в сети»**, **«Сбросить кастомную обложку»**.
- **Сквозные обои и 5-вкладочная Кибер-Мастерская (`image_picker ^1.2.4`, `lib/services/cyber_workshop_service.dart`, `lib/widgets/global_backdrop.dart`, `lib/widgets/vinyl_cover.dart`, `lib/widgets/custom_seekbars.dart`, `lib/widgets/cyber_workshop_sheet.dart`, `lib/widgets/mini_player.dart`, `lib/screens/player_screen.dart`, `lib/screens/home_screen.dart`)**:
  - `GlobalBackdrop` установлен во всех экранах приложения (`HomeScreen`, `SearchScreen`, `SettingsScreen`, `AnalyticsScreen`, `PlaylistsScreen`, `PlaylistDetailScreen`, `QueueScreen`, `LrcEditorScreen`).
  - Нативный выбор фото из галереи (`ImagePicker`) с копированием в постоянную **Библиотеку фонов** (`visual_library/`), 4 активных слота (`Фон приложения`, `Фон плеера`, `Обложка по умолчанию`, `Ползунок`), локальные именованные пресеты + JSON экспорт/импорт.
  - 4 живых слайдера (`Прозрачность панелей`, `Размытие стекла`, `Размытие фона`, `Затемнение фона`) + тумблеры (`Авто-обложки`, `Адаптивный цвет`, `Бейджи площадок`).
  - 3 стиля Плеера (`Стандартный`, вращающаяся **Виниловая пластинка `VinylCover`**, `Большая обложка`), 5 режимов фона плеера (`Нет / Оттенок / Объединённый / Обложка / Свой фон`), 3 стиля ползунка `CyberSeekbar` (`Win95 Блоки / 60fps Волна Waveform / Неон-линия`).
  - 4 стиля Мини-плеера (`Капсула` с заливкой прогресса, `Стандартный`, `Минимализм`, `Колода`), выбор формы обложки (`Квадрат / Скруглённая / Круг`) и свайп-жесты для списка треков (`+ В очередь / ♥ Лайк`) и мини-плеера.
- **Проверки**: `dart analyze` (**No issues found!**), `flutter test` (**78/78 passed**: +23 новых теста в `test/online_music_service_test.dart` и `test/visual_studio_v2_test.dart`), `flutter build apk --debug` (JDK 21), живой деплой и проверка онлайн-поиска + HD-обложек + 5-вкладочной студии на Poco F6 Pro (`-s 2fd6cea5`, 0 ошибок в `logcat`).

---

## 0a. Итерация 2026-12-19 (Stage 5: DSP Studio, Глитч-Волна + DB v4, LRC-редактор, Dotify UX и Кибер-Мастерская)

Масштабное функциональное обновление `glitch_player` по итогам разбора Dotify, строго в кибердек/ретро-глитч эстетике (`NeonColors`, `AppType`, `TerminalButton`, 4 темы + Soft/Contrast) с сохранением всех архитектурных инвариантов.

- **DSP Studio + 60fps Глитч-Визуализатор (`lib/models/dsp_profile.dart`, `lib/services/dsp_filter_builder.dart`, `lib/services/dsp_settings_controller.dart`, `lib/widgets/glitch_spectrum_visualizer.dart`, `lib/widgets/dsp_studio_sheet.dart`, `lib/services/custom_audio_handler.dart`)**:
  - 10-полосный EQ (`31Hz..16kHz`, `-12..+12 dB`) + встроенные пресеты (`Flat`, `Cyber Bass`, `Vocal`, `Highs`, `Nightcore`) + сохранение/удаление пользовательских профилей (`+` / «Запомнить профиль»).
  - Скорость/Pitch (`Slowed 0.85x`, `Default 1.0x`, `Speed 1.2x`, `Nightcore 1.25x`, слайдер `0.50x..2.00x` + `Pitch Lock`).
  - Пространственный звук (`Normal / 8D / 16D` через `apulsator`) + `Reverb` (`0..100%` через `aecho`) на реальных фильтрах `libmpv` `af`.
  - 60fps `CustomPainter`-визуализатор спектра в `RepaintBoundary` с пиковыми сегментами и хроматическим глитчем.
- **Умная «Глитч-Волна» + DB v4 + Уровень слушателя (`lib/services/db_helper.dart`, `lib/models/smart_mix.dart`, `lib/services/glitch_wave_engine.dart`, `lib/widgets/glitch_wave_section.dart`, `lib/widgets/listener_level_card.dart`)**:
  - Безопасная миграция `DbHelper` v3 → v4: таблица `dislikes` + поля `track_duration_ms`, `completed`, `hour_of_day` в `play_history`.
  - Движок `GlitchWaveEngine`: **«Моя Глитч-Волна»**, **«Для вас»**, **«Ночной вайб»** (21:00–05:00), **«Забытые хиты»** (≥14 дней), **«Вкус по треку»**, **«Похоже на…»**, анти-кластеризация артистов, жёсткое исключение дизлайков и `STREAM / YANDEX`.
  - Кнопка `💔` Дизлайк в `PlayerScreen` (исключает трек и переходит к следующему), карточка кибер-ранга и уровня `ListenerLevelCard` в `AnalyticsScreen` и вкладке ХАБ, расширен кроссфейд **0–10 сек**.
- **Визуальный LRC-редактор Караоке + Офлайн `.lrc` (`lib/models/lyrics_document.dart`, `lib/services/local_lrc_service.dart`, `lib/services/lyrics_service.dart`, `lib/screens/lrc_editor_screen.dart`, `lib/widgets/lyrics_panel.dart`)**:
  - Режим `[ SYNC ]` / `[ + РАЗМЕТИТЬ ТЕКСТ ]` поверх `LyricsPanel`: редактирование сырого текста → **Tap-to-Sync** в такт музыке → глобальный сдвиг `±0.2с / ±0.5с` → сохранение в локальный `.lrc` (`LocalLrcService`) с офлайн-приоритетом перед LRCLIB.
- **Dotify-навигация, Медиатека, Поиск и Кибер-Мастерская (`lib/screens/home_screen.dart`, `lib/screens/search_screen.dart`, `lib/widgets/library_grid_view.dart`, `lib/services/cyber_workshop_service.dart`, `lib/widgets/cyber_workshop_sheet.dart`, `lib/widgets/mini_player.dart`, `lib/screens/player_screen.dart`, `lib/screens/settings_screen.dart`)**:
  - 4-вкладочная нижняя навигация (`ГЛАВНАЯ`, `МЕДИАТЕКА`, `ПОИСК`, `ХАБ`).
  - `LibraryGridView`: вкладки `Все / Плейлисты / Альбомы / Исполнители`, шторка сортировки `↑↓`, 2-колоночная сетка `Любимые / Скачанные / Плейлисты`.
  - `SearchScreen`: мультивыбор источников (`Локальные / Онлайн Jamendo / Яндекс`), фильтры, история поиска, скачивание Jamendo в офлайн.
  - `CyberWorkshopService`: адаптивный акцент из обложки трека, кастомные обои плеера с блюром, свайп-жесты по обложке/вниз, компактный/полный `MiniPlayer`, экспорт/импорт конфига в JSON.
- **Проверки**: `dart analyze` (**No issues found!** по всем 28 файлам), `flutter test` (**55/55 passed**: 19 прежних + 36 новых), `flutter build apk --debug` (JDK 21), установка и живой запуск на Poco F6 Pro (`-s 2fd6cea5`, 0 ошибок в `logcat`).

---

## 0a. Итерация 2026-12-16 — новая иконка, шторка без перезапусков и фикс двойного островка

- **Новая иконка приложения (`assets/icon/app_icon.png` + `flutter_launcher_icons`)**: заменили старую пиксельную ноту на минималистичный кибердек-знак (4 вертикальных слайса Play с хроматическим цианово-малиновым срезом на матовом `#090A0F` фоне); обновили монохромную статус-иконку `ic_stat_glitch.xml` под тот же символ.
- **Убран конфликт двух островков на HyperOS**: `AppSettings.overlayAutoShow` (ключ `settings.overlay_auto_show_v2`) выключен по умолчанию, так как HyperOS OS3.0 / Android 16 рисует системный HyperIsland от `MediaSession`; при выключении оверлея `OverlayController` сразу скрывает активное окно.
- **Стабильная и персонализированная шторка (`lib/main.dart`, `lib/services/custom_audio_handler.dart`, `lib/services/notification_art_service.dart`, `android/app/src/main/res/raw/keep.xml`)**:
  - `androidNotificationOngoing: false`, `androidStopForegroundOnPause: false`, `notificationColor: Color(0xFF00F0FF)`, `artDownscaleWidth/Height: 512` — шторка больше не пропадает на паузе и при нажатиях кнопок.
  - `toggleShuffleMode()` переведён на нативный `libmpv` `_player.setShuffle(...)` — перемешивание больше не перезапускает трек и не мигает шторкой.
  - `playAt()` использует `_player.jump(index)` внутри загруженного плейлиста и флаг `_isSwitchingTrack`, не проваливая `PlaybackState` в `idle`.
  - Добавлена кнопка избранного ♥ в шторку (`ic_favorite_border` / `ic_favorite_filled`) и отдельные активные иконки `ic_shuffle_on` / `ic_repeat_on` (все защищены в `keep.xml`).
  - Добавлен `NotificationArtService`: 512×512 встроенные обложки + генерация тематической Cyberdeck-обложки под текущую тему для треков без обложки, чтобы SystemUI всегда строил насыщенный градиент в шторке.
- **Проверки**: `dart analyze` (0 ошибок на изменённых файлах), `flutter test` (**19/19**), `flutter build apk --debug` (JDK 21), установка и запуск на Poco F6 Pro (`-s 2fd6cea5`).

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

## 2. Последние изменения — итерация 2026-12-16 (Stage 4: живая отладка на Poco F6 Pro — починка шторки в release и перенос длинных строк караоке)

Подключён реальный Poco F6 Pro (`2fd6cea5`, Android 16 / HyperOS OS3.0). По живому `logcat` найдена и устранена точная причина отсутствия шторки в release-сборках, исправлен перенос длинных строк текста песен.

### Новые файлы
| Файл | Что это |
|---|---|
| `android/app/src/main/res/raw/keep.xml` | Правила `tools:keep` для Android R8 Resource Shrinker, защищающие динамически загружаемые `audio_service` иконки (`ic_stat_glitch`, `ic_shuffle`, `ic_repeat`, `ic_repeat_one`, `audio_service_*`, `ic_launcher`) от удаления в release APK |
| `test/karaoke_lyrics_test.dart` | Widget-тест многострочного переноса длинных строк и seek-тапа в `KaraokeLyrics` |

### Изменённые файлы
| Файл | Ключевые изменения |
|---|---|
| `lib/widgets/karaoke_lyrics.dart` | Убраны `maxLines: 1` и `ellipsis: '…'`; добавлен перенос длинных строк по центру, расчёт реальных высот/центров строк без наложения и многострочная посимвольная караоке-подсветка через `TextPainter.computeLineMetrics()` + точный хит-тест тапа |

### Проверки (включая живое устройство Poco F6 Pro)
- `dart analyze lib/widgets/karaoke_lyrics.dart test/karaoke_lyrics_test.dart`: **No issues found**.
- `flutter test`: **19/19 тестов проходят**.
- `flutter build apk --debug` (JDK 21) + `adb -s 2fd6cea5 install -r -g`: установлено и проверено вживую на Poco F6 Pro (`dumpsys media_session`: `active=true`, `state=PLAYING(3)`, `controllers: 10`; `dumpsys notification`: активный `NotificationRecord id=1124` на канале `com.example.glitch_player.audio.v2`, 0 исключений в `logcat`).

---

## 2a. Итерация 2026-12-11 (Stage 3: Dynamic Island, Audio Focus / шторка, режимы тем, редизайн Player & Playlists)

Переработка островка в верхний Dynamic Island, починка системной шторки на Android 14/HyperOS через `audio_session`, добавление двух режимов тем (Мягкие / Контрастные) и редизайн экранов трека и плейлистов по итогам тестирования на Poco F6 Pro.

### Новые файлы
| Файл | Что это |
|---|---|
| `test/overlay_widget_test.dart` | Тесты wire-команд `OverlayAction`, сериализации `OverlaySnapshot` (цвета темы + состояние) и рендера капсулы `184×38` и раскрытой карточки `344×158` без overflow |

### Изменённые файлы
| Файл | Ключевые изменения |
|---|---|
| `pubspec.yaml`, `lib/main.dart`, `lib/services/custom_audio_handler.dart`, `lib/services/audio_player_handler.dart`, `lib/screens/home_screen.dart` | Прямая зависимость `audio_session ^0.2.4`, запрос системного Audio Focus (`AudioSessionConfiguration.music()` + `setActive(true)`) на `play()`/`playAt()`, обработка отключения наушников (`becomingNoisy`) и прерываний; свежий канал шторки `com.example.glitch_player.audio.v2` с `androidNotificationOngoing: true` + `androidStopForegroundOnPause: true`; `MediaSessionDiagnostics`; `onTaskRemoved()` для гарантированного скрытия островка и остановки при полном закрытии приложения; `refreshMediaSession()` при выдаче `Permission.notification` |
| `lib/services/overlay_service.dart`, `lib/widgets/overlay_widget.dart`, `android/app/src/main/kotlin/com/example/glitch_player/MainActivity.kt`, `android/app/src/main/AndroidManifest.xml` | Верхний Dynamic Island (`SystemWindowGravity.TOP`): авто-показ в компактной капсуле `184×38 dp` (мини-обложка + анимированный 4-полосный эквалайзер) → по тапу раскрытие через `updateSystemWindow` в карточку `344×158 dp` (неоновое свечение снизу, обложка, название/артист, Prev/Play-Pause/Next/Heart, прогресс-бар, свернуть/закрыть); по тапу на раскрытую карточку — разворот приложения через `MethodChannel('glitch_player/app_launcher')` и переход прямо на `PlayerScreen`; синхронизация с активной темой и режимом Soft/Contrast; авто-скрытие при возврате в приложение и при полном закрытии |
| `lib/services/app_settings.dart`, `lib/theme/app_theme.dart`, `lib/theme/theme_controller.dart`, `lib/widgets/atmosphere.dart`, `lib/widgets/glitch_cover.dart`, `lib/widgets/terminal_button.dart` | Добавлен `ThemeIntensity { soft, contrast }`: 4 мягкие палитры + 4 агрессивные кислотно-неоновые палитры (`isContrast: true`) с усиленными бликами, сканлайнами, двойной тенью обложки и живым Blackwall (дышащая алая аура, 16 потоков падающих иероглифов со шлейфами и бегущая полоса энергии); `overlayAutoShow` по умолчанию `true` |
| `README.md` | Полностью переработан под красивую витрину репозитория GitHub (ASCII-баннер, бейджи, подробное описание всех фич, Mermaid-диаграмма архитектуры, структура проекта, инструкции сборки и HyperOS) |
| `lib/screens/settings_screen.dart` | Вкладка `[ ВНЕШНИЙ ВИД ]`: переключатель `РЕЖИМ ТЕМЫ` (`[ МЯГКИЕ ]` / `[ КОНТРАСТНЫЕ ]`); вкладка `[ СИСТЕМА ]`: живая диагностика шторки (`МЕДИА-СЕССИЯ`, `AUDIO FOCUS`, статус `POST_NOTIFICATIONS`, кнопки `[ РАЗРЕШИТЬ ]` и `[ НАСТРОЙКИ ОС ]`) |
| `lib/screens/player_screen.dart` | Убрана ручная кнопка островка; чистая компоновка по мотивам Яндекс.Музыки в нашем киберпанк-стиле: компактная шапка со стрелкой вниз и кнопкой очереди справа, крупная обложка, строка метаданных с мини-глифом и `♥`, просторный ряд `Prev / PLAY / Next`, 3 сбалансированные кнопки-пилюли (`REPEAT`, `LYRICS`, `SHUFFLE`) и нижняя плашка `NEXT // ...` для перехода в `QueueScreen` |
| `lib/screens/playlists_screen.dart` | Разделённые кнопки действий (`СОЗДАТЬ` и `ЯНДЕКС.МУЗЫКА`), верхний блок быстрых коллекций (`♥ ИЗБРАННОЕ` + `⚡ UP NEXT`), переработанные карточки плейлистов с быстрой кнопкой Play (с сохранением фильтра `path.isNotEmpty`), обновлённый empty state; исправлены 2 прежних warning/info `use_build_context_synchronously` |
| `test/app_settings_test.dart`, `test/theme_controller_test.dart` | Покрыты `ThemeIntensity` и все 4 контрастные палитры |

### Проверки
- `dart analyze`: **0 ошибок**, **0 новых предупреждений** (прежних warning/info в нетронутых файлах осталось 5).
- `flutter test`: **18/18 тестов проходят** (`app_settings_test`, `lyrics_service_test`, `overlay_widget_test`, `theme_controller_test`, `widget_test`).
- `flutter build apk --debug`: собрался — `build\app\outputs\flutter-apk\app-debug.apk`.

---

## 2a. Итерация 2026-12-08 (Stage 2: HyperOS-фиксы, мягкий UI, Up Next, EQ, Pie Chart)

Исправление критических багов на реальном устройстве (Poco F6 Pro / HyperOS / Android 14+), смягчение неонового UI и расширение функциональности плеера. Перед изменениями создан бэкап-коммит `da00b7e` (`backup-pre-hyperos-2026-12-08`).

### Новые файлы
| Файл | Что это |
|---|---|
| `android/app/src/main/res/drawable/ic_stat_glitch.xml` | 24dp монохромная vector-иконка для системной шторки Android 13/14+ (замена adaptive `mipmap/ic_launcher`) |
| `lib/screens/queue_screen.dart` | Экран умной очереди `[ UP NEXT ]` с drag-and-drop (`ReorderableListView.builder` + `onReorderItem`), переходом к треку и удалением из очереди |
| `test/app_settings_test.dart` | Unit-тесты новых настроек (безопасный дефолт оверлея, клампинг crossfade 0–5 с и прозрачности 0.4–1.0, EQ/шрифт/обложка, сброс) |

### Изменённые файлы
| Файл | Ключевые изменения |
|---|---|
| `lib/services/overlay_service.dart`, `lib/widgets/overlay_widget.dart` | Строгие размеры окна `320×84 dp` (вместо `MATCH_PARENT × WRAP_CONTENT`), флаги `FLAG_NOT_FOCUSABLE` + `FLAG_NOT_TOUCH_MODAL`, защита `_permissionRequestInFlight` от авто-показа во время экрана настроек Android, мягкие цвета островка |
| `lib/main.dart`, `lib/screens/home_screen.dart`, `lib/services/custom_audio_handler.dart`, `lib/services/audio_player_handler.dart` | Runtime-запрос `Permission.notification` на Android 13+ (не блокирующий доступ к медиатеке), иконка `drawable/ic_stat_glitch`, гарантированная публикация `mediaItem` + `playbackState(playing: true, ready)` и расширенный `systemActions`, `PlayerConfiguration`, `gapless-audio=yes/no`, эквалайзер через `libmpv` `af` (`Flat`/`Bass`/`Vocal`), `moveQueueItem` / `removeQueueItem` |
| `lib/services/app_settings.dart` | Crossfade `0–5 с` (0 = выкл), `EqualizerPreset`, `AppFontPreset`, `CoverSizePreset`, `uiOpacity` (`0.4–1.0`), дефолт `overlayAutoShow = false` |
| `lib/theme/app_theme.dart`, `lib/widgets/atmosphere.dart`, `test/theme_controller_test.dart` | Смягчённые пастельно-неоновые палитры всех 4 тем (`dark`, `crt`, `daycore`, `blackwall`), динамический выбор шрифта (`Share Tech Mono` / `JetBrains Mono` / `Fira Code` / `System Mono`), режим `subtle` для `AtmosphereBackground` и `ScanlineOverlay`, спокойный `_BlackwallWall` |
| `lib/screens/home_screen.dart`, `lib/screens/player_screen.dart`, `lib/widgets/mini_player.dart` | Увеличены шрифт и интерлиньяж в списках (`14.5`/`10.5`, `height: 1.35`), синхронизация избранного при возврате из плеера, кнопки `[ UP NEXT ]` и `♥` в `PlayerScreen`, поддержка `coverSize` и `uiOpacity`, коллбэки инкрементального скана и очистки кэша |
| `lib/screens/settings_screen.dart` | 4 вкладки (`[ АУДИО ]`, `[ ВНЕШНИЙ ВИД ]`, `[ БИБЛИОТЕКА ]`, `[ СИСТЕМА ]`): Crossfade 0–5 с, Gapless, EQ, 4 темы со свотчами, прозрачность, шрифт, размер обложки, инкрементальный скан и полная очистка кэша (`LibraryCacheService` + `ArtworkService`) |
| `lib/services/db_helper.dart`, `lib/screens/analytics_screen.dart`, `lib/services/artwork_service.dart`, `pubspec.yaml` | Добавлена зависимость `fl_chart`, выборка `topArtists` в `getAnalytics()`, круговая диаграмма топ-артистов с легендой в `AnalyticsScreen` (убран лишний импорт `intl`), `ArtworkService.clearCache()` |

### Проверки
- `dart analyze`: **0 ошибок**, **0 новых предупреждений** (осталось 7 давних warning/info в нетронутых файлах).
- `flutter test`: **13/13 тестов проходят** (`app_settings_test`, `lyrics_service_test`, `theme_controller_test`, `widget_test`).
- `flutter build apk --debug`: собрался — `build\app\outputs\flutter-apk\app-debug.apk`.
- Рекомендуется проверить на Poco F6 Pro (HyperOS): отображение системной шторки после выдачи разрешения на уведомления, отсутствие блокировки касаний при ручном включении оверлея 320×84, звучание пресетов EQ (`Bass`/`Vocal`/`Flat`) и плавность drag-and-drop в `Up Next`.

---

## 2a. Итерация 2026-12-07 (Stage 1)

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

## 2b. Итерация 2026-12-06 — оверлей, караоке, media_kit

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
- **2026-12-16 (Stage 4)** — живая отладка на Poco F6 Pro (`2fd6cea5`, HyperOS OS3.0 / Android 16): найдена причина падения шторки в release-сборке (`IllegalArgumentException` из-за вырезания R8 иконок `ic_shuffle`/`ic_repeat`/`ic_stat_glitch`, добавлен `res/raw/keep.xml`), переписан `KaraokeLyrics` на многострочный перенос без обрезания + `karaoke_lyrics_test.dart`. `flutter test` — 19/19, debug APK (JDK 21) установлен и проверен на устройстве (`active=true`, `NotificationRecord id=1124` в шторке).
- **2026-12-11 (Stage 3)** — подключён `audio_session 0.2.4` (Audio Focus + `becomingNoisy`/прерывания) и обновлён канал шторки (`audio.v2`, `androidNotificationOngoing: true`) + `onTaskRemoved()` и диагностика в Настройках; пересобран верхний Dynamic Island (`184×38` капсула ↔ `344×158` карточка с живой синхронизацией темы и авто-скрытием); добавлены 2 режима тем (**Мягкие / Контрастные** с неоновыми бликами); переработаны `PlayerScreen` (без кнопки островка, компоновка в стиле Яндекс.Музыки) и `PlaylistsScreen` (быстрые коллекции + разделённые действия + Play на карточке). `dart analyze` — 0 ошибок, `flutter test` — 18/18, `flutter build apk --debug` — успешно.
- **2026-12-08 (Stage 2)** — исправлены критические баги Poco F6 Pro / HyperOS (оверлей 320×84 dp + `FLAG_NOT_TOUCH_MODAL` + защита `_permissionRequestInFlight` + `overlayAutoShow = false`; шторка Android 14: runtime `Permission.notification`, монохромная `ic_stat_glitch.xml`, `mediaItem` + `playbackState(playing: true)` + `systemActions`), смягчены все 4 неоновые темы и фон, переработан `SettingsScreen` по вкладкам (Crossfade 0–5 с, Gapless, EQ `Flat/Bass/Vocal`, прозрачность, шрифт, размер обложки, инкрементальный скан, очистка кэша), добавлен экран очереди `QueueScreen` (drag-and-drop) и круговая диаграмма топ-артистов (`fl_chart`) в `AnalyticsScreen`. `dart analyze` — 0 ошибок, `flutter test` — 13/13, `flutter build apk --debug` — успешно.
- **2026-12-08 (Infra)** — настройка проектной инфраструктуры агента: инициализированы `CodeGraph` (`--local-only`, 77 файлов / 1 228 узлов / 3 324 ребра), `ag-cache` (хуки в `.agents/hooks.json`) и `TokenZero` (zero-file stealth mode); в `.agents/agents/` развёрнуты 6 проектных субагентов (4 из `agents-united` + 2 доменных под `glitch_player`), обновлён `docs/PROGRESS.md`. Код приложения не изменялся.
- **2026-12-07 (Stage 1)** — экран настроек с персистом (`AppSettings`), настройки аудио (кроссфейд-затухание,
  гэплесс через `gapless-audio`), настройка кнопок шторки, избранное с отдельной таблицей, индексы
  `play_history`/`playlist_songs`, кэш библиотеки и инкрементальный скан десктопа, папки загрузок и
  библиотеки. `dart analyze` — 0 ошибок, `flutter test` — 11/11, `flutter build apk --debug` — успешно.
- **2026-12-06** — восстановлен оверлей (system_alert_window, обход HyperOS), реализована посимвольная
  караоке-подсветка (`KaraokeLyrics` + `LyricsDocument`), аудио-движок переведён с `just_audio` на
  `media_kit`, добавлена библиотека для десктопа, расширен `build_release.ps1`. `dart analyze` — 0 ошибок.
