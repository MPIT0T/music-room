import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/ui/format.dart';

void main() {
  test('formatDuration', () {
    expect(formatDuration(const Duration(seconds: 7)), '0:07');
    expect(formatDuration(const Duration(minutes: 3, seconds: 12)), '3:12');
    expect(
      formatDuration(const Duration(hours: 1, minutes: 3, seconds: 7)),
      '1:03:07',
    );
  });
}
