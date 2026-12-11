import 'package:music_room/core/api_client.dart';
import 'package:music_room/data/models/queue_item.dart';
import 'package:music_room/data/models/room_playback.dart';

class QueueFailure implements Exception {
  const QueueFailure(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'QueueFailure($code)';
}

class QueueService {
  QueueService({ApiClient? api}) : _api = api ?? ApiClient();

  final ApiClient _api;

  static const _messages = {
    'not_invited': 'Only invited members can vote in this room.',
    'outside_time_window': 'Voting is closed outside the room time window.',
    'not_queued': 'This track is already playing or has been played.',
    'location_required': 'Your position is needed to take part in this room.',
    'outside_place': 'You are too far from the place of this room.',
    'misconfigured': 'This room has a broken access rule.',
    'not_found': 'This room does not exist anymore.',
    'item_not_found': 'This track is not in the room anymore.',
    'track_not_found': 'This track does not exist anymore.',
    'track_unavailable': 'This track is no longer available.',
    'nothing_playing': 'Nothing is playing in this room.',
    'no_active_device': 'No device plays the sound of this room.',
    'not_delegated': 'You cannot control the player of this room.',
    'delegation_expired': 'Your control of this player has ended.',
    'device_offline': 'The device that plays this room is offline.',
    'stale': 'The track already changed.',
    'rate_limited': 'Too many requests, wait a moment.',
    'network_error': 'Cannot reach the server. Check your connection.',
  };

  /// Playing track and vote queue (GET /v1/rooms/:id/tracks).
  Future<RoomQueue> queue(String roomId) => _call(() async {
    final res = await _api.get('/v1/rooms/$roomId/tracks');
    return RoomQueue.fromJson(res.body);
  });

  /// Votes for a queued item (PUT /v1/rooms/:id/tracks/:itemId/vote).
  /// [location] ("lat,lng") is required in a place_time room.
  Future<void> vote(String roomId, String itemId, {String? location}) => _call(
    () async => await _api.putJson(
      '/v1/rooms/$roomId/tracks/$itemId/vote',
      {},
      headers: _locationHeader(location),
    ),
  );

  /// Removes my vote (DELETE /v1/rooms/:id/tracks/:itemId/vote).
  Future<void> unvote(String roomId, String itemId, {String? location}) =>
      _call(
        () async => await _api.delete(
          '/v1/rooms/$roomId/tracks/$itemId/vote',
          headers: _locationHeader(location),
        ),
      );

  /// Searches the catalog (GET /v1/tracks?q=). The results can be added by id.
  Future<List<QueueTrack>> search(String query) => _call(() async {
    final res = await _api.get(
      '/v1/tracks?q=${Uri.encodeQueryComponent(query)}',
    );
    return (res.body['tracks'] as List)
        .map((t) => QueueTrack.fromJson(t as Map<String, dynamic>))
        .toList();
  });

  /// Adds a catalog track to the queue (POST /v1/rooms/:id/tracks).
  Future<void> addTrack(String roomId, String trackId, {String? location}) =>
      _call(
        () async => await _api.postJson(
          '/v1/rooms/$roomId/tracks',
          {'trackId': trackId},
          auth: true,
          headers: _locationHeader(location),
        ),
      );

  /// Plays the next track (POST /v1/rooms/:id/skip), owner or delegate only.
  /// With [expectedItemId], a skip whose track already changed does nothing.
  Future<RoomQueue> skip(String roomId, {String? expectedItemId}) =>
      _call(() async {
        final res = await _api.postJson('/v1/rooms/$roomId/skip', {
          'expectedRoomTrackId': ?expectedItemId,
        }, auth: true);
        return RoomQueue.fromJson(res.body);
      });

  /// What plays now (GET /v1/rooms/:id/playback).
  Future<RoomPlayback> playback(String roomId) => _call(() async {
    final res = await _api.get('/v1/rooms/$roomId/playback');
    return RoomPlayback.fromJson(res.body);
  });

  /// This device leaves the room: the server pauses it and nobody can restart it here
  /// (DELETE /v1/rooms/:id/playback/device). No effect if another device plays it.
  Future<void> releasePlayback(String roomId) =>
      _call(() async => await _api.delete('/v1/rooms/$roomId/playback/device'));

  /// Play, pause or seek (PUT /v1/rooms/:id/playback).
  Future<void> setPlayback(
    String roomId, {
    required bool playing,
    required Duration position,
  }) => _call(
    () async => await _api.putJson('/v1/rooms/$roomId/playback', {
      'playing': playing,
      'positionMs': position.inMilliseconds,
    }),
  );

  /// Fresh playable URL of a track (GET /v1/tracks/:id/stream): never cached.
  Future<String> streamUrl(String trackId) => _call(() async {
    final res = await _api.get('/v1/tracks/$trackId/stream');
    return res.body['url'] as String;
  });

  static Map<String, String>? _locationHeader(String? location) =>
      location == null ? null : {'x-location': location};

  // Every method goes through here: the screen only ever sees a QueueFailure
  Future<T> _call<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on ApiException catch (e) {
      throw QueueFailure(
        e.code,
        _messages[e.code] ?? 'Something went wrong. Please try again.',
      );
    }
  }
}
