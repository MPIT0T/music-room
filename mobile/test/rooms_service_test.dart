import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/auth/session_store.dart';
import 'package:music_room/core/api_client.dart';
import 'package:music_room/core/rooms_service.dart';
import 'package:music_room/data/models/room.dart';

http.Response json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

const createdRoom = {
  'id': 'r1',
  'ownerId': 'u1',
  'name': 'Party',
  'description': null,
  'visibility': 'public',
  'accessPolicy': 'place_time',
  'window': null,
  'place': null,
  'beaconMinor': null,
  'version': 1,
  'createdAt': '2026-11-25T10:00:00.000Z',
  'updatedAt': '2026-11-25T10:00:00.000Z',
};

void main() {
  late List<http.Request> requests;

  setUp(() {
    requests = [];
    // In-memory secure storage: the test needs no token, the mock ignores headers
    FlutterSecureStorage.setMockInitialValues({});
  });

  RoomService serviceAnswering(http.Response Function(http.Request) answer) {
    final client = MockClient((request) async {
      requests.add(request);
      return answer(request);
    });
    return RoomService(
      api: ApiClient(
        httpClient: client,
        baseUrl: 'http://api.test',
        store: SessionStore(),
      ),
    );
  }

  test('createRoom sends the place_time rule', () async {
    final service = serviceAnswering((_) => json(201, createdRoom));

    await service.createRoom(
      'Party',
      RoomVisibility.public,
      AccessPolicy.placeTime,
      window: (
        start: DateTime.utc(2026, 12, 1, 18),
        end: DateTime.utc(2026, 12, 1, 23),
      ),
      place: (lat: 45.75, lng: 4.85, radiusM: 100),
    );

    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/v1/rooms');
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(body['accessPolicy'], 'place_time');
    expect(body['window'], {
      'start': '2026-12-01T18:00:00.000Z',
      'end': '2026-12-01T23:00:00.000Z',
    });
    expect(body['place'], {'lat': 45.75, 'lng': 4.85, 'radiusM': 100});
  });

  test('createRoom tells the lists that a room was created', () async {
    final service = serviceAnswering((_) => json(201, createdRoom));
    var created = 0;
    service.created.listen((_) => created++);

    await service.createRoom(
      'Party',
      RoomVisibility.public,
      AccessPolicy.everyone,
    );
    await Future<void>.delayed(Duration.zero);

    expect(created, 1);
  });

  test('a failed createRoom tells nobody', () async {
    final service = serviceAnswering(
      (_) => json(403, {'code': 'room_limit_reached'}),
    );
    var created = 0;
    service.created.listen((_) => created++);

    await expectLater(
      service.createRoom('Party', RoomVisibility.public, AccessPolicy.everyone),
      throwsA(isA<RoomFailure>()),
    );
    await Future<void>.delayed(Duration.zero);

    expect(created, 0);
  });

  test('createRoom sends no window nor place by default', () async {
    final service = serviceAnswering((_) => json(201, createdRoom));

    await service.createRoom(
      'Party',
      RoomVisibility.public,
      AccessPolicy.everyone,
    );

    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(body['window'], isNull);
    expect(body['place'], isNull);
  });

  test('createRoom reads the window and place the API returns', () async {
    // Body copied from a real POST /v1/rooms answer (201)
    final service = serviceAnswering(
      (_) => json(201, {
        ...createdRoom,
        'window': {
          'start': '2026-12-10T18:00:00.000Z',
          'end': '2026-12-10T23:00:00.000Z',
        },
        'place': {'lat': 45.75, 'lng': 4.85, 'radiusM': 100},
      }),
    );

    final room = await service.createRoom(
      'Party',
      RoomVisibility.public,
      AccessPolicy.placeTime,
    );

    expect(room.windowStart, DateTime.utc(2026, 12, 10, 18));
    expect(room.windowEnd, DateTime.utc(2026, 12, 10, 23));
    expect(room.placeLat, 45.75);
    expect(room.placeLon, 4.85);
    expect(room.placeRadius, 100);
  });

  test('createRoom maps a 403 premium_required to a RoomFailure', () async {
    final service = serviceAnswering(
      (_) => json(403, {
        'type': '/problems/premium-required',
        'title': 'Premium required',
        'status': 403,
        'code': 'premium_required',
      }),
    );

    expect(
      service.createRoom(
        'Party',
        RoomVisibility.public,
        AccessPolicy.placeTime,
      ),
      throwsA(
        isA<RoomFailure>().having((e) => e.code, 'code', 'premium_required'),
      ),
    );
  });

  test('updateRoom sends only the changes, with the version as ETag', () async {
    final service = serviceAnswering(
      (_) => json(200, {...createdRoom, 'name': 'New', 'version': 3}),
    );
    final room = Room.fromJson({...createdRoom, 'version': 2});

    final updated = await service.updateRoom(room, {'name': 'New'});

    expect(requests.single.method, 'PATCH');
    expect(requests.single.url.path, '/v1/rooms/r1');
    expect(requests.single.headers['if-match'], '"2"');
    expect(jsonDecode(requests.single.body), {'name': 'New'});
    expect(updated.version, 3);
  });

  test('a room changed meanwhile is explained, not overwritten', () async {
    final service = serviceAnswering(
      (_) => http.Response(
        jsonEncode({'status': 412, 'code': 'precondition_failed'}),
        412,
        headers: {'content-type': 'application/problem+json'},
      ),
    );

    await expectLater(
      service.updateRoom(Room.fromJson(createdRoom), {'name': 'New'}),
      throwsA(
        isA<RoomFailure>()
            .having((e) => e.code, 'code', 'precondition_failed')
            .having((e) => e.message, 'message', contains('changed')),
      ),
    );
  });

  test('deleteRoom deletes the room and tells the lists to reload', () async {
    final service = serviceAnswering((_) => http.Response('', 204));
    var reloads = 0;
    service.created.listen((_) => reloads++);

    await service.deleteRoom('r1');
    await Future<void>.delayed(Duration.zero);

    expect(requests.single.method, 'DELETE');
    expect(requests.single.url.path, '/v1/rooms/r1');
    expect(reloads, 1);
  });
}
