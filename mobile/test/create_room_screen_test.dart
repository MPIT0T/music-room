import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:music_room/data/models/profile.dart';
import 'package:music_room/profile/profile_service.dart';
import 'package:music_room/ui/screens/my_rooms/create_room_screen.dart';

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

Future<void> open(WidgetTester tester, Plan plan) async {
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                CreateRoomScreen(profile: FakeProfileService(plan)),
          ),
        ],
      ),
    ),
  );
  await tester.pumpAndSettle(); // waits for the plan
}

void main() {
  // A layout overflow is reported as an exception: the test fails on it
  testWidgets('the form fits a small phone, place and time included', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, Plan.premium);
    expect(find.text('Create room'), findsOneWidget);

    await tester.tap(find.text('Place and Time'));
    await tester.pump(
      const Duration(seconds: 1),
    ); // the position spinner never ends

    expect(find.text('Radius (meters)'), findsOneWidget);
  });

  testWidgets('a free account cannot pick the premium options', (tester) async {
    await open(tester, Plan.free);

    expect(find.text('Private · Premium'), findsOneWidget);
    expect(
      find.text('Private rooms and voting rules need premium'),
      findsOneWidget,
    );

    // Disabled: a tap does not select place and time
    await tester.tap(find.text('Place and Time · Premium'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Radius (meters)'), findsNothing);
  });

  testWidgets('a premium account sees no premium label', (tester) async {
    await open(tester, Plan.premium);

    expect(find.text('Private'), findsOneWidget);
    expect(find.textContaining('Premium'), findsNothing);
  });

  testWidgets('an empty name is refused on the field', (tester) async {
    await open(tester, Plan.premium);

    await tester.tap(find.text('Create room'));
    await tester.pump();

    expect(find.text('Enter a room name'), findsOneWidget);
  });
}
