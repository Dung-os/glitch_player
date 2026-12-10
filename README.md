<div align="center">

```text
 ██████╗ ██╗      ██╗████████╗ ██████╗██╗  ██╗      ██████╗ ██╗      █████╗ ██╗   ██╗███████╗██████╗
██╔════╝ ██║     ███║╚══██╔══╝██╔════╝██║  ██║      ██╔══██╗██║     ██╔══██╗╚██╗ ██╔╝██╔════╝██╔══██╗
██║  ███╗██║     ╚██║   ██║   ██║     ███████║█████╗██████╔╝██║     ███████║ ╚████╔╝ █████╗  ██████╔╝
██║   ██║██║      ██║   ██║   ██║     ██╔══██║╚════╝██╔═══╝ ██║     ██╔══██║  ╚██╔╝  ██╔══╝  ██╔══██╗
╚██████╔╝███████╗ ██║   ██║   ╚██████╗██║  ██║      ██║     ███████╗██║  ██║   ██║   ███████╗██║  ██║
 ╚═════╝ ╚══════╝ ╚═╝   ╚═╝    ╚═════╝╚═╝  ╚═╝      ╚═╝     ╚══════╝╚═╝  ╚═╝   ╚═╝   ╚══════╝╚═╝  ╚═╝
```

### `LOCAL AUDIO INTERFACE // 音楽 // CYBERPUNK & WEIRDCORE MUSIC PLAYER`

