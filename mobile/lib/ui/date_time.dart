import 'package:material_ui/material_ui.dart';

String formatDateTime(BuildContext context, DateTime d) {
  final l = MaterialLocalizations.of(context);
  final local = d.toLocal();
  return '${l.formatMediumDate(local)} '
      '${l.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

/// Date then time, within a year from now. Null if the user closes either picker.
Future<DateTime?> pickDateTime(BuildContext context, DateTime? current) async {
  final now = DateTime.now();
  // The picker refuses a starting value in the past (a room whose window is over)
  final initial = current != null && current.isAfter(now) ? current : now;
  final date = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: now,
    lastDate: now.add(const Duration(days: 365)),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}
