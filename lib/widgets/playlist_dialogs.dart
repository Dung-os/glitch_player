import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/playlist_model.dart';
import '../theme/app_theme.dart';
import 'terminal_button.dart';

class PlaylistPickerChoice {
  const PlaylistPickerChoice.existing(this.playlistId) : createNew = false;
  const PlaylistPickerChoice.createNew() : playlistId = null, createNew = true;
  final int? playlistId;
  final bool createNew;
}

Future<String?> showPlaylistNameDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    barrierColor: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.6),
    builder: (BuildContext context) => const _PlaylistNameDialog(),
  );
}

Future<PlaylistPickerChoice?> showPlaylistPickerDialog(
  BuildContext context, {
  required List<Playlist> playlists,
  required String trackTitle,
}) {
  return showDialog<PlaylistPickerChoice>(
    context: context,
    barrierColor: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.6),
    builder: (BuildContext context) =>
        _PlaylistPickerDialog(playlists: playlists, trackTitle: trackTitle),
  );
}

Future<Map<String, String>?> showYandexPlaylistPickerDialog(
  BuildContext context, {
  required List<Map<String, String>> playlists,
}) {
  return showDialog<Map<String, String>>(
    context: context,
    barrierColor: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.6),
    builder: (BuildContext context) =>
        _YandexPlaylistPickerDialog(playlists: playlists),
  );
}

class _YandexPlaylistPickerDialog extends StatelessWidget {
  const _YandexPlaylistPickerDialog({required this.playlists});
  final List<Map<String, String>> playlists;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    return _TerminalDialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.65),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('[ YANDEX PLAYLISTS ]', style: AppType.pixel(size: 26, height: 0.95, color: colors.textPrimary, letterSpacing: 1.2)),
            const SizedBox(height: 4),
            Text('CLOUD IMPORT // 音楽', style: AppType.mono(size: 8, color: colors.accentPink.withValues(alpha: 0.7), letterSpacing: 1.2)),
            const SizedBox(height: 14),
            Flexible(
              child: playlists.isEmpty
                  ? Center(child: Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Text('[ NO YANDEX PLAYLISTS ]', style: AppType.mono(size: 10, color: colors.textSecondary, letterSpacing: 1.1))))
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: playlists.length,
                      // 🎯 ИСПРАВЛЕНО
                      separatorBuilder: (_, __) => Divider(height: 1, color: colors.hairline),
                      itemBuilder: (BuildContext context, int index) {
                        final Map<String, String> playlist = playlists[index];
                        final String count = playlist['track_count'] ?? '?';
                        return InkWell(
                          onTap: () => Navigator.of(context).pop(playlist),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            child: Row(
                              children: <Widget>[
                                Icon(Icons.cloud_download_outlined, size: 20, color: colors.accentCyan),
                                const SizedBox(width: 10),
                                Expanded(child: Text(playlist['title'] ?? 'UNTITLED PLAYLIST', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 12, color: colors.textPrimary))),
                                Text('$count TRK', style: AppType.mono(size: 8, color: colors.textSecondary, letterSpacing: 0.7)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(foregroundColor: colors.textSecondary),
                child: Text('[ CANCEL ]', style: AppType.mono(size: 9, letterSpacing: 0.8)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog();
  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _showError = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _showError = true);
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    return _TerminalDialog(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('[ NEW PLAYLIST ]', style: AppType.pixel(size: 26, height: 0.95, color: colors.textPrimary, letterSpacing: 1.4)),
            const SizedBox(height: 5),
            Text('LOCAL ARCHIVE // 音楽', style: AppType.mono(size: 8, color: colors.accentPink.withValues(alpha: 0.7), letterSpacing: 1.4)),
            const SizedBox(height: 18),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: 40,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: AppType.mono(size: 13, color: colors.textPrimary),
              cursorColor: colors.accentCyan,
              decoration: InputDecoration(
                hintText: 'PLAYLIST_NAME',
                hintStyle: AppType.mono(size: 12, color: colors.textSecondary.withValues(alpha: 0.6), letterSpacing: 1),
                counterStyle: AppType.mono(size: 8, color: colors.textSecondary),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: colors.hairline)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: colors.accentCyan, width: 1.2)),
              ),
            ),
            if (_showError) ...<Widget>[
              const SizedBox(height: 2),
              Text('[ NAME REQUIRED ]', style: AppType.mono(size: 8, color: colors.accentPink, letterSpacing: 1.1)),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(foregroundColor: colors.textSecondary),
                  child: Text('[ CANCEL ]', style: AppType.mono(size: 9, letterSpacing: 0.8)),
                ),
                const SizedBox(width: 8),
                TerminalButton(label: '[ CREATE ]', compact: true, filled: true, onPressed: _submit),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistPickerDialog extends StatelessWidget {
  const _PlaylistPickerDialog({required this.playlists, required this.trackTitle});
  final List<Playlist> playlists;
  final String trackTitle;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    return _TerminalDialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.65),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('[ ADD TO PLAYLIST ]', style: AppType.pixel(size: 26, height: 0.95, color: colors.textPrimary, letterSpacing: 1.2)),
            const SizedBox(height: 4),
            Text(trackTitle.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 8, color: colors.accentPink.withValues(alpha: 0.7), letterSpacing: 1.1)),
            const SizedBox(height: 14),
            Flexible(
              child: playlists.isEmpty
                  ? Center(child: Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Text('[ NO PLAYLISTS YET ]', style: AppType.mono(size: 10, color: colors.textSecondary, letterSpacing: 1.2))))
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: playlists.length,
                      // 🎯 ИСПРАВЛЕНО
                      separatorBuilder: (_, __) => Divider(height: 1, color: colors.hairline),
                      itemBuilder: (BuildContext context, int index) {
                        final Playlist playlist = playlists[index];
                        return InkWell(
                          onTap: () => Navigator.of(context).pop(PlaylistPickerChoice.existing(playlist.id)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            child: Row(
                              children: <Widget>[
                                Icon(Icons.folder_outlined, size: 20, color: colors.accentCyan),
                                const SizedBox(width: 10),
                                Expanded(child: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 12, color: colors.textPrimary))),
                                Text('${playlist.trackCount.toString().padLeft(2, '0')} TRK', style: AppType.mono(size: 8, color: colors.textSecondary, letterSpacing: 0.7)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(child: TerminalButton(label: '[ + NEW PLAYLIST ]', compact: true, filled: true, onPressed: () => Navigator.of(context).pop(const PlaylistPickerChoice.createNew()))),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(foregroundColor: colors.textSecondary),
                  child: Text('[ CANCEL ]', style: AppType.mono(size: 9, letterSpacing: 0.8)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TerminalDialog extends StatelessWidget {
  const _TerminalDialog({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final double width = math.min(420, MediaQuery.sizeOf(context).width - 48);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: SizedBox(
        width: width,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.bgOverlay,
            border: Border.all(color: colors.accentCyan.withValues(alpha: 0.35)),
            boxShadow: <BoxShadow>[BoxShadow(color: colors.accentCyan.withValues(alpha: 0.08), blurRadius: 30)],
          ),
          child: Padding(padding: const EdgeInsets.fromLTRB(18, 18, 18, 14), child: child),
        ),
      ),
    );
  }
}