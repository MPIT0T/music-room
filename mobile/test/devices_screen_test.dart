import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/data/models/device.dart';
import 'package:music_room/data/models/friend.dart';
import 'package:music_room/devices/devices_service.dart';
import 'package:music_room/ui/screens/profile/devices_screen.dart';

class FakeDevicesService implements DevicesService {
  var devices = [
    const Device(id: 'd0', name: 'Phone', online: true, current: true),
    const Device(id: 'd1', name: 'Alice PC', platform: 'web'),
  ];
  final renamed = <String>[];
  final signedOut = <String>[];
  var controlled = <ControlledDevice>[];
  DevicesFailure? failure;

  @override
  Future<List<Device>> list() async {
    if (failure != null) throw failure!;
    return devices;
  }

  @override
  Future<void> rename(String deviceId, String name) async {
    renamed.add('$deviceId $name');
    devices = [
      for (final d in devices)
        d.id == deviceId
            ? Device(id: d.id, name: name, platform: d.platform)
            : d,
    ];
  }

  @override
  Future<List<ControlledDevice>> controllable() async => controlled;

  @override
  Future<void> signOut(String deviceId) async => signedOut.add(deviceId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeDevicesService service;

  setUp(() => service = FakeDevicesService());

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: DevicesScreen(devices: service)));
    await tester.pumpAndSettle();
  }

  testWidgets('lists my devices with their state', (tester) async {
    await open(tester);

    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('This device · Online'), findsOneWidget);
    expect(find.text('Alice PC'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
  });

  testWidgets('renaming a device shows the new name', (tester) async {
    await open(tester);

    await tester.tap(find.byTooltip('Rename').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' Kitchen ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(service.renamed, ['d1 Kitchen']);
    expect(find.text('Kitchen'), findsOneWidget);
    expect(find.text('Alice PC'), findsNothing);
  });

  testWidgets('cancelling a rename changes nothing', (tester) async {
    await open(tester);

    await tester.tap(find.byTooltip('Rename').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(service.renamed, isEmpty);
  });

  testWidgets('another device can be signed out, after confirmation', (
    tester,
  ) async {
    await open(tester);

    // Only one button: this device logs out from the settings
    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();
    expect(service.signedOut, isEmpty);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();

    expect(service.signedOut, ['d1']);
  });

  testWidgets('lists the devices my friends let me control', (tester) async {
    service.controlled = const [
      ControlledDevice(
        deviceId: 'x',
        deviceName: 'Bob TV',
        owner: UserSummary(userId: 'b', displayName: 'Bob'),
      ),
    ];
    await open(tester);

    expect(find.text('Devices I can control'), findsOneWidget);
    expect(find.text('Bob TV (Bob)'), findsOneWidget);
    expect(find.text('Offline · Until removed'), findsOneWidget);
  });

  testWidgets('shows the reason when the list cannot be loaded', (
    tester,
  ) async {
    service.failure = const DevicesFailure('network_error', 'Cannot reach it.');
    await open(tester);

    expect(find.text('Cannot reach it.'), findsOneWidget);
  });
}
