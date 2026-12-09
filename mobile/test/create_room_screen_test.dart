import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:music_room/ui/screens/my_rooms/create_room_screen.dart';

void main() {
  // A layout overflow is reported as an exception: the test fails on it
  testWidgets('the form fits a small phone, place and time included', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const CreateRoomScreen()),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Create room'), findsOneWidget);

    await tester.tap(find.text('Place and Time'));
    await tester.pump(
      const Duration(seconds: 1),
    ); // the position spinner never ends

    expect(find.text('Radius (meters)'), findsOneWidget);
  });
}
