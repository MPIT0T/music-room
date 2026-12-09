import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/core/beacon_scanner.dart';

List<int> frame(String uuid, int minor) {
  final hex = uuid.replaceAll('-', '');
  return [
    0x02,
    0x15,
    for (var i = 0; i < 32; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
    0x00, // major
    0x01,
    minor >> 8, // minor
    minor & 0xFF,
    0xC5, // tx power
  ];
}

void main() {
  test('reads the minor of a frame with our UUID', () {
    expect(minorOf(frame(beaconUuid, 0)), 0);
    expect(minorOf(frame(beaconUuid, 4242)), 4242);
    expect(minorOf(frame(beaconUuid, 65535)), 65535);
  });

  test('ignores other beacons and other frames', () {
    expect(minorOf(frame('00000000-0000-0000-0000-000000000000', 7)), isNull);
    expect(minorOf([0x02, 0x15, 0x00]), isNull);
    expect(minorOf(frame(beaconUuid, 7)..[1] = 0x16), isNull);
  });
}