[![Flutter](https://img.shields.io/badge/Flutter-3.47%2B-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13%2B-0175C2?style=for-the-badge&logo=dart&logoColor=white)](https://dart.dev)
[![Engine](https://img.shields.io/badge/Audio-media__kit%20%2F%20libmpv-D45562?style=for-the-badge)](https://pub.dev/packages/media_kit)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20Windows%20%7C%20Linux-56B8B0?style=for-the-badge)](#сборка-и-запуск)

Атмосферный кросс-платформенный музыкальный плеер на Flutter в эстетике **Cyberpunk / Dark Minimal / Retro-Terminal / Weirdcore**.  
Работает на **Android** (MediaStore + системная шторка + верхний Dynamic Island) и на **Windows / Linux / macOS** (сканирование папок с собственным парсером ID3v2 / FLAC).

### Скачать готовые сборки

[![Download Android APK](https://img.shields.io/badge/Android-Скачать%20.APK-3DDC84?style=for-the-badge&logo=android&logoColor=white)](https://github.com/Dung-os/glitch_player/releases/latest/download/GlitchPlayer-Android.apk)
[![Download Windows x64](https://img.shields.io/badge/Windows%20x64-Скачать%20.ZIP-0078D6?style=for-the-badge&logo=windows&logoColor=white)](https://github.com/Dung-os/glitch_player/releases/latest/download/GlitchPlayer-Windows-x64.zip)
[![Download Linux x64](https://img.shields.io/badge/Linux%20x64-Скачать%20.TAR.GZ-FCC624?style=for-the-badge&logo=linux&logoColor=black)](https://github.com/Dung-os/glitch_player/releases/latest/download/GlitchPlayer-Linux-x64.tar.gz)

| Платформа | Файл релиза | Как запустить |
|---|---|---|
| **Android** | [`GlitchPlayer-Android.apk`](https://github.com/Dung-os/glitch_player/releases/latest/download/GlitchPlayer-Android.apk) | Установите APK на телефон (Android 7.0+) |
| **Windows (x64)** | [`GlitchPlayer-Windows-x64.zip`](https://github.com/Dung-os/glitch_player/releases/latest/download/GlitchPlayer-Windows-x64.zip) | Распакуйте архив и запустите `glitch_player.exe` |
| **Linux (x64)** | [`GlitchPlayer-Linux-x64.tar.gz`](https://github.com/Dung-os/glitch_player/releases/latest/download/GlitchPlayer-Linux-x64.tar.gz) | Установите `mpv` / `libmpv`, распакуйте и запустите `./glitch_player` |

[Все релизы и чейнджлоги →](https://github.com/Dung-os/glitch_player/releases/latest)

</div>

---

## Возможности

### Аудиодвижок и воспроизведение
- **`media_kit` (libmpv)** — стабильное кросс-платформенное воспроизведение локальной медиатеки (MP3, FLAC и др.) с `PlayerConfiguration` и нативными свойствами `libmpv`.
- **Crossfade (0–5 с)** — плавное затухание хвоста трека (`Curves.easeIn`) без изменения пользовательской громкости.
- **Gapless Playback** — бесшовное склеивание треков через `gapless-audio=yes/no`.
- **Эквалайзер** — пресеты `FLAT`, `BASS`, `VOCAL` напрямую через аудиофильтр `libmpv` (`af`).
- **Системная шторка и Audio Focus (Android 13/14/15 / HyperOS)** — интеграция `audio_service` + `audio_session` (`AudioSessionConfiguration.music()`): управление из шторки и с экрана блокировки, настраиваемый набор кнопок, авто-пауза при отключении наушников и звонках, встроенная диагностика в настройках.

### Верхний Dynamic Island (Android)
- Автоматически появляется вверху экрана при сворачивании плеера во время воспроизведения в виде **компактной капсулы (`184 × 38 dp`)** с мини-обложкой и живым 4-полосным эквалайзером.
- **По нажатию** раскрывается в карточку **`344 × 158 dp`** в стиле Dynamic Island с неоновым свечением, обложкой, `Prev / Play-Pause / Next / ♥` и прогресс-баром.
- **По нажатию на раскрытую карточку** разворачивает приложение и сразу открывает экран текущего трека.
- **Синхронизируется с темой приложения** (включая Soft и Contrast режимы) и автоматически исчезает при возврате в приложение или полном закрытии из Recents.

### Визуал, темы и караоке
- **4 темы × 2 режима интенсивности** (переключаются в `Настройки → Внешний вид`):
  - **Мягкие (`Soft`)** — спокойные приглушённые палитры, комфортные для OLED-экранов.
  - **Контрастные (`Contrast`)** — агрессивный кислотный неон, CRT-блики, двойное свечение обложки и живой **Blackwall** с дыханием барьера и падающими красными иероглифами.
  - Палитры: `DARK`, `CRT MONITOR`, `DAYCORE`, `BLACKWALL`.
- **Гибкая кастомизация**: прозрачность панелей (`40%–100%`), выбор моноширинного шрифта (`Share Tech Mono`, `JetBrains Mono`, `Fira Code`, `System Mono`) и размер обложки (`Компакт`, `Средняя`, `Большая`).
- **Посимвольное караоке (`KaraokeLyrics`)** — автоматическая подгрузка синхронизированных текстов из [LRCLIB](https://lrclib.net), собственный парсер LRC (`LyricsDocument`) и плавная 60fps-подсветка через `CustomPainter` + `RepaintBoundary` с перемоткой по тапу на строку.
- **GlitchCover & Win95-прогресс-бар** — глитч-переходы обложек с RGB-сплитом и терминальный прогресс-бар `█ / ░`.

### Умная библиотека, очередь и аналитика
- **Умная очередь `[ UP NEXT ]`** — перестановка треков перетаскиванием (drag-and-drop), переход к треку и удаление с синхронизацией `media_kit`.
- **Избранное** — отдельная таблица в SQLite (`favorites`), сердечко на экране трека, в списке и в островке, вкладка `[ FAVORITES ]`.
- **Плейлисты + Импорт Яндекс.Музыки** — быстрые коллекции (`Избранное` и `Up Next`), локальные папки в SQLite, импорт плейлистов Яндекс.Музыки (OAuth) с сохранением фильтра `STREAM / YANDEX`.
- **Аналитика прослушиваний (`fl_chart`)** — статистика за 7 / 30 / 180 / 365 дней, общее время, топ-5 треков и **круговая диаграмма топ-артистов**.
- **Инкрементальное сканирование и кэш** — мгновенный холодный старт из снапшота `LibraryCacheService`, переиспользование тегов MP3/FLAC по `mtime:size` на десктопе.

---

## Архитектура

```mermaid
flowchart LR
    UI["Widgets & Screens\n(Home / Player / Queue / Playlists / Settings / Analytics)"]
    APH["AudioPlayerHandler\n(ChangeNotifier + Play Analytics)"]
    CAH["CustomAudioHandler\n(BaseAudioHandler + audio_session + EQ / Crossfade / Gapless)"]
    MK["media_kit / libmpv"]
    OS["Android Media Session\n& Notification Shade"]
    OV["OverlayController ↔ overlayMain()\n(Top Dynamic Island)"]
    DB["DbHelper (SQLite / FFI)\nplaylists · favorites · play_history"]

    UI --> APH
    APH --> CAH
    CAH --> MK
    CAH --> OS
    APH --> DB
    APH --> OV
```

> **Строгое правило слоёв**: виджеты никогда не импортируют `media_kit` напрямую — всё взаимодействие идёт через `AudioPlayerHandler → CustomAudioHandler → media_kit`.

---

## Структура проекта

```text
lib/
├── main.dart                         # Точка входа (main + overlayMain + AudioService.init)
├── models/
│   ├── lyrics_document.dart          # Парсер LRC ([mm:ss.xx], [offset:], бинарный поиск)
│   ├── playlist_model.dart           # Playlist & PlaylistSong
│   └── song_model.dart               # Song
├── screens/
│   ├── home_screen.dart              # Медиатека (Tracks / Albums / Artists / Favorites)
│   ├── player_screen.dart            # Экран «Сейчас играет» + караоке + Next bar
│   ├── queue_screen.dart             # Умная очередь [ UP NEXT ] с drag-and-drop
│   ├── playlists_screen.dart         # Быстрые коллекции + локальные плейлисты + Яндекс
│   ├── playlist_detail_screen.dart   # Треки плейлиста + загрузка Jamendo
│   ├── settings_screen.dart          # Вкладки: Аудио / Внешний вид / Библиотека / Система
│   └── analytics_screen.dart         # Аналитика прослушиваний + fl_chart PieChart
├── services/
│   ├── app_settings.dart             # SharedPreferences (темы, EQ, crossfade, шрифт, прозрачность)
│   ├── audio_player_handler.dart     # UI-фасад + трекинг прослушиваний
│   ├── custom_audio_handler.dart     # media_kit + audio_service + audio_session
│   ├── overlay_service.dart          # Верхний Dynamic Island (pill ↔ expanded + bridge)
│   ├── db_helper.dart                # SQLite (Android) / sqflite_common_ffi (Desktop)
│   ├── desktop_library_service.dart  # Рекурсивный скан + ридер тегов ID3v2 / FLAC
│   ├── library_cache_service.dart    # Снапшоты библиотеки и кэш отпечатков файлов
│   ├── lyrics_service.dart           # LRCLIB API клиент
│   └── artwork_service.dart          # Встроенные обложки с кэшем
├── theme/
│   ├── app_theme.dart                # 4 палитры × Soft/Contrast + AppType
│   └── theme_controller.dart         # Контроллер активной темы
└── widgets/
    ├── atmosphere.dart               # Фоны, сканлайны, живой Blackwall-барьер
    ├── glitch_cover.dart             # Обложка с RGB-глитчем и неоновыми бликами
    ├── karaoke_lyrics.dart           # 60fps посимвольный караоке-рендерер
    ├── overlay_widget.dart           # UI верхнего Dynamic Island (второй FlutterEngine)
    ├── mini_player.dart              # Нижний мини-плеер
    ├── terminal_button.dart          # Контролы в стиле терминала
    └── win95_progress_bar.dart       # Сегментированный прогресс-бар
```

---

## Сборка и запуск

### Требования
- **Flutter** `3.47+` / **Dart** `3.13+`
- Для Android: Android SDK (API 24+, `compileSdk 37`) и реальное устройство для сканирования локальной медиатеки.
- Для Linux: `sudo apt install libmpv-dev mpv clang cmake ninja-build pkg-config libgtk-3-dev`
- Для Windows: Visual Studio с C++ Desktop Workload.

### Быстрый старт
```powershell
flutter pub get
flutter analyze
flutter test
flutter run
```

### Сборка релизов
```powershell
# Android APK (debug / release)
flutter build apk --debug
.\build_release.ps1 -Target apk

# Windows / Linux / все доступные таргеты хоста
.\build_release.ps1 -Target windows
.\build_release.ps1 -Target all
.\build_release.ps1 -SkipVersionBump -Target apk
```

---

## Настройка на Xiaomi / Poco / Redmi (HyperOS & MIUI)

На прошивках HyperOS/MIUI для стабильной работы **верхнего Dynamic Island** и **шторки уведомлений** в настройках приложения **Glitch Player** рекомендуется включить:
1. **Уведомления** — разрешить показ уведомлений и экран блокировки (в приложении есть быстрая кнопка `Настройки → Система → Настройки ОС`).
2. **Автозапуск** (*Autostart*) и **Отображение поверх других окон** (*Display pop-up windows while running in background*).
3. **Контроль активности** — *Нет ограничений*.

---

## Тестирование

```powershell
flutter test
```
Покрыты `LyricsService`, `AppSettings` (clamping, `ThemeIntensity`, безопасные дефолты), все 8 палитр `AppTheme` (`4 × Soft/Contrast`), `OverlayWidget` (компактная капсула `184×38` и раскрытая карточка `344×158`) и форматирование длительностей.
