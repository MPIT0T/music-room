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
    'validation_failed': 'Error validation failed',
    'network_error': 'Error network',
    'unauthorized': 'Error unauthorized',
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

  Future<List<Room>> listRoom() => _call(() async {
    final res = await _api.get('/v1/rooms');
    return _parse(res.body['rooms'], Room.fromJson);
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
        _messages[e.code] ?? 'Something went wrong. Please try again.',
      );
    }
  }
}
