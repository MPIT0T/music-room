import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/data/models/device.dart';
import 'package:music_room/data/models/friend.dart';
import 'package:music_room/devices/devices_service.dart';
import 'package:music_room/friends/friends_service.dart';
import 'package:music_room/ui/screens/room/share_control_sheet.dart';

const bob = UserSummary(userId: 'u1', displayName: 'Bob');
const chloe = UserSummary(userId: 'u2', displayName: 'Chloe');

// Fakes: answer from memory and record the actions
class FakeDevicesService implements DevicesService {
  final delegations_ = <Delegation>[];
  final actions = <String>[];
  final ends = <DateTime?>[]; // expiresAt of each grant
  DevicesFailure? failure;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<List<Device>> list() async => [
    const Device(id: 'd0', name: 'Phone'),
    const Device(id: 'd1', name: 'Alice PC'),
  ];

  @override
  Future<List<Delegation>> delegations(String deviceId) async =>
      List.of(delegations_);

  @override
  Future<void> grant(
    String deviceId,
    String userId, {
    DateTime? expiresAt,
  }) async {
    if (failure != null) throw failure!;
    actions.add('grant $deviceId $userId');
    ends.add(expiresAt);
    // Like the server: granting again replaces the end date
    delegations_.removeWhere((d) => d.user.userId == userId);
    delegations_.add(
      Delegation(
        user: [bob, chloe].firstWhere((u) => u.userId == userId),
        expiresAt: expiresAt,
      ),
    );
  }

  @override
  Future<void> revoke(String deviceId, String userId) async {
    actions.add('revoke $deviceId $userId');
    delegations_.removeWhere((d) => d.user.userId == userId);
  }
}

class FakeFriendsService implements FriendsService {
  @override
  Future<List<UserSummary>> list() async => [bob, chloe];

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeDevicesService devices;
  late StreamController<RealtimeEvent> events;
  var addFriendTapped = false;

