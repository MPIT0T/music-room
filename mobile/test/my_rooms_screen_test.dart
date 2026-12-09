import 'package:flutter/material.dart';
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

  @override
  Future<List<Room>> listRoom() async => rooms;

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
    await tester.pumpWidget(
      MaterialApp(
        home: MyRoomsScreen(service: service, profile: FakeProfileService()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Electro night'), findsOneWidget);
    expect(find.text('Private party'), findsOneWidget);
    expect(find.text('Public of Bob'), findsNothing);
  });
}
