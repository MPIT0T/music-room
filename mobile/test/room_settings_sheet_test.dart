import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/core/rooms_service.dart';
import 'package:music_room/data/models/profile.dart';
import 'package:music_room/data/models/room.dart';
import 'package:music_room/profile/profile_service.dart';
import 'package:music_room/ui/screens/room/room_settings_sheet.dart';

Room room({
  String policy = 'everyone',
  String visibility = 'public',
  String? description,
}) => Room(
  id: 'r1',
  ownerId: 'me',
  name: 'Electro night',
  description: description,
  visibility: visibility,
  accessPolicy: policy,
  version: 4,
  createdAt: DateTime.utc(2026, 12),
  updatedAt: DateTime.utc(2026, 12),
);

class FakeRoomService implements RoomService {
  final updates = <Map<String, Object?>>[];
  final deleted = <String>[];
  RoomFailure? failure;

  @override
  Future<Room> updateRoom(Room room, Map<String, Object?> changes) async {
    if (failure != null) throw failure!;
    updates.add(changes);
    return room;
  }

  @override
  Future<void> deleteRoom(String id) async => deleted.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeProfileService implements ProfileService {
  FakeProfileService(this.plan);

  final Plan plan;

  @override
  Future<Me> me() async => Me(
    id: 'me',
    plan: plan,
    providers: const [],
    displayName: 'Alice',
    genres: const [],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeRoomService service;
  bool? result;

  setUp(() {
    service = FakeRoomService();
    result = null;
  });

  Future<void> open(
    WidgetTester tester,
    Room r, {
    Plan plan = Plan.premium,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => result = await showRoomSettingsSheet(
                context,
                room: r,
                service: service,
                profile: FakeProfileService(plan),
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

  testWidgets('saving sends only what changed', (tester) async {
    await open(tester, room());

    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Chill');
    await tester.tap(find.text('Private'));
    await tester.tap(find.text('Invited vote'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(service.updates.single, {
      'name': 'Chill',
      'visibility': 'private',
      'accessPolicy': 'invited',
    });
    expect(result, isFalse); // saved, not deleted
    expect(find.text('Room settings'), findsNothing); // the sheet closed
  });

  testWidgets('saving without a change calls nothing', (tester) async {
    await open(tester, room());

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(service.updates, isEmpty);
    expect(find.text('Room settings'), findsNothing);
  });

  testWidgets('a beacon number can be set', (tester) async {
    await open(tester, room());

    final field = find.widgetWithText(TextField, 'Beacon number (optional)');
    await tester.ensureVisible(field);
    await tester.enterText(field, '42');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(service.updates.single, {'beaconMinor': 42});
  });

  testWidgets('erasing the description sends null', (tester) async {
    await open(tester, room(description: 'Friday'));

    await tester.enterText(find.widgetWithText(TextField, 'Description'), '');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(service.updates.single, {'description': null});
  });

  testWidgets('an empty name cannot be saved', (tester) async {
    await open(tester, room());

    await tester.enterText(find.widgetWithText(TextField, 'Name'), '  ');
    await tester.pump();

    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('a refusal stays in the sheet with its reason', (tester) async {
    service.failure = const RoomFailure(
      'premium_required',
      'Private rooms and voting restrictions need a premium account.',
    );
    await open(tester, room());

    await tester.tap(find.text('Private'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('premium account'), findsOneWidget);
    expect(find.text('Room settings'), findsOneWidget);
  });

  testWidgets('a free owner cannot pick private or invited', (tester) async {
    await open(tester, room(), plan: Plan.free);

    expect(find.textContaining('need premium'), findsOneWidget);
    await tester.tap(find.text('Private · Premium'));
    await tester.tap(find.text('Invited vote · Premium'));
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Chill');
    await tester.pump();
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(service.updates.single, {'name': 'Chill'}); // the rest is allowed
  });

  testWidgets('back on free, a private room can still be made public', (
    tester,
  ) async {
    await open(
      tester,
      room(visibility: 'private', policy: 'invited'),
      plan: Plan.free,
    );

    expect(find.textContaining('need premium'), findsNothing);
    await tester.tap(find.text('Public'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(service.updates.single, {'visibility': 'public'});
  });

  testWidgets('a place and time room edits its rules and shows no policy', (
    tester,
  ) async {
    await open(tester, room(policy: 'place_time'));

    expect(find.text('Starts'), findsOneWidget);
    expect(find.text('Radius (meters)'), findsOneWidget);
    expect(find.text('Invited vote'), findsNothing);
  });

  testWidgets('deleting asks first, then deletes', (tester) async {
    await open(tester, room());

    await tester.tap(find.text('Delete room'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(service.deleted, isEmpty);

    await tester.tap(find.text('Delete room'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(service.deleted, ['r1']);
    expect(result, isTrue);
  });
}
