/// What plays in a room, as the server last saw it (GET /v1/rooms/:id/playback).
class PlaybackSnapshot {
  const PlaybackSnapshot({
    required this.roomTrackId,
    required this.trackId,
    required this.playing,
    required this.positionMs,
    required this.at,
  });

  final String roomTrackId;
  final String trackId;
  final bool playing;
  final int positionMs;
  final DateTime at;

  /// Where the track is at [now]: while playing, the time since [at] is added.
  // ponytail: trusts the phone clock against the server's, add a clock offset if they drift
  Duration positionAt(DateTime now) {
    final elapsed = playing ? now.difference(at) : Duration.zero;
    final position = Duration(milliseconds: positionMs) + elapsed;
    return position.isNegative ? Duration.zero : position;
  }

  factory PlaybackSnapshot.fromJson(Map<String, dynamic> j) => PlaybackSnapshot(
    roomTrackId: j['roomTrackId'] as String,
    trackId: j['trackId'] as String,
    playing: j['playing'] as bool,
    positionMs: j['positionMs'] as int,
    at: DateTime.parse(j['at'] as String),
  );
}

class RoomPlayback {
  const RoomPlayback({
    required this.snapshot,
    required this.activeDeviceId,
    required this.canControl,
  });

  /// null when nothing plays
  final PlaybackSnapshot? snapshot;

  /// The device that plays the sound; the others are remotes
  final String? activeDeviceId;

  /// Whether to show play, pause and skip
  final bool canControl;

  factory RoomPlayback.fromJson(Map<String, dynamic> j) => RoomPlayback(
    snapshot: j['playback'] == null
        ? null
        : PlaybackSnapshot.fromJson(j['playback'] as Map<String, dynamic>),
    activeDeviceId: j['activeDeviceId'] as String?,
    canControl: j['canControl'] as bool,
  );
}
