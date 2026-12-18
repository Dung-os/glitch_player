import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/artwork_service.dart';
import '../services/cyber_workshop_service.dart';
import '../theme/app_theme.dart';
import 'arasaka_placeholder.dart';

/// Displays track cover artwork with instant synchronous memory-cache reads,
/// live updates on custom cover / default cover changes, and configurable
/// corner clipping.
class ArtworkThumb extends StatefulWidget {
  final int songId;
  final double size;
  final bool active;
  final String? title;
  final String? artist;
  final String? coverUrl;
  final BorderRadius? borderRadius;
  final BoxFit fit;

  const ArtworkThumb({
    super.key,
    required this.songId,
    this.size = 50,
    this.active = false,
    this.title,
    this.artist,
    this.coverUrl,
    this.borderRadius,
    this.fit = BoxFit.cover,
  });

  @override
  State<ArtworkThumb> createState() => _ArtworkThumbState();
}

class _ArtworkThumbState extends State<ArtworkThumb> {
  Uint8List? _bytes;
  bool _resolved = false;
  int _requestId = 0;

  String? _lastDefaultCoverPath;
  bool _lastAutoFetch = true;

  bool get _useTrackLookup =>
      (widget.title != null && widget.artist != null) ||
      (widget.coverUrl != null && widget.coverUrl!.trim().isNotEmpty);

  String get _memoryKey => _useTrackLookup
      ? ArtworkService.trackMemoryKey(
          songId: widget.songId,
          title: widget.title,
          artist: widget.artist,
          coverUrl: widget.coverUrl,
        )
      : 'id:${widget.songId}';

  @override
  void initState() {
    super.initState();
    final CyberWorkshopService workshop = CyberWorkshopService.instance;
    _lastDefaultCoverPath = workshop.defaultCoverPath;
    _lastAutoFetch = workshop.autoFetchOnlineCovers;
    ArtworkService.revision.addListener(_onArtworkInvalidated);
    workshop.addListener(_onWorkshopChanged);
    _syncLoad(preferCache: true);
  }

  @override
  void didUpdateWidget(covariant ArtworkThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.songId != widget.songId ||
        oldWidget.title != widget.title ||
        oldWidget.artist != widget.artist ||
        oldWidget.coverUrl != widget.coverUrl) {
      _syncLoad(preferCache: true);
    }
  }

  @override
  void dispose() {
    _requestId++;
    ArtworkService.revision.removeListener(_onArtworkInvalidated);
    CyberWorkshopService.instance.removeListener(_onWorkshopChanged);
    super.dispose();
  }

  void _onArtworkInvalidated() {
    if (!mounted) return;
    _syncLoad(preferCache: false);
  }

  void _onWorkshopChanged() {
    if (!mounted) return;
    final CyberWorkshopService workshop = CyberWorkshopService.instance;
    if (_lastDefaultCoverPath == workshop.defaultCoverPath &&
        _lastAutoFetch == workshop.autoFetchOnlineCovers) {
      return;
    }
    _lastDefaultCoverPath = workshop.defaultCoverPath;
    _lastAutoFetch = workshop.autoFetchOnlineCovers;
    _syncLoad(preferCache: false);
  }

  void _syncLoad({required bool preferCache}) {
    final int req = ++_requestId;

    if (preferCache) {
      final Uint8List? cached = ArtworkService.cachedMemoryFor(_memoryKey);
      if (cached != null && cached.isNotEmpty) {
        _bytes = cached;
        _resolved = true;
        return;
      }
      _bytes = null;
      _resolved = false;
    }

    final Future<Uint8List?> future = _useTrackLookup
        ? ArtworkService.artworkForTrack(
            songId: widget.songId,
            title: widget.title ?? '',
            artist: widget.artist ?? '',
            coverUrl: widget.coverUrl,
          )
        : ArtworkService.artworkFor(widget.songId);

    future.then((Uint8List? bytes) {
      if (!mounted || req != _requestId) return;
      final Uint8List? nextBytes =
          (bytes != null && bytes.isNotEmpty) ? bytes : null;
      if (identical(_bytes, nextBytes) && _resolved) return;
      setState(() {
        _bytes = nextBytes;
        _resolved = true;
      });
    }).catchError((_) {
      if (!mounted || req != _requestId) return;
      if (!_resolved) {
        setState(() {
          _bytes = null;
          _resolved = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final BorderRadius resolvedRadius =
        widget.borderRadius ?? BorderRadius.zero;

    Widget content;
    if (_bytes != null && _bytes!.isNotEmpty) {
      content = Image.memory(
        _bytes!,
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.low,
      );
    } else if (_resolved) {
      content = const ArasakaPlaceholder();
    } else {
      // Quiet cyber surface while resolving uncached art to prevent spinner flashes.
      content = ColoredBox(color: colors.bgOverlay);
    }

    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: colors.bgOverlay,
        borderRadius: resolvedRadius,
        border: Border.all(
          color: widget.active ? colors.accentCyan : colors.hairline,
        ),
      ),
      child: resolvedRadius == BorderRadius.zero
          ? content
          : ClipRRect(
              borderRadius: resolvedRadius,
              child: content,
            ),
    );
  }
}
