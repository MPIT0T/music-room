import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/auth/session_store.dart';
import 'package:music_room/core/api_client.dart';
import 'package:music_room/core/queue_service.dart';
import 'package:music_room/data/models/room_playback.dart';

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

const item = {
  'id': 'i1',
  'track': {
    'id': 't1',
    'title': 'Song',
    'artist': 'Band',
    'durationMs': null,
    'coverUrl': null,
  },
  'addedBy': null,
  'votes': 3,
  'myVote': true,
  'createdAt': '2026-11-22T10:00:00.000Z',
};

const track2 = {
  'id': '11111111-1111-4111-8111-111111111111',
  'title': 'Song',
  'artist': 'Band',
  'durationMs': 180000,
  'coverUrl': null,
};

const item2 = {
  'id': '22222222-2222-4222-8222-222222222222',
  'track': track2,
  'votes': 2,
  'myVote': true,
  'createdAt': '2026-12-10T18:00:00.000Z',
};

void main() {
  late List<http.Request> requests;

  setUp(() {
    requests = [];
    // In-memory secure storage: the test needs no token, the mock ignores headers
    FlutterSecureStorage.setMockInitialValues({});
  });

  QueueService serviceAnswering(http.Response Function(http.Request) answer) {
    final client = MockClient((request) async {
      requests.add(request);
      return answer(request);
    });
    return QueueService(
      api: ApiClient(
        httpClient: client,
        baseUrl: 'http://api.test',
        store: SessionStore(),
      ),
    );
  }

  test('queue parses the queue and a null playing track', () async {
    final service = serviceAnswering(
      (_) => json(200, {
        'playing': null,
        'queue': [item],
      }),
    );

    final queue = await service.queue('r1');

    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/v1/rooms/r1/tracks');
    expect(queue.playing, isNull);
    expect(queue.queue.single.id, 'i1');
    expect(queue.queue.single.votes, 3);
    expect(queue.queue.single.myVote, isTrue);
    expect(queue.queue.single.track.durationMs, isNull);
  });

  test('queue parses the playing track', () async {
    final service = serviceAnswering(
      (_) => json(200, {'playing': item, 'queue': <Object>[]}),
    );

    final queue = await service.queue('r1');

    expect(queue.playing?.track.title, 'Song');
    expect(queue.queue, isEmpty);
  });

  test('vote sends a PUT on the item vote', () async {
    final service = serviceAnswering((_) => http.Response('', 204));

    await service.vote('r1', 'i1');

    expect(requests.single.method, 'PUT');
    expect(requests.single.url.path, '/v1/rooms/r1/tracks/i1/vote');
  });

  test('unvote sends a DELETE on the item vote', () async {
    final service = serviceAnswering((_) => http.Response('', 204));

    await service.unvote('r1', 'i1');

    expect(requests.single.method, 'DELETE');
    expect(requests.single.url.path, '/v1/rooms/r1/tracks/i1/vote');
  });

  test('a refused vote becomes a QueueFailure with a message', () async {
    final service = serviceAnswering((_) => problem(403, 'not_invited'));

    await expectLater(
      service.vote('r1', 'i1'),
      throwsA(
        isA<QueueFailure>()
            .having((f) => f.code, 'code', 'not_invited')
            .having((f) => f.message, 'message', contains('invited')),
      ),
    );
  });

  test('an unknown code gets the generic message', () async {
    final service = serviceAnswering((_) => problem(500, 'boom'));

    await expectLater(
      service.queue('r1'),
      throwsA(
        isA<QueueFailure>()
            .having((f) => f.code, 'code', 'boom')
            .having((f) => f.message, 'message', contains('try again')),
      ),
    );
  });

  test('vote sends the position in x-location', () async {
    final service = serviceAnswering((_) => http.Response('', 204));

    await service.vote('r1', 'i1', location: '45.750000,4.850000');

    expect(requests.single.method, 'PUT');
    expect(requests.single.url.path, '/v1/rooms/r1/tracks/i1/vote');
    expect(requests.single.headers['x-location'], '45.750000,4.850000');
  });

  test('vote and unvote send no x-location by default', () async {
    final service = serviceAnswering((_) => http.Response('', 204));

    await service.vote('r1', 'i1');
    await service.unvote('r1', 'i1');

    expect(requests.map((r) => r.method), ['PUT', 'DELETE']);
    expect(requests.every((r) => !r.headers.containsKey('x-location')), isTrue);
  });

  test('a refused vote becomes a readable QueueFailure', () async {
    final service = serviceAnswering((_) => problem(403, 'outside_place'));

    expect(
      service.vote('r1', 'i1'),
      throwsA(
        isA<QueueFailure>()
            .having((e) => e.code, 'code', 'outside_place')
            .having((e) => e.message, 'message', contains('too far')),
      ),
    );
  });

  test('search encodes the query and reads the tracks', () async {
    final service = serviceAnswering(
      (_) => json(200, {
        'tracks': [track2],
      }),
    );

    final tracks = await service.search('rock & roll');

    expect(requests.single.url.path, '/v1/tracks');
    expect(requests.single.url.queryParameters['q'], 'rock & roll');
    expect(tracks.single.title, 'Song');
    expect(tracks.single.durationMs, 180000);
  });

  test('addTrack posts the track id', () async {
    final service = serviceAnswering((_) => json(201, item2));

    await service.addTrack('r1', track2['id']! as String, location: '1,2');

    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/v1/rooms/r1/tracks');
    expect(jsonDecode(requests.single.body), {'trackId': track2['id']});
    expect(requests.single.headers['x-location'], '1,2');
  });

  test('skip sends the expected item and reads the new queue', () async {
    final service = serviceAnswering(
      (_) => json(200, {'playing': item2, 'queue': []}),
    );

    final queue = await service.skip('r1', expectedItemId: 'i1');

    expect(requests.single.url.path, '/v1/rooms/r1/skip');
    expect(jsonDecode(requests.single.body), {'expectedRoomTrackId': 'i1'});
    expect(queue.playing?.id, item2['id']);
    expect(queue.queue, isEmpty);
  });

  test('playback reads the snapshot, the device and canControl', () async {
    final service = serviceAnswering(
      (_) => json(200, {
        'playback': {
          'roomTrackId': item2['id'],
          'trackId': track2['id'],
          'playing': true,
          'positionMs': 5000,
          'at': '2026-12-10T18:00:00.000Z',
        },
        'activeDeviceId': 'd1',
        'canControl': true,
      }),
    );

    final playback = await service.playback('r1');

    expect(playback.activeDeviceId, 'd1');
    expect(playback.canControl, isTrue);
    expect(playback.snapshot?.positionMs, 5000);
  });

  test('setPlayback sends playing and the position in ms', () async {
    final service = serviceAnswering((_) => http.Response('', 204));

    await service.setPlayback(
      'r1',
      playing: false,
      position: const Duration(seconds: 12),
    );

    expect(requests.single.method, 'PUT');
    expect(requests.single.url.path, '/v1/rooms/r1/playback');
    expect(jsonDecode(requests.single.body), {
      'playing': false,
      'positionMs': 12000,
    });
  });

  test('streamUrl reads the url', () async {
    final service = serviceAnswering(
      (_) => json(200, {'url': 'https://audio.test/a.mp3'}),
    );

    expect(await service.streamUrl('t1'), 'https://audio.test/a.mp3');
    expect(requests.single.url.path, '/v1/tracks/t1/stream');
  });

  group('PlaybackSnapshot.positionAt', () {
    final at = DateTime.utc(2026, 12, 10, 18);
    PlaybackSnapshot snap({required bool playing}) => PlaybackSnapshot(
      roomTrackId: 'i',
      trackId: 't',
      playing: playing,
      positionMs: 5000,
      at: at,
    );

    test('adds the elapsed time while playing', () {
      expect(
        snap(playing: true).positionAt(at.add(const Duration(seconds: 3))),
        const Duration(seconds: 8),
      );
    });

    test('stays put while paused', () {
      expect(
        snap(playing: false).positionAt(at.add(const Duration(seconds: 3))),
        const Duration(seconds: 5),
      );
    });

    test('never goes below zero when the clocks differ', () {
      expect(
        snap(playing: true).positionAt(at.subtract(const Duration(minutes: 1))),
        Duration.zero,
      );
    });
  });
}
