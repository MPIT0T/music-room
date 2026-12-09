import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:music_room/auth/session_store.dart';
import 'package:music_room/core/queue_service.dart';
import 'package:music_room/data/models/room_playback.dart';

/// Plays the sound of a room on this device, but only when the server says this device is
/// the playing one (`activeDeviceId`); on the others it stays silent.
class RoomPlayer {
  RoomPlayer({required this.queue, required this.store, AudioPlayer? audio})
    : _audio = audio ?? AudioPlayer() {
    _endSub = _audio.processingStateStream
        .where((s) => s == ProcessingState.completed)
        .listen((_) {
          final item = _loaded;
          if (item != null) onTrackEnded?.call(item);
        });
  }

  /// A track played to its end: the screen asks the server for the next one.
  void Function(String roomTrackId)? onTrackEnded;

  /// The sound could not start (the browser can refuse it until the user taps).
  void Function(String message)? onError;

  final QueueService queue;
  final SessionStore store;
  final AudioPlayer _audio;
  late final StreamSubscription<ProcessingState> _endSub;

  // Queue item loaded in the audio player; null when this device is not the playing one
  String? _loaded;
  Future<void> _last = Future.value();

  // Ignore a gap this small between the server position and ours
  static const _drift = Duration(seconds: 2);
  static const _loadLag = Duration(seconds: 1);

  bool get playsHere => _loaded != null;

  /// Real position while this device is playing, null otherwise (then the server's
  /// position is the only one to show: a sound that did not start must not freeze the bar).
  Duration? get localPosition =>
      _loaded != null && _audio.playing ? _audio.position : null;

  /// Aligns the audio on what the server says. Calls run one after the other, so two
  /// events in a row cannot load the same track twice.
  Future<void> sync(RoomPlayback playback) =>
      _last = _last.catchError((_) {}).then((_) => _sync(playback));

  Future<void> _sync(RoomPlayback playback) async {
    final snap = playback.snapshot;
    final active = playback.activeDeviceId;
    if (snap == null || active == null || active != await store.deviceId()) {
      _loaded = null;
      await _audio.stop();
      return;
    }
    final position = snap.positionAt(DateTime.now());
    if (_loaded != snap.roomTrackId) {
      _loaded = null;
      final url = await queue.streamUrl(snap.trackId);
      try {
        await _audio.setUrl(url, initialPosition: position);
      } on Exception {
        // Do not leave the previous track playing under the new title
        await _audio.stop();
        throw const QueueFailure('audio', 'Could not play this track.');
      }
      _loaded = snap.roomTrackId;
      // Loading the stream took time, during which the room moved on
      final fresh = snap.positionAt(DateTime.now());
      if (snap.playing && (fresh - position) > _loadLag) {
        await _audio.seek(fresh);
      }
    } else if ((_audio.position - position).abs() > _drift) {
      await _audio.seek(position);
    }
    if (snap.playing) {
      // play() only returns when the track stops: not awaited
      unawaited(
        _audio.play().catchError((Object _) {
          onError?.call('The sound could not start: tap play again.');
        }),
      );
    } else {
      await _audio.pause();
    }
  }

  Future<void> dispose() async {
    await _endSub.cancel();
    await _audio.dispose();
  }
}
