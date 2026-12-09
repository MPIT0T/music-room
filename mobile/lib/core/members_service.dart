import 'package:music_room/core/api_client.dart';
import 'package:music_room/data/models/friend.dart';

class MembersFailure implements Exception {
  const MembersFailure(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'MembersFailure($code)';
}

/// The people invited to a room. The owner is not in the list: they already have every right.
class MembersService {
  MembersService({ApiClient? api}) : _api = api ?? ApiClient();

  final ApiClient _api;

  static const _messages = {
    'user_not_found': 'This user no longer exists.',
    'is_owner': 'The owner already has every right.',
    'forbidden': 'Only the owner of the room can do this.',
    'not_found': 'This room does not exist anymore.',
    'rate_limited': 'Too many requests. Please wait a moment.',
    'network_error': 'Cannot reach the server. Check your connection.',
  };

  /// The invited people, anyone who can see the room may ask (GET /v1/rooms/:id/members).
  Future<List<UserSummary>> members(String roomId) => _call(() async {
    final res = await _api.get('/v1/rooms/$roomId/members');
    return (res.body['members'] as List)
        .map((m) => UserSummary.fromJson(m as Map<String, dynamic>))
        .toList();
  });

  /// Invites a user, friend or not; owner only. Inviting twice changes nothing
  /// (PUT /v1/rooms/:id/members/:userId).
  Future<void> invite(String roomId, String userId) => _call(() async {
    await _api.send('PUT', '/v1/rooms/$roomId/members/$userId', auth: true);
  });

  /// Removes an invited user; owner only here (DELETE /v1/rooms/:id/members/:userId).
  Future<void> remove(String roomId, String userId) => _call(() async {
    await _api.delete('/v1/rooms/$roomId/members/$userId');
  });

  // Every method goes through here: the screen only ever sees a MembersFailure
  Future<T> _call<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on ApiException catch (e) {
      throw MembersFailure(
        e.code,
        _messages[e.code] ?? 'Something went wrong. Please try again.',
      );
    }
  }
}
