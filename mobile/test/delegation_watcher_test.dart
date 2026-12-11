import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/data/models/device.dart';
import 'package:music_room/data/models/friend.dart';
import 'package:music_room/devices/delegation_watcher.dart';
import 'package:music_room/devices/devices_service.dart';

class FakeDevicesService extends Fake implements DevicesService {
  FakeDevicesService(this.ending);

  final List<ControlledDevice> ending;

  @override
  Future<List<ControlledDevice>> controllable() async => ending;
}

void main() {
  test('says once that a delegation ran out, even if still listed', () async {
    final expired = <String>[];
    final watcher = DelegationWatcher(
      devices: FakeDevicesService([
        ControlledDevice(
          deviceId: 'tv',
          deviceName: 'TV',
          owner: const UserSummary(userId: 'b', displayName: 'Bob'),
          expiresAt: DateTime.now().add(const Duration(milliseconds: 20)),
        ),
      ]),
      events: const Stream.empty(),
      onExpired: (d) => expired.add(d.deviceId),
    );
    addTearDown(watcher.dispose);

    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(expired, ['tv']);
  });
}
