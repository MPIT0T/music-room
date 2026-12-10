import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/core/rooms_service.dart';
import 'package:music_room/data/models/profile.dart';
import 'package:music_room/data/models/room.dart';
import 'package:music_room/profile/profile_service.dart';
import 'package:music_room/ui/screens/my_rooms/my_rooms_screen.dart';

Room room(
  String id,
  String name, {
  String visibility = 'public',
  String ownerId = 'u1',
}) => Room(
  id: id,
  ownerId: ownerId,
  name: name,
  visibility: visibility,
  accessPolicy: 'everyone',
  version: 1,
  createdAt: DateTime.utc(2026, 11, 25),
  updatedAt: DateTime.utc(2026, 11, 25),
);

class FakeRoomService implements RoomService {
  List<Room> rooms = [];
  RoomFailure? failure;
  final createdRooms = StreamController<void>.broadcast();

  @override
  Stream<void> get created => createdRooms.stream;

  @override
  Future<List<Room>> listRoom() async {
    if (failure != null) throw failure!;
    return rooms;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeProfileService implements ProfileService {
  @override
  Future<Me> me() async => const Me(
    id: 'me',
    plan: Plan.free,
    providers: [],
    displayName: 'Alice',
    genres: [],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> open(WidgetTester tester, FakeRoomService service) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MyRoomsScreen(service: service, profile: FakeProfileService()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lists my rooms and the private ones I am invited to only', (
    tester,
  ) async {
    final service = FakeRoomService()
      ..rooms = [
        room('r1', 'Electro night', ownerId: 'me'),
        room('r2', 'Private party', visibility: 'private'),
        room('r3', 'Public of Bob'),
      ];
    await open(tester, service);

    expect(find.text('Electro night'), findsOneWidget);
    expect(find.text('Private party'), findsOneWidget);
    expect(find.text('Public of Bob'), findsNothing);
  });

  testWidgets('says so when I have no room, with no error text', (
    tester,
  ) async {
    await open(tester, FakeRoomService());

    expect(find.textContaining('No room yet'), findsOneWidget);
    expect(find.text('No Error'), findsNothing);
  });

  testWidgets('shows the error, not the empty message', (tester) async {
    final service = FakeRoomService()
      ..failure = const RoomFailure('network', 'Cannot reach the server');
    await open(tester, service);

    expect(find.text('Cannot reach the server'), findsOneWidget);
    expect(find.textContaining('No room yet'), findsNothing);
  });

  testWidgets('reloads when a room is created, without leaving the screen', (
    tester,
  ) async {
    final service = FakeRoomService();
    await open(tester, service);
    expect(find.textContaining('No room yet'), findsOneWidget);

    service.rooms = [room('r1', 'Electro night', ownerId: 'me')];
    service.createdRooms.add(null);
    await tester.pump(
      const Duration(milliseconds: 400),
    ); // the reload is debounced
    await tester.pumpAndSettle();

    expect(find.text('Electro night'), findsOneWidget);
  });

  testWidgets('pulling the list down reloads it, even when it is empty', (
    tester,
  ) async {
    final service = FakeRoomService();
    await open(tester, service);
    expect(find.textContaining('No room yet'), findsOneWidget);

    // I was invited to a private room meanwhile: no event tells me, the pull does
    service.rooms = [room('r2', 'Private party', visibility: 'private')];
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(find.text('Private party'), findsOneWidget);
    expect(find.textContaining('No room yet'), findsNothing);
  });

  testWidgets('pulling a filled list down reloads it too', (tester) async {
    final service = FakeRoomService()
      ..rooms = [room('r1', 'Electro night', ownerId: 'me')];
    await open(tester, service);

    service.rooms = [
      room('r1', 'Electro night', ownerId: 'me'),
      room('r2', 'Private party', visibility: 'private'),
    ];
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(find.text('Private party'), findsOneWidget);
  });
}
