import 'package:material_ui/material_ui.dart';
import 'package:music_room/ui/format.dart';

class AppPlayerProgress extends StatefulWidget {
  const AppPlayerProgress({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
  });

  final Stream<Duration> position;
  final Duration? duration;

  /// null: the bar only shows the position (the user cannot control the playback)
  final ValueChanged<Duration>? onSeek;

  @override
  State<AppPlayerProgress> createState() => _AppPlayerProgressState();
}

class _AppPlayerProgressState extends State<AppPlayerProgress> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final Duration duration = widget.duration ?? .zero;

    return StreamBuilder<Duration>(
      stream: widget.position,
      builder: (context, snapshot) {
        final Duration position = snapshot.data ?? .zero;
        final double shown = (_dragValue ?? position.inSeconds)
            .clamp(0, duration.inSeconds.toDouble())
            .toDouble();

        return Column(
          children: [
            Slider(
              value: shown.toDouble(),
              max: duration.inSeconds.toDouble(),
              onChangeEnd: widget.onSeek == null
                  ? null
                  : (double value) {
                      widget.onSeek!(Duration(seconds: value.toInt()));
                      setState(() => _dragValue = null);
                    },
              onChanged: widget.onSeek == null
                  ? null
                  : (double value) {
                      setState(() => _dragValue = value);
                    },
            ),
            Row(
              mainAxisAlignment: .spaceBetween,
              children: [
                Text(
                  formatDuration(Duration(seconds: shown.toInt())),
                  style: tt.bodySmall,
                ),
                Text(formatDuration(duration), style: tt.bodySmall),
              ],
            ),
          ],
        );
      },
    );
  }
}