  setUp(() {
    devices = FakeDevicesService();
    events = StreamController<RealtimeEvent>.broadcast();
    addTearDown(events.close);
    addFriendTapped = false;
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showShareControlSheet(
                context,
                deviceId: 'd1',
                onAddFriend: () => addFriendTapped = true,
                devices: devices,
                friends: FakeFriendsService(),
                events: events.stream,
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

  Finder tile(String name) => find.widgetWithText(ListTile, name);

  bool isOn(WidgetTester tester, String name) => tester
      .widget<Switch>(
        find.descendant(of: tile(name), matching: find.byType(Switch)),
      )
      .value;

  Future<void> tapSwitch(WidgetTester tester, String name) async {
    await tester.tap(
      find.descendant(of: tile(name), matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('names the device and lists my friends', (tester) async {
    await open(tester);

    expect(find.textContaining('On Alice PC'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('Chloe'), findsOneWidget);
    expect(isOn(tester, 'Bob'), isFalse);
  });

  testWidgets('the friends who already have the control are on', (
    tester,
  ) async {
    devices.delegations_.add(const Delegation(user: chloe));
    await open(tester);

    expect(isOn(tester, 'Bob'), isFalse);
    expect(isOn(tester, 'Chloe'), isTrue);
    expect(find.text('Until you remove it'), findsOneWidget);
  });

  testWidgets('an expired delegation counts as off', (tester) async {
    devices.delegations_.add(
      Delegation(
        user: bob,
        expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
      ),
    );
    await open(tester);

    expect(isOn(tester, 'Bob'), isFalse);
  });

  testWidgets('a delegation with an end date shows it', (tester) async {
    devices.delegations_.add(
      Delegation(
        user: bob,
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      ),
    );
    await open(tester);

    expect(isOn(tester, 'Bob'), isTrue);
    expect(find.textContaining('Until'), findsOneWidget);
  });

  testWidgets('switching on asks how long, then grants with that end', (
    tester,
  ) async {
    await open(tester);

    await tapSwitch(tester, 'Bob');
    expect(find.text('Give control for'), findsOneWidget);
    expect(devices.actions, isEmpty); // nothing sent before the choice
    await choose(tester, '1 hour');

    expect(devices.actions, ['grant d1 u1']);
    final end = devices.ends.single!;
    expect(end.difference(DateTime.now()).inMinutes, inInclusiveRange(58, 60));
    expect(isOn(tester, 'Bob'), isTrue);
  });

  testWidgets('24 hours gives a day', (tester) async {
    await open(tester);

    await tapSwitch(tester, 'Bob');
    await choose(tester, '24 hours');

    expect(
      devices.ends.single!.difference(DateTime.now()).inHours,
      inInclusiveRange(23, 24),
    );
  });

  testWidgets('"Until I remove it" sends no end date', (tester) async {
    await open(tester);

    await tapSwitch(tester, 'Bob');
    await choose(tester, 'Until I remove it');

    expect(devices.ends, [null]);
    expect(isOn(tester, 'Bob'), isTrue);
    expect(find.text('Until you remove it'), findsOneWidget);
  });

  testWidgets('closing the duration dialog gives nothing', (tester) async {
    await open(tester);

    await tapSwitch(tester, 'Bob');
    await tester.tapAt(const Offset(5, 5)); // outside the dialog
    await tester.pumpAndSettle();

    expect(devices.actions, isEmpty);
    expect(isOn(tester, 'Bob'), isFalse);
  });

  testWidgets('tapping a friend who has the control changes the duration', (
    tester,
  ) async {
    devices.delegations_.add(const Delegation(user: bob));
    await open(tester);

    await tester.tap(tile('Bob'));
    await tester.pumpAndSettle();
    await choose(tester, '1 hour');

    expect(devices.actions, ['grant d1 u1']);
    expect(devices.ends.single, isNotNull);
    expect(isOn(tester, 'Bob'), isTrue);
    expect(find.text('Until you remove it'), findsNothing);
  });

  testWidgets('switching off takes it back without asking', (tester) async {
    devices.delegations_.add(const Delegation(user: bob));
    await open(tester);

    await tapSwitch(tester, 'Bob');

    expect(find.text('Give control for'), findsNothing);
    expect(devices.actions, ['revoke d1 u1']);
    expect(isOn(tester, 'Bob'), isFalse);
  });

  testWidgets('a refused grant shows the reason and leaves the switch off', (
    tester,
  ) async {
    devices.failure = const DevicesFailure(
      'not_friend',
      'Only your friends can control your music.',
    );
    await open(tester);

    await tapSwitch(tester, 'Bob');
    await choose(tester, 'Until I remove it');

    expect(
      find.text('Only your friends can control your music.'),
      findsOneWidget,
    );
    expect(isOn(tester, 'Bob'), isFalse);
  });

  testWidgets('delegations.changed updates the switches at once', (
    tester,
  ) async {
    await open(tester);
    expect(isOn(tester, 'Bob'), isFalse);

    // Changed from elsewhere: the friend gave it up, or another device of mine granted it
    devices.delegations_.add(const Delegation(user: bob));
    events.add(RealtimeEvent(event: 'delegations.changed'));
    await tester.pumpAndSettle();
    expect(isOn(tester, 'Bob'), isTrue);

    devices.delegations_.clear();
    events.add(RealtimeEvent(event: 'delegations.changed'));
    await tester.pumpAndSettle();
    expect(isOn(tester, 'Bob'), isFalse);
  });

  testWidgets('another event does not reload anything', (tester) async {
    await open(tester);

    devices.delegations_.add(const Delegation(user: bob));
    events.add(RealtimeEvent(event: 'friends.changed'));
    await tester.pumpAndSettle();

    expect(isOn(tester, 'Bob'), isFalse);
  });

  testWidgets('Add a friend closes the sheet and calls back', (tester) async {
    await open(tester);

    await tester.tap(find.text('Add a friend'));
    await tester.pumpAndSettle();

    expect(addFriendTapped, isTrue);
    expect(find.text('Share control'), findsNothing);
  });
}
