import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/data/models/device.dart';
import 'package:music_room/devices/devices_service.dart';
import 'package:music_room/ui/screens/room/play_device_sheet.dart';

class FakeDevicesService implements DevicesService {
  final played = <String>[];
  DevicesFailure? failure;

  @override
  Future<List<Device>> list() async => const [
    Device(id: 'd0', name: 'Phone', online: true, current: true),
    Device(id: 'd1', name: 'Alice PC', platform: 'web', online: true),
    Device(id: 'd2', name: 'Old tablet'),
  ];

  @override
  Future<void> playOn(String roomId, String deviceId) async {
    if (failure != null) throw failure!;
    played.add('$roomId $deviceId');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeDevicesService devices;

  setUp(() => devices = FakeDevicesService());

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showPlayDeviceSheet(
                context,
                roomId: 'r1',
                activeDeviceId: 'd0',
                devices: devices,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('says which device plays and which are offline', (tester) async {
    await open(tester);

    expect(find.text('Playing now'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget); // Alice PC
    expect(find.text('Offline'), findsOneWidget); // Old tablet
  });

  testWidgets('picking an online device moves the sound there', (tester) async {
    await open(tester);

    await tester.tap(find.text('Alice PC'));
    await tester.pumpAndSettle();

    expect(devices.played, ['r1 d1']);
    expect(find.text('Play on'), findsNothing); // the sheet closed
  });

  testWidgets('an offline device cannot be picked', (tester) async {
    await open(tester);

    await tester.tap(find.text('Old tablet'));
    await tester.pumpAndSettle();

    expect(devices.played, isEmpty);
  });

  testWidgets('a refusal stays in the sheet', (tester) async {
    devices.failure = const DevicesFailure(
      'device_offline',
      'This device is offline. Open the app on it first.',
    );
    await open(tester);

    await tester.tap(find.text('Alice PC'));
    await tester.pumpAndSettle();

    expect(find.textContaining('offline. Open the app'), findsOneWidget);
    expect(find.text('Play on'), findsOneWidget);
  });
}
