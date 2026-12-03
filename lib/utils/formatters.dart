/// Formats a [Duration] as `mm:ss`, or `h:mm:ss` for long tracks.
String formatDuration(Duration duration) {
  final int safeSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final int hours = safeSeconds ~/ 3600;
  final int minutes = (safeSeconds % 3600) ~/ 60;
  final int seconds = safeSeconds % 60;

  final String paddedSeconds = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$paddedSeconds';
  }
  return '${minutes.toString().padLeft(2, '0')}:$paddedSeconds';
}
