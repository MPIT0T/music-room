import 'package:music_room/core/api_client.dart';
import 'package:music_room/data/models/device.dart';

class DevicesFailure implements Exception {
  const DevicesFailure(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'DevicesFailure($code)';
}

class DevicesService {
  DevicesService({ApiClient? api}) : _api = api ?? ApiClient();

  final ApiClient _api;

  static const _messages = {
    'not_friend': 'Only your friends can control your music.',
    'cannot_delegate_self': 'You already control your own music.',
    'expires_in_past': 'Pick an end date in the future.',
    'not_found': 'This device does not exist anymore.',
    'device_not_found': 'This device does not exist anymore.',
    'device_offline': 'This device is offline. Open the app on it first.',
    'forbidden': 'Only the owner of the room can do this.',
    'rate_limited': 'Too many requests. Please wait a moment.',
    'network_error': 'Cannot reach the server. Check your connection.',
  };

  /// Every device that logged in to my account (GET /v1/devices).
  Future<List<Device>> list() => _call(() async {
    final res = await _api.get('/v1/devices');
    return _parse(res.body['devices'], Device.fromJson);
  });

  /// Renames one of my devices (PATCH /v1/devices/:id).
  Future<void> rename(String deviceId, String name) => _call(() async {
    await _api.patchJson('/v1/devices/$deviceId', {'name': name});
  });

  /// The devices my friends let me control, expired ones left out (GET /v1/delegations).
  Future<List<ControlledDevice>> controllable() => _call(() async {
    final res = await _api.get('/v1/delegations');
    return _parse(res.body['delegations'], ControlledDevice.fromJson);
  });

  /// Signs out one of my devices (DELETE /v1/devices/:id).
  Future<void> signOut(String deviceId) => _call(() async {
    await _api.delete('/v1/devices/$deviceId');
  });

  /// Moves the sound of [roomId] to [deviceId], one of my online devices; owner only
  /// (PUT /v1/rooms/:id/playback/device).
  Future<void> playOn(String roomId, String deviceId) => _call(() async {
    await _api.putJson('/v1/rooms/$roomId/playback/device', {
      'deviceId': deviceId,
    });
  });

  /// The friends who may control [deviceId], expired ones included
  /// (GET /v1/devices/:id/delegations).
  Future<List<Delegation>> delegations(String deviceId) => _call(() async {
    final res = await _api.get('/v1/devices/$deviceId/delegations');
    return _parse(res.body['delegations'], Delegation.fromJson);
  });

  /// Lets a friend control [deviceId] until [expiresAt], or until I remove it when null
  /// (PUT /v1/devices/:id/delegations/:userId). Granting again replaces the end date.
  Future<void> grant(String deviceId, String userId, {DateTime? expiresAt}) =>
      _call(() async {
        await _api.putJson('/v1/devices/$deviceId/delegations/$userId', {
          'expiresAt': ?expiresAt?.toUtc().toIso8601String(),
        });
      });

  /// Takes the control back (DELETE /v1/devices/:id/delegations/:userId).
  Future<void> revoke(String deviceId, String userId) => _call(() async {
    await _api.delete('/v1/devices/$deviceId/delegations/$userId');
  });

  static List<T> _parse<T>(
    Object? items,
    T Function(Map<String, dynamic>) fromJson,
  ) => (items as List)
      .map((item) => fromJson(item as Map<String, dynamic>))
      .toList();

  // Every method goes through here: the screen only ever sees a DevicesFailure
  Future<T> _call<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on ApiException catch (e) {
      throw DevicesFailure(
        e.code,
        _messages[e.code] ?? 'Something went wrong. Please try again.',
      );
    }
  }
}
