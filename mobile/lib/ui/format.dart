import 'package:material_ui/material_ui.dart';

/// 3:07 for a track, 1:03:07 past one hour.
String formatDuration(Duration d) {
  final sec = (d.inSeconds % 60).toString().padLeft(2, '0');
  if (d.inHours == 0) return '${d.inMinutes}:$sec';
  final min = (d.inMinutes % 60).toString().padLeft(2, '0');
  return '${d.inHours}:$min:$sec';
}

/// The icon of a device, from the platform the API reports (android, ios or web).
IconData deviceIcon(String platform) => switch (platform) {
  'web' => Icons.language,
  'ios' => Icons.phone_iphone,
  _ => Icons.phone_android,
};
