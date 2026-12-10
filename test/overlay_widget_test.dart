import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/services/overlay_service.dart';
import 'package:glitch_player/widgets/overlay_widget.dart';

void main() {
  test('OverlayAction parses expand, collapse, and favorite wire commands', () {
    expect(OverlayAction.fromWire('expand'), OverlayAction.expand);
    expect(OverlayAction.fromWire('collapse'), OverlayAction.collapse);
    expect(OverlayAction.fromWire('favorite'), OverlayAction.favorite);
    expect(OverlayAction.fromWire('openPlayer'), OverlayAction.openPlayer);
    expect(OverlayAction.fromWire('toggle'), OverlayAction.toggle);
    expect(OverlayAction.fromWire('unknown'), isNull);
  });

  test('OverlaySnapshot serializes and restores all island & theme fields', () {
    const OverlaySnapshot original = OverlaySnapshot(
      title: 'BLACKWALL PROTOCOL',
      artist: 'NETWATCH',
      playing: true,
      position: Duration(seconds: 42),
      duration: Duration(minutes: 3, seconds: 15),
      artworkPath: '/tmp/art.jpg',
      expanded: true,
      isFavorite: true,
      accentCyan: 0xFFD45562,
      accentPink: 0xFF9E4650,
      bgOverlay: 0xFF150C0E,
      textPrimary: 0xFFE8C8CC,
      textSecondary: 0xFFA87880,
      isBlackwall: true,
      isContrast: true,
    );

    final OverlaySnapshot restored = OverlaySnapshot.fromMap(original.toMap());
    expect(restored.title, original.title);
    expect(restored.artist, original.artist);
    expect(restored.playing, isTrue);
    expect(restored.position, original.position);
    expect(restored.duration, original.duration);
    expect(restored.artworkPath, original.artworkPath);
    expect(restored.expanded, isTrue);
    expect(restored.isFavorite, isTrue);
    expect(restored.accentCyan, 0xFFD45562);
    expect(restored.accentPink, 0xFF9E4650);
    expect(restored.bgOverlay, 0xFF150C0E);
    expect(restored.textPrimary, 0xFFE8C8CC);
    expect(restored.textSecondary, 0xFFA87880);
    expect(restored.isBlackwall, isTrue);
    expect(restored.isContrast, isTrue);

    final OverlaySnapshot collapsed = restored.copyWith(
      expanded: false,
      isFavorite: false,
      isContrast: false,
    );
    expect(collapsed.expanded, isFalse);
    expect(collapsed.isFavorite, isFalse);
    expect(collapsed.isContrast, isFalse);
    expect(collapsed.isBlackwall, isTrue);
    expect(collapsed.accentCyan, 0xFFD45562);
  });

  testWidgets('OverlayWidget renders compact pill without layout overflow', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = Size(
      OverlayService.compactWidthDp.toDouble(),
      OverlayService.compactHeightDp.toDouble(),
    );
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const OverlayApp(
        initialSnapshot: OverlaySnapshot(
          title: 'NEON STATIC OVERFLOW CHECK TRACK',
          playing: true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('NEON STATIC OVERFLOW CHECK TRACK'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('OverlayWidget renders expanded Dynamic Island card without overflow', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = Size(
      OverlayService.expandedWidthDp.toDouble(),
      OverlayService.expandedHeightDp.toDouble(),
    );
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const OverlayApp(
        initialSnapshot: OverlaySnapshot(
          title: 'BLACKWALL PROTOCOL',
          artist: 'NETWATCH // SECTOR 7',
          playing: true,
          position: Duration(seconds: 75),
          duration: Duration(minutes: 4, seconds: 5),
          expanded: true,
          isFavorite: true,
          isBlackwall: true,
          isContrast: true,
          accentCyan: 0xFFD45562,
          accentPink: 0xFF9E4650,
          bgOverlay: 0xFF150C0E,
          textPrimary: 0xFFE8C8CC,
          textSecondary: 0xFFA87880,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('BLACKWALL PROTOCOL'), findsOneWidget);
    expect(find.text('NETWATCH // SECTOR 7'), findsOneWidget);
    expect(find.text('01:15'), findsOneWidget);
    expect(find.text('04:05'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
