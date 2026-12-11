import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:music_room/core/rooms_service.dart';
import 'package:music_room/data/models/profile.dart';
import 'package:music_room/data/models/room.dart';
import 'package:music_room/profile/profile_service.dart';
import 'package:music_room/ui/screens/discover/discover_screen.dart';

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
  Map<int, Room> beacons = {};
  RoomFailure? failure;

  @override
  Future<List<Room>> listRoom() async {
    if (failure != null) throw failure!;
    return rooms;
  }

  @override
  Future<Room?> findByBeacon(int minor) async => beacons[minor];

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
  late FakeRoomService service;
  // Minors the fake Bluetooth scan hears
  late Set<int> heard;

  setUp(() {
    service = FakeRoomService();
    heard = {};
  });

  Future<GoRouter> open(WidgetTester tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => DiscoverScreen(
            service: service,
            profile: FakeProfileService(),
            scanBeacons: () async => heard,
          ),
        ),
        GoRoute(
          path: '/rooms/:id',
          builder: (_, s) => Text('room ${s.pathParameters['id']}'),
        ),
        // The "+" button of the app bar
        GoRoute(path: '/rooms/new', builder: (_, _) => const Text('new')),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle(); // waits for _load
    return router;
  }

  testWidgets('lists public rooms only and opens one on tap', (tester) async {
    service.rooms = [
      room('r1', 'Party'),
      room('r2', 'Secret', visibility: 'private'),
    ];
    await open(tester);

    expect(find.text('Party'), findsOneWidget);
    expect(find.text('Secret'), findsNothing);

    await tester.tap(find.text('Party'));
    await tester.pumpAndSettle();
    expect(find.text('room r1'), findsOneWidget);
  });

  testWidgets('does not list my own rooms', (tester) async {
    service.rooms = [
      room('r1', 'Party'),
      room('r3', 'Electro night', ownerId: 'me'),
    ];
    await open(tester);

    expect(find.text('Party'), findsOneWidget);
    expect(find.text('Electro night'), findsNothing);
  });

  testWidgets('shows a message when there is no public room', (tester) async {
    service.rooms = [room('r2', 'Secret', visibility: 'private')];
    await open(tester);

    expect(find.textContaining('No public room'), findsOneWidget);
  });

  testWidgets('shows the error and retries', (tester) async {
    service.failure = const RoomFailure('network', 'Cannot reach the server');
    await open(tester);
    expect(find.text('Cannot reach the server'), findsOneWidget);

    service.failure = null;
    service.rooms = [room('r1', 'Party')];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Party'), findsOneWidget);
    expect(find.text('Cannot reach the server'), findsNothing);
  });

  testWidgets('shows the rooms whose beacon is heard above the others', (
    tester,
  ) async {
    service.rooms = [room('r1', 'Party')];
    service.beacons = {42: room('r4', 'Beach party', ownerId: 'u2')};
    heard = {42, 7}; // 7: a beacon without a public room
    await open(tester);

    expect(find.text('Nearby'), findsOneWidget);
    expect(find.text('Beach party'), findsOneWidget);
    expect(find.text('Party'), findsOneWidget);

    await tester.tap(find.text('Beach party'));
    await tester.pumpAndSettle();
    expect(find.text('room r4'), findsOneWidget);
  });

  testWidgets('a scan the user asked for says when nothing is found', (
    tester,
  ) async {
    await open(tester);

    await tester.tap(find.byTooltip('Find rooms nearby'));
    await tester.pumpAndSettle();

    expect(find.text('No room found nearby.'), findsOneWidget);
  });

  testWidgets('hides the Nearby section when no beacon is heard', (
    tester,
  ) async {
    service.rooms = [room('r1', 'Party')];
    await open(tester);

    expect(find.text('Nearby'), findsNothing);
    expect(find.text('Party'), findsOneWidget);
  });
}
