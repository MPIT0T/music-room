import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/auth/session_store.dart';
import 'package:music_room/core/api_client.dart';
import 'package:music_room/devices/devices_service.dart';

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

const grantAnswer = {
  'userId': 'u1',
  'displayName': 'Bob',
  'avatarUrl': null,
  'expiresAt': null,
  'createdAt': '2026-12-01T10:00:00.000Z',
};

void main() {
  late List<http.Request> requests;

  setUp(() {
    requests = [];
    FlutterSecureStorage.setMockInitialValues({});
  });

  DevicesService serviceAnswering(http.Response Function(http.Request) answer) {
    final client = MockClient((request) async {
      requests.add(request);
      return answer(request);
    });
    return DevicesService(
      api: ApiClient(
        httpClient: client,
        baseUrl: 'http://api.test',
        store: SessionStore(),
      ),
    );
  }

  test('list parses my devices', () async {
    final service = serviceAnswering(
      (_) => json(200, {
        'devices': [
          {'id': 'd1', 'name': 'Alice PC', 'current': true, 'online': true},
        ],
      }),
    );

    final devices = await service.list();

    expect(requests.single.url.path, '/v1/devices');
    expect(devices.single.id, 'd1');
    expect(devices.single.name, 'Alice PC');
  });

  test('delegations parses the friends and their end date', () async {
    final service = serviceAnswering(
      (_) => json(200, {
        'delegations': [
          {
            'userId': 'u1',
            'displayName': 'Bob',
            'avatarUrl': null,
            'expiresAt': null,
            'createdAt': '2026-12-01T10:00:00.000Z',
          },
          {
            'userId': 'u2',
            'displayName': 'Chloe',
            'avatarUrl': null,
            'expiresAt': '2026-12-02T10:00:00.000Z',
            'createdAt': '2026-12-01T10:00:00.000Z',
          },
        ],
      }),
    );

    final list = await service.delegations('d1');

    expect(requests.single.url.path, '/v1/devices/d1/delegations');
    expect(list.first.user.displayName, 'Bob');
    expect(list.first.expiresAt, isNull);
    expect(list.last.expiresAt, DateTime.utc(2026, 12, 2, 10));
  });

  test('an expired delegation is not active, an open one is', () async {
    final service = serviceAnswering(
      (_) => json(200, {
        'delegations': [
          {
            'userId': 'u1',
            'displayName': 'Bob',
            'avatarUrl': null,
            'expiresAt': '2026-12-02T10:00:00.000Z',
            'createdAt': '2026-12-01T10:00:00.000Z',
          },
        ],
      }),
    );

    final d = (await service.delegations('d1')).single;

    expect(d.isActiveAt(DateTime.utc(2026, 12, 2, 9)), isTrue);
    expect(d.isActiveAt(DateTime.utc(2026, 12, 2, 11)), isFalse);
  });

  test('grant puts the delegation of this friend on this device', () async {
    final service = serviceAnswering(
      (_) => json(200, {
        'userId': 'u1',
        'displayName': 'Bob',
        'avatarUrl': null,
        'expiresAt': null,
        'createdAt': '2026-12-01T10:00:00.000Z',
      }),
    );

    await service.grant('d1', 'u1');

    expect(requests.single.method, 'PUT');
    expect(requests.single.url.path, '/v1/devices/d1/delegations/u1');
  });

  test('grant without an end date sends an empty body', () async {
    final service = serviceAnswering((_) => json(200, grantAnswer));

    await service.grant('d1', 'u1');

    expect(jsonDecode(requests.single.body), isEmpty);
  });

  test('grant with an end date sends it in UTC', () async {
    final service = serviceAnswering((_) => json(200, grantAnswer));

    await service.grant(
      'd1',
      'u1',
      expiresAt: DateTime.utc(2026, 12, 2, 10, 30),
    );

    expect(jsonDecode(requests.single.body), {
      'expiresAt': '2026-12-02T10:30:00.000Z',
    });
  });

  test('an end date in the past is explained', () async {
    final service = serviceAnswering((_) => problem(400, 'expires_in_past'));

    await expectLater(
      service.grant('d1', 'u1', expiresAt: DateTime.utc(2020)),
      throwsA(
        isA<DevicesFailure>().having(
          (e) => e.message,
          'message',
          contains('future'),
        ),
      ),
    );
  });

  test('revoke deletes it', () async {
    final service = serviceAnswering((_) => http.Response('', 204));

    await service.revoke('d1', 'u1');

    expect(requests.single.method, 'DELETE');
    expect(requests.single.url.path, '/v1/devices/d1/delegations/u1');
  });

  test('not_friend becomes a message for the user', () async {
    final service = serviceAnswering((_) => problem(403, 'not_friend'));

    await expectLater(
      service.grant('d1', 'u1'),
      throwsA(
        isA<DevicesFailure>()
            .having((e) => e.code, 'code', 'not_friend')
            .having((e) => e.message, 'message', contains('friends')),
      ),
    );
  });

  test('an unknown code gets the generic message', () async {
    final service = serviceAnswering((_) => problem(500, 'boom'));

    await expectLater(
      service.list(),
      throwsA(
        isA<DevicesFailure>().having(
          (e) => e.message,
          'message',
          'Something went wrong. Please try again.',
        ),
      ),
    );
  });

  test('list reads the platform, online and current flags', () async {
    final service = serviceAnswering(
      (_) => json(200, {
        'devices': [
          {
            'id': 'd1',
            'name': 'Alice PC',
            'platform': 'web',
            'online': true,
            'current': true,
          },
        ],
      }),
    );

    final device = (await service.list()).single;

    expect(device.platform, 'web');
    expect(device.online, isTrue);
    expect(device.current, isTrue);
  });

  test('rename sends the new name', () async {
    final service = serviceAnswering((_) => json(200, {'id': 'd1'}));

    await service.rename('d1', 'Kitchen speaker');

    expect(requests.single.method, 'PATCH');
    expect(requests.single.url.path, '/v1/devices/d1');
    expect(jsonDecode(requests.single.body), {'name': 'Kitchen speaker'});
  });

  test('playOn moves the sound of the room to the device', () async {
    final service = serviceAnswering((_) => json(200, {'canControl': true}));

    await service.playOn('r1', 'd1');

    expect(requests.single.method, 'PUT');
    expect(requests.single.url.path, '/v1/rooms/r1/playback/device');
    expect(jsonDecode(requests.single.body), {'deviceId': 'd1'});
  });

  test('playOn on an offline device is explained', () async {
    final service = serviceAnswering((_) => problem(409, 'device_offline'));

    await expectLater(
      service.playOn('r1', 'd1'),
      throwsA(
        isA<DevicesFailure>().having(
          (e) => e.message,
          'message',
          contains('offline'),
        ),
      ),
    );
  });
}
