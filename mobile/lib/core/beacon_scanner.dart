import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// UUID broadcast by every Music Room beacon; the minor tells the room apart.
const beaconUuid = '4f7fe330-c02d-430e-b5fe-67f21027ecbf';

const _appleCompanyId = 0x004C;

/// Minor of an iBeacon frame with our UUID, null for anything else.
/// Frame after the company ID: 02 15, UUID (16 bytes), major (2), minor (2), tx power (1).
@visibleForTesting
int? minorOf(List<int> data) {
  if (data.length < 23 || data[0] != 0x02 || data[1] != 0x15) return null;
  final uuid = data
      .sublist(2, 18)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  if (uuid != beaconUuid.replaceAll('-', '')) return null;
  return (data[20] << 8) | data[21];
}

/// Listens for a few seconds and returns the minors of the beacons heard.
/// Throws if Bluetooth is off or the permissions are refused.
Future<Set<int>> scanBeaconMinors({
  Duration duration = const Duration(seconds: 4),
}) async {
  final minors = <int>{};
  final sub = FlutterBluePlus.onScanResults.listen((results) {
    for (final r in results) {
      final data = r.advertisementData.manufacturerData[_appleCompanyId];
      final minor = data == null ? null : minorOf(data);
      if (minor != null) minors.add(minor);
    }
  });
  try {
    // Android only reports beacons to apps holding the location permission
    await FlutterBluePlus.startScan(
      timeout: duration,
      androidUsesFineLocation: true,
    );
    await FlutterBluePlus.isScanning.where((scanning) => !scanning).first;
  } finally {
    await sub.cancel();
  }
  return minors;
}
