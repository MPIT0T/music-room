import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/ui/widgets/app_player_progress.dart';

void main() {
  Widget bar({ValueChanged<Duration>? onSeek}) => MaterialApp(
    home: Scaffold(
      body: AppPlayerProgress(
        position: Stream.value(const Duration(seconds: 84)),
        duration: const Duration(seconds: 225),
        onSeek: onSeek,
      ),
    ),
  );

  testWidgets('shows the position and the duration', (tester) async {
    await tester.pumpWidget(bar());
    await tester.pump();

    expect(find.text('1:24'), findsOneWidget);
    expect(find.text('3:45'), findsOneWidget);
  });

  testWidgets('without onSeek the slider cannot be moved', (tester) async {
    await tester.pumpWidget(bar());
    await tester.pump();

    expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
  });

  testWidgets('releasing the slider sends the new position', (tester) async {
    Duration? seeked;
    await tester.pumpWidget(bar(onSeek: (d) => seeked = d));
    await tester.pump();

    // Middle of the bar: about half of 225 s
    await tester.tapAt(tester.getCenter(find.byType(Slider)));
    await tester.pump();

    expect(seeked, isNotNull);
    expect(seeked!.inSeconds, inInclusiveRange(100, 125));
  });
}
