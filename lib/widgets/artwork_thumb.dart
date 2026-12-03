import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/artwork_service.dart';
import '../theme/app_theme.dart';
import 'arasaka_placeholder.dart';

class ArtworkThumb extends StatefulWidget {
  final int songId;
  final double size;
  final bool active;

  const ArtworkThumb({
    super.key,
    required this.songId,
    this.size = 50,
    this.active = false,
  });

  @override
  State<ArtworkThumb> createState() => _ArtworkThumbState();
}

class _ArtworkThumbState extends State<ArtworkThumb> {
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ArtworkThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.songId != widget.songId) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final bytes = await ArtworkService.artworkFor(widget.songId);
    if (!mounted) return;
    setState(() {
      _bytes = bytes;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.neonColors;

    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        border: Border.all(
          color: widget.active ? colors.accentCyan : colors.hairline,
        ),
      ),
      child: _loading
          ? Center(
              child: SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: colors.accentCyan,
                ),
              ),
            )
          : (_bytes != null && _bytes!.isNotEmpty)
              ? Image.memory(
                  _bytes!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                )
              : const ArasakaPlaceholder(),
    );
  }
}