import 'dart:async';

import 'package:music_room/core/api_client.dart';
import 'package:music_room/data/models/room.dart';

class RoomFailure implements Exception {
  const RoomFailure(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'RoomFailure($code, $message)';
}

class RoomService {
  RoomService({ApiClient? api}) : _api = api ?? ApiClient();

  final ApiClient _api;
  final _created = StreamController<void>.broadcast();

  /// Fires when this app created a room. The server sends no event for a creation yet
  /// (nobody is subscribed to a room that does not exist), so the lists reload on this.
  Stream<void> get created => _created.stream;

  static const _messages = {
    'premium_required':
        'Private rooms and voting restrictions need a premium account.',
    'room_limit_reached':
        'Free accounts host one room at a time. Delete it or go premium.',
    'not_found': 'This room does not exist anymore.',
    'beacon_taken': 'Another room already uses this beacon number.',
    'forbidden': 'Only the owner of the room can do this.',
    'precondition_failed':
        'The room changed in the meantime. Close this and try again.',
    'validation_failed': 'Some fields are invalid. Check the form.',
    'network_error': 'Cannot reach the server. Check your connection.',
    'unauthorized': 'Your session has expired. Log in again.',
    'rate_limited': 'Too many attempts. Please wait a few minutes.',
  };

  static const _fieldMessages = {
    'name': 'The room name needs 1 to 100 characters, without special control characters.',
    'description': 'The description is limited to 1000 characters, without special control characters.',
    'window.end': 'The end must be after the start, and in the future.',
  };

  Future<Room> createRoom(
    String name,
    RoomVisibility visibility,
    AccessPolicy policy, {
    String? description,
    ({DateTime start, DateTime end})? window,
    ({double lat, double lng, int radiusM})? place,
  }) => _call(() async {
    final res = await _api.postJson('/v1/rooms', {
      "name": name,
      "description": ?description,
      "visibility": visibility.name,
      "accessPolicy": policy.apiValue,
      "window": window == null
          ? null
          : {
              "start": window.start.toUtc().toIso8601String(),
              "end": window.end.toUtc().toIso8601String(),
            },
      "place": place == null
          ? null
          : {"lat": place.lat, "lng": place.lng, "radiusM": place.radiusM},
    }, auth: true);
    final room = Room.fromJson(res.body);
    _created.add(null);
    return room;
  });

  /// One room (GET /v1/rooms/:id).
  Future<Room> getRoom(String id) => _call(() async {
    final res = await _api.get('/v1/rooms/$id');
    return Room.fromJson(res.body);
  });

  /// Edits the room (PATCH /v1/rooms/:id), owner only. [changes] holds only the fields to
  /// change, in the API's names. The ETag is the version of [room], so a room changed by
  /// someone else meanwhile is refused (precondition_failed) rather than overwritten.
  Future<Room> updateRoom(Room room, Map<String, Object?> changes) =>
      _call(() async {
        final res = await _api.patchJson(
          '/v1/rooms/${room.id}',
          changes,
          headers: {'if-match': '"${room.version}"'},
        );
        return Room.fromJson(res.body);
      });

  /// Deletes the room with its queue and votes (DELETE /v1/rooms/:id), owner only.
  Future<void> deleteRoom(String id) => _call(() async {
    await _api.delete('/v1/rooms/$id');
    _created.add(null); // the lists reload: same signal as a creation
  });

  // shortcut: the API has no cursor, so 50 (its maximum) is all a list can show; paginate
  // with a cursor on the API side if rooms ever exceed that
  Future<List<Room>> listRoom() => _call(() async {
    final res = await _api.get('/v1/rooms?limit=50');
    return _parse(res.body['rooms'], Room.fromJson);
  });

  /// Public room whose beacon the phone heard (GET /v1/rooms?beacon=), null if none.
  Future<Room?> findByBeacon(int minor) => _call(() async {
    final res = await _api.get('/v1/rooms?beacon=$minor');
    final rooms = _parse(res.body['rooms'], Room.fromJson);
    return rooms.isEmpty ? null : rooms.first;
  });

  static List<T> _parse<T>(
    Object? items,
    T Function(Map<String, dynamic>) fromJson,
  ) => (items as List)
      .map((item) => fromJson(item as Map<String, dynamic>))
      .toList();

  Future<T> _call<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on ApiException catch (e) {
      throw RoomFailure(
        e.code,
        _fieldMessages[e.fields.firstOrNull] ??
            _messages[e.code] ??
            'Something went wrong. Please try again.',
      );
    }
  }
}
