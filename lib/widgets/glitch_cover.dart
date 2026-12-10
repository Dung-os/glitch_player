import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'arasaka_placeholder.dart';

/// Isolates the red channel while keeping alpha untouched. This is the same
/// `ColorFilter.matrix` data that `ColorFiltered` consumes, used here with
/// `BlendMode.screen` so the shifted channel glows instead of covering the base.
const List<double> _redChannel = <double>[
  1, 0, 0, 0, 0, //
  0, 0, 0, 0, 0, //
  0, 0, 0, 0, 0, //
  0, 0, 0, 1, 0,
];

/// Isolates the green + blue channels (cyan/teal ghost).
const List<double> _cyanChannel = <double>[
  0, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0,
];

/// A saturation/contrast boost matrix used to punch up the frame during the
/// glitch flash. Applied through `ColorFiltered` to make the whole frame pop.
const List<double> _boostMatrix = <double>[
  1.4, 0, 0, 0, -32, //
  0, 1.4, 0, 0, -32, //
  0, 0, 1.4, 0, -32, //
  0, 0, 0, 1, 0,
];

class GlitchCover extends StatefulWidget {
  const GlitchCover({
    super.key,
    required this.artwork,
    required this.trigger,
    this.loading = false,
  });

  final Uint8List? artwork;
  final int trigger;
  final bool loading;

  @override
  State<GlitchCover> createState() => _GlitchCoverState();
}

