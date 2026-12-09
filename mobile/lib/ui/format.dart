/// 3:07 for a track, 1:03:07 past one hour.
String formatDuration(Duration d) {
  final sec = (d.inSeconds % 60).toString().padLeft(2, '0');
  if (d.inHours == 0) return '${d.inMinutes}:$sec';
  final min = (d.inMinutes % 60).toString().padLeft(2, '0');
  return '${d.inHours}:$min:$sec';
}
