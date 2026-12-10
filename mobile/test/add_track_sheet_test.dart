import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/data/models/queue_item.dart';
import 'package:music_room/ui/screens/room/add_track_sheet.dart';

QueueTrack track(String title) =>
    QueueTrack(id: title, title: title, artist: 'Band', durationMs: 192000);

void main() {
  late List<String> searches;

  Future<void> openSheet(
    WidgetTester tester, {
    Set<String> inRoom = const {},
  }) async {
    searches = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddTrackSheet(
              context,
              onAdd: (_) async => true,
              inRoom: () => inRoom,
              search: (q) async {
                searches.add(q);
                return [track('Result for $q'), track('Other')];
              },
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
  }

  const pause = Duration(milliseconds: 500);

  testWidgets('keystrokes in a row make one search, after the pause', (
    tester,
  ) async {
    await openSheet(tester);

    await type(tester, 'ro');
    await tester.pump(const Duration(milliseconds: 200));
    await type(tester, 'roc');
    await tester.pump(const Duration(milliseconds: 200));
    await type(tester, 'rock');
    expect(searches, isEmpty);

    await tester.pump(pause);
    await tester.pumpAndSettle();

    expect(searches, ['rock']);
    expect(find.text('Result for rock'), findsOneWidget);
  });

  testWidgets('a query shorter than 2 letters searches nothing', (
    tester,
  ) async {
    await openSheet(tester);

    await type(tester, 'r');
    await tester.pump(pause * 2);

    expect(searches, isEmpty);
  });

  testWidgets('the same text is not searched twice', (tester) async {
    await openSheet(tester);

    await type(tester, 'rock');
    await tester.pump(pause);
    await tester.pumpAndSettle();
    await type(tester, 'roc');
    await tester.pump(pause);
    await tester.pumpAndSettle();
    await type(tester, ' Rock ');
    await tester.pump(pause);
    await tester.pumpAndSettle();

    expect(searches, ['rock', 'roc']);
    expect(find.text('Result for rock'), findsOneWidget);
  });

  testWidgets('shows the duration and marks the tracks already in the room', (
    tester,
  ) async {
    await openSheet(tester, inRoom: {'Other'});

    await type(tester, 'rock');
    await tester.pump(pause);
    await tester.pumpAndSettle();

    expect(find.textContaining('3:12'), findsNWidgets(2));
    expect(find.text('In the room'), findsOneWidget);
  });
}
