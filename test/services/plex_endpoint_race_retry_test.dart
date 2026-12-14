import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/plex_auth_service.dart';

Map<String, dynamic> _serverJson(String uri, int port) => {
  'name': 'Home Server',
  'clientIdentifier': 'srv-1',
  'accessToken': 'token-1',
  'owned': true,
  'connections': [
    {'protocol': 'http', 'address': '127.0.0.1', 'port': port, 'uri': uri, 'local': true, 'relay': false},
  ],
};

/// Loopback PMS root that answers 503 to the first [failFirst] requests.
Future<(HttpServer, List<int>)> _startFlakyPlexRoot({required int failFirst}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final hits = <int>[0];
  server.listen((request) async {
    hits[0]++;
    if (hits[0] <= failFirst) {
      request.response.statusCode = HttpStatus.serviceUnavailable;
    } else {
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'MediaContainer': <String, Object?>{}}));
    }
    await request.response.close();
  });
  return (server, hits);
}

void main() {
  setUp(() {
    PlexServer.connectionRaceRetryDelays = const [Duration(milliseconds: 10), Duration(milliseconds: 10)];
  });
  tearDown(() {
    PlexServer.connectionRaceRetryDelays = PlexServer.defaultConnectionRaceRetryDelays;
  });

  test('default retry schedule backs off 2s, 5s, 15s', () {
    expect(PlexServer.defaultConnectionRaceRetryDelays, const [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 15),
    ]);
  });

  test('retries the endpoint race after a race finds no working endpoint', () async {
    final (root, hits) = await _startFlakyPlexRoot(failFirst: 1);
    addTearDown(() => root.close(force: true));
    final uri = 'http://127.0.0.1:${root.port}';
    final server = PlexServer.fromJson(_serverJson(uri, root.port));

    final emitted = await server.findBestWorkingConnection().map((c) => c.uri).toList();

    expect(emitted.first, uri);
    expect(hits[0], greaterThan(1));
  });

  test('gives up after the retry schedule is exhausted', () async {
    final (root, hits) = await _startFlakyPlexRoot(failFirst: 1 << 30);
    addTearDown(() => root.close(force: true));
    final uri = 'http://127.0.0.1:${root.port}';
    final server = PlexServer.fromJson(_serverJson(uri, root.port));

    final emitted = await server.findBestWorkingConnection().toList();

    expect(emitted, isEmpty);
    // One initial race plus one per retry delay.
    expect(hits[0], 3);
  });

  test('does not retry once a race emitted a connection', () async {
    final (root, hits) = await _startFlakyPlexRoot(failFirst: 0);
    addTearDown(() => root.close(force: true));
    final uri = 'http://127.0.0.1:${root.port}';
    final server = PlexServer.fromJson(_serverJson(uri, root.port));

    final emitted = await server.findBestWorkingConnection().map((c) => c.uri).toList();

    expect(emitted, [uri]);
    final hitsAfterFirstRace = hits[0];
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(hits[0], hitsAfterFirstRace);
  });
}