class _GlitchCoverState extends State<GlitchCover>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  Timer? _glitchTimer;
  bool _showGlitch = false;
  final math.Random _random = math.Random();

  // Decoded artwork used by the RGB-split painter. Decoding happens once per
  // artwork change so the glitch can draw the raw pixels with screen blending.
  ui.Image? _decodedImage;
  Uint8List? _decodedBytes;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _decode(widget.artwork);
    _triggerGlitch();
  }

  @override
  void didUpdateWidget(covariant GlitchCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.artwork, widget.artwork)) {
      _decode(widget.artwork);
    }
    if (oldWidget.trigger != widget.trigger) {
      _triggerGlitch();
    }
  }

  Future<void> _decode(Uint8List? bytes) async {
    if (bytes == null || bytes.isEmpty || identical(bytes, _decodedBytes)) {
      return;
    }
    _decodedBytes = bytes;
    try {
      final ui.Codec codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      final ui.Image? previous = _decodedImage;
      _decodedImage = frame.image;
      previous?.dispose();
    } catch (_) {
      // Decoding is best-effort. On failure the glitch still shakes and tears,
      // it simply skips the chromatic split.
    }
  }

  void _triggerGlitch() {
    _glitchTimer?.cancel();
    if (!mounted) return;

    setState(() => _showGlitch = true);
    _controller.forward(from: 0);

    _glitchTimer = Timer(const Duration(milliseconds: 380), () {
      if (mounted) setState(() => _showGlitch = false);
    });
  }

  @override
  void dispose() {
    _glitchTimer?.cancel();
    _controller.dispose();
    _decodedImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;

    return Container(
      decoration: BoxDecoration(
        border: Border.all(
          color: colors.accentCyan.withValues(alpha: contrast ? 0.75 : 0.4),
          width: 2,
        ),
        boxShadow: contrast
            ? <BoxShadow>[
                BoxShadow(
                  color: colors.accentCyan.withValues(alpha: 0.34),
                  blurRadius: 24,
                  spreadRadius: 2,
                  offset: const Offset(-2, -2),
                ),
                BoxShadow(
                  color: colors.accentPink.withValues(alpha: 0.28),
                  blurRadius: 26,
                  spreadRadius: 1,
                  offset: const Offset(3, 3),
                ),
              ]
            : <BoxShadow>[
                BoxShadow(
                  color: colors.accentCyan.withValues(alpha: 0.15),
                  blurRadius: 20,
                  spreadRadius: 2,
                ),
              ],
      ),
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.artwork != null && widget.artwork!.isNotEmpty)
              _buildArtwork(widget.artwork!)
            else
              const ArasakaPlaceholder(),

            if (_showGlitch)
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => _buildGlitch(colors),
              ),

            if (widget.loading) _buildLoadingOverlay(colors),

            _buildCorners(colors),
          ],
        ),
      ),
    );
  }

  Widget _buildGlitch(NeonColors colors) {
    // Strong shake: the whole frame is displaced by -10..10 px on each axis.
    final double shakeX = (_random.nextDouble() - 0.5) * 20;
    final double shakeY = (_random.nextDouble() - 0.5) * 20;
    // Horizontal split for the red/cyan channels.
    final double split = (_random.nextDouble() - 0.5) * 16;

    return Transform.translate(
      offset: Offset(shakeX, shakeY),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (colors.isBlackwall)
            CustomPaint(
              painter: _BlackwallNoisePainter(random: _random, colors: colors),
            )
          else ...<Widget>[
            if (_decodedImage != null)
              CustomPaint(
                painter: _RgbSplitPainter(image: _decodedImage!, split: split),
              ),
            CustomPaint(
              painter: _GlitchSlicePainter(random: _random, colors: colors),
            ),
            // A quick color-boost flash applied through ColorFiltered.
            ColorFiltered(
              colorFilter: const ColorFilter.matrix(_boostMatrix),
              child: Container(
                color: colors.accentCyan.withValues(alpha: 0.04),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildArtwork(Uint8List bytes) {
    return Image.memory(
      bytes,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.low,
    );
  }

  Widget _buildLoadingOverlay(NeonColors colors) {
    return Container(
      color: colors.bgOverlay.withValues(alpha: 0.7),
      child: Center(
        child: Text(
          '[ LOADING ]',
          style: AppType.mono(
            size: 12,
            color: colors.accentCyan,
            letterSpacing: 2,
          ),
        ),
      ),
    );
  }

  Widget _buildCorners(NeonColors colors) {
    const double len = 20;
    const double thick = 2;
    final Color color = colors.accentCyan;

    return Stack(
      children: [
        Positioned(
            top: 0, left: 0, child: Container(width: len, height: thick, color: color)),
        Positioned(
            top: 0, left: 0, child: Container(width: thick, height: len, color: color)),
        Positioned(
            top: 0, right: 0, child: Container(width: len, height: thick, color: color)),
        Positioned(
            top: 0, right: 0, child: Container(width: thick, height: len, color: color)),
        Positioned(
            bottom: 0, left: 0, child: Container(width: len, height: thick, color: color)),
        Positioned(
            bottom: 0, left: 0, child: Container(width: thick, height: len, color: color)),
        Positioned(
            bottom: 0, right: 0, child: Container(width: len, height: thick, color: color)),
        Positioned(
            bottom: 0, right: 0, child: Container(width: thick, height: len, color: color)),
      ],
    );
  }
}

/// Draws the artwork, then layers a red channel shifted one way and a cyan
/// channel shifted the other way, composited with `BlendMode.screen`.
class _RgbSplitPainter extends CustomPainter {
  _RgbSplitPainter({required this.image, required this.split});

  final ui.Image image;
  final double split;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final Rect dst = _coverRect(size);
    final Paint basePaint = Paint()..filterQuality = FilterQuality.low;

    canvas.drawImageRect(image, src, dst, basePaint);

    canvas.saveLayer(Offset.zero & size, Paint()..blendMode = BlendMode.screen);
    canvas.drawImageRect(
      image,
      src,
      dst.shift(Offset(split, 0)),
      Paint()
        ..colorFilter = const ColorFilter.matrix(_redChannel)
        ..filterQuality = FilterQuality.low,
    );
    canvas.restore();

    canvas.saveLayer(Offset.zero & size, Paint()..blendMode = BlendMode.screen);
    canvas.drawImageRect(
      image,
      src,
      dst.shift(Offset(-split, 0)),
      Paint()
        ..colorFilter = const ColorFilter.matrix(_cyanChannel)
        ..filterQuality = FilterQuality.low,
    );
    canvas.restore();
  }

  Rect _coverRect(Size size) {
    final double scale = math.max(
      size.width / image.width,
      size.height / image.height,
    );
    final double w = image.width * scale;
    final double h = image.height * scale;
    return Rect.fromLTWH((size.width - w) / 2, (size.height - h) / 2, w, h);
  }

  @override
  bool shouldRepaint(covariant _RgbSplitPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.split != split;
}

/// Paints random horizontal "tear" bars in white/neon colors, shifted sideways
/// so they look like a broken interlaced signal.
class _GlitchSlicePainter extends CustomPainter {
  _GlitchSlicePainter({required this.random, required this.colors});

  final math.Random random;
  final NeonColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final int count = 4 + random.nextInt(6);
    for (int i = 0; i < count; i++) {
      final double y = random.nextDouble() * size.height;
      final double h = 1 + random.nextDouble() * 4;
      final double shift = (random.nextDouble() - 0.5) * size.width * 0.6;
      final double w = size.width * (0.25 + random.nextDouble() * 0.75);
      final Paint paint = Paint()
        ..color =
            _pickColor().withValues(alpha: 0.55 + random.nextDouble() * 0.45);
      canvas.drawRect(Rect.fromLTWH(shift, y, w, h), paint);
    }
  }

  Color _pickColor() {
    switch (random.nextInt(4)) {
      case 0:
        return Colors.white;
      case 1:
        return colors.accentCyan;
      case 2:
        return colors.accentPink;
      default:
        return const Color(0xFF39FF14);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

/// Red digital noise for the Blackwall theme: horizontal tears, vertical
/// "barrier" streaks and a flicker sweep — fragmented red/black energy.
class _BlackwallNoisePainter extends CustomPainter {
  _BlackwallNoisePainter({required this.random, required this.colors});

  final math.Random random;
  final NeonColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    // Horizontal tears / fragmentation.
    final int slices = 5 + random.nextInt(8);
    for (int i = 0; i < slices; i++) {
      final double y = random.nextDouble() * size.height;
      final double h = 1 + random.nextDouble() * 5;
      final double shift = (random.nextDouble() - 0.5) * size.width * 0.7;
      final double w = size.width * (0.2 + random.nextDouble() * 0.8);
      final Paint paint = Paint()
        ..color =
            _red().withValues(alpha: 0.4 + random.nextDouble() * 0.6);
      canvas.drawRect(Rect.fromLTWH(shift, y, w, h), paint);
    }

    // Vertical digital-barrier streaks.
    final int bars = 3 + random.nextInt(5);
    for (int i = 0; i < bars; i++) {
      final double x = random.nextDouble() * size.width;
      final double w = 1 + random.nextDouble() * 3;
      final Paint paint = Paint()
        ..color = _red().withValues(alpha: 0.15 + random.nextDouble() * 0.3);
      canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), paint);
    }

    // Flicker sweep.
    if (random.nextBool()) {
      final double y = random.nextDouble() * size.height;
      canvas.drawRect(
        Rect.fromLTWH(0, y, size.width, 1 + random.nextDouble() * 2),
        Paint()..color = colors.accentCyan.withValues(alpha: 0.1),
      );
    }
  }

  Color _red() {
    switch (random.nextInt(3)) {
      case 0:
        return colors.accentCyan; // #FF0033
      case 1:
        return colors.textPrimary; // #FF4444
      default:
        return const Color(0xFF660000);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
