import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/services/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AppSettings.instance.resetToDefaults();
  });

  test('defaults: overlay auto-show is off, favorite shade button on, theme intensity soft', () {
    final AppSettings s = AppSettings.instance;
    expect(s.overlayAutoShow, isFalse);
    expect(s.notificationButtonEnabled(NotificationButton.favorite), isTrue);
    expect(s.notificationButtonEnabled(NotificationButton.shuffle), isTrue);
    expect(s.themeIntensity, ThemeIntensity.soft);
    expect(AppSettings.crossfadeMinSeconds, 0);
    expect(AppSettings.crossfadeMaxSeconds, 10);
    expect(s.crossfadeSeconds, inInclusiveRange(0, 10));
    expect(s.equalizerPreset, EqualizerPreset.flat);
    expect(s.fontPreset, AppFontPreset.shareTechMono);
    expect(s.coverSize, CoverSizePreset.medium);
    expect(s.uiOpacity, inInclusiveRange(0.4, 1.0));
  });

  test('clamps crossfade (0..10), uiOpacity (0.4..1.0), toggles ThemeIntensity and resets cleanly', () async {
    final AppSettings s = AppSettings.instance;

    await s.setCrossfadeSeconds(99);
    expect(s.crossfadeSeconds, 10);
    await s.setCrossfadeSeconds(-3);
    expect(s.crossfadeSeconds, 0);

    await s.setUiOpacity(0.1);
    expect(s.uiOpacity, AppSettings.uiOpacityMin);
    await s.setUiOpacity(2.5);
    expect(s.uiOpacity, AppSettings.uiOpacityMax);

    await s.setEqualizerPreset(EqualizerPreset.bass);
    expect(s.equalizerPreset, EqualizerPreset.bass);
    await s.setFontPreset(AppFontPreset.jetBrainsMono);
    expect(s.fontPreset, AppFontPreset.jetBrainsMono);
    await s.setCoverSize(CoverSizePreset.large);
    expect(s.coverSize, CoverSizePreset.large);
    await s.setThemeIntensity(ThemeIntensity.contrast);
    expect(s.themeIntensity, ThemeIntensity.contrast);
    await s.setOverlayAutoShow(true);
    expect(s.overlayAutoShow, isTrue);

    await s.resetToDefaults();
    expect(s.equalizerPreset, EqualizerPreset.flat);
    expect(s.fontPreset, AppFontPreset.shareTechMono);
    expect(s.coverSize, CoverSizePreset.medium);
    expect(s.themeIntensity, ThemeIntensity.soft);
    expect(s.overlayAutoShow, isFalse);
    expect(s.uiOpacity, closeTo(0.85, 0.001));
  });
}
