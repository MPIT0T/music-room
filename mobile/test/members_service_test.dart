import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/auth/session_store.dart';
import 'package:music_room/core/api_client.dart';
import 'package:music_room/core/members_service.dart';

http.Response json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

http.Response problem(int status, String code) => http.Response(
  jsonEncode({'type': '/problems/$code', 'status': status, 'code': code}),
  status,
  headers: {'content-type': 'application/problem+json'},
);

void main() {
  late List<http.Request> requests;

  setUp(() {
    requests = [];
    FlutterSecureStorage.setMockInitialValues({});
  });

  MembersService serviceAnswering(http.Response Function(http.Request) answer) {
    final client = MockClient((request) async {
      requests.add(request);
      return answer(request);
    });
    return MembersService(
      api: ApiClient(
        httpClient: client,
        baseUrl: 'http://api.test',
        store: SessionStore(),
      ),
    );
  }

  test('members parses the invited people', () async {
    final service = serviceAnswering(
      (_) => json(200, {
        'members': [
          {
            'userId': 'u1',
            'displayName': 'Bob',
            'joinedAt': '2026-12-01T10:00:00.000Z',
          },
        ],
      }),
    );

    final members = await service.members('r1');

    expect(requests.single.url.path, '/v1/rooms/r1/members');
    expect(members.single.userId, 'u1');
    expect(members.single.displayName, 'Bob');
  });

  test('invite puts this user in this room', () async {
    final service = serviceAnswering((_) => http.Response('', 204));

    await service.invite('r1', 'u1');

    expect(requests.single.method, 'PUT');
    expect(requests.single.url.path, '/v1/rooms/r1/members/u1');
  });

  test('remove deletes the invitation', () async {
    final service = serviceAnswering((_) => http.Response('', 204));

    await service.remove('r1', 'u1');

    expect(requests.single.method, 'DELETE');
    expect(requests.single.url.path, '/v1/rooms/r1/members/u1');
  });

  test('inviting the owner is explained', () async {
    final service = serviceAnswering((_) => problem(409, 'is_owner'));

    await expectLater(
      service.invite('r1', 'owner'),
      throwsA(
        isA<MembersFailure>()
            .having((e) => e.code, 'code', 'is_owner')
            .having((e) => e.message, 'message', contains('owner')),
      ),
    );
  });

  test('an unknown user is explained', () async {
    final service = serviceAnswering((_) => problem(404, 'user_not_found'));

    await expectLater(
      service.invite('r1', 'ghost'),
      throwsA(
        isA<MembersFailure>().having(
          (e) => e.message,
          'message',
          'This user no longer exists.',
        ),
      ),
    );
  });

  test('an unknown code gets the generic message', () async {
    final service = serviceAnswering((_) => problem(500, 'boom'));

    await expectLater(
      service.members('r1'),
      throwsA(
        isA<MembersFailure>().having(
          (e) => e.message,
          'message',
          'Something went wrong. Please try again.',
        ),
      ),
    );
  });
}
