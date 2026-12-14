import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/plex_auth_service.dart';
import 'package:plezy/services/plex_client.dart';
import 'package:plezy/services/startup_network_gate.dart';
import 'package:plezy/utils/media_server_http_client.dart';

PlexConnection _conn({
  String address = '192.168.1.10',
  bool local = true,
  bool relay = false,
  bool ipv6 = false,
  String protocol = 'http',
}) => PlexConnection(
  protocol: protocol,
  address: address,
  port: 32400,
  uri: '$protocol://$address:32400',
  local: local,
  relay: relay,
  ipv6: ipv6,
);

/// Loopback PMS root answering `/` with 200 and counting hits.
Future<(HttpServer, List<int>)> _startPlexRoot() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final hits = <int>[0];
  server.listen((request) async {
    hits[0]++;
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write(jsonEncode({'MediaContainer': <String, Object?>{}}));
    await request.response.close();
  });
  return (server, hits);
}

void main() {
  setUp(StartupNetworkGate.instance.resetForTest);
  tearDown(() {
    StartupNetworkGate.instance.resetForTest();
    debugPreferSecureLocalConnectionsOverride = null;
  });

  group('canOutrankForSweep', () {
    final localV4 = _conn();
    final localV6 = _conn(address: 'fd00::10', ipv6: true);
    final remote = _conn(address: '203.0.113.5', local: false);
    final relay = _conn(address: 'relay.plex.direct', local: false, relay: true, protocol: 'https');

    test('a local IPv4 winner skips remote, relay and IPv6 candidates', () {
      expect(canOutrankForSweep(_conn(address: '192.168.1.11'), localV4), isTrue);
      expect(canOutrankForSweep(localV6, localV4), isFalse);
      expect(canOutrankForSweep(remote, localV4), isFalse);
      expect(canOutrankForSweep(relay, localV4), isFalse);
    });

    test('a relay winner still measures every direct candidate', () {
      expect(canOutrankForSweep(localV4, relay), isTrue);
      expect(canOutrankForSweep(localV6, relay), isTrue);
      expect(canOutrankForSweep(remote, relay), isTrue);
    });

    test('an IPv6 winner measures IPv4 and IPv6 siblings in its class', () {
      expect(canOutrankForSweep(localV4, localV6), isTrue);
      expect(canOutrankForSweep(_conn(address: 'fd00::11', ipv6: true), localV6), isTrue);
      expect(canOutrankForSweep(remote, localV6), isFalse);
    });
  });

  test('secure local connections default to the legacy behaviour (on)', () {
    expect(preferSecureLocalConnectionsEnabled(), isTrue);
    debugPreferSecureLocalConnectionsOverride = false;
    expect(preferSecureLocalConnectionsEnabled(), isFalse);
  });

  test('an aborted connection probe returns promptly as a failure', () async {
    final hang = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => hang.close(force: true));
    hang.listen((_) {}); // accepts, never answers

    final abort = AbortController();
    final stopwatch = Stopwatch()..start();
    final pending = PlexClient.testConnectionWithLatency(
      'http://127.0.0.1:${hang.port}',
      'token',
      timeout: const Duration(seconds: 10),
      abort: abort,
    );
    Timer(const Duration(milliseconds: 50), abort.abort);
    final result = await pending;

    expect(result.success, isFalse);
    expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('cold start: the first endpoint is emitted at once, the sweep waits for Home', () async {
    final (root, hits) = await _startPlexRoot();
    addTearDown(() => root.close(force: true));
    final uri = 'http://127.0.0.1:${root.port}';
    final server = PlexServer.fromJson({
      'name': 'Home Server',
      'clientIdentifier': 'srv-1',
      'accessToken': 'token-1',
      'owned': true,
      'connections': [
        {'protocol': 'http', 'address': '127.0.0.1', 'port': root.port, 'uri': uri, 'local': true, 'relay': false},
      ],
    });

    StartupNetworkGate.instance.arm();
    final iterator = StreamIterator(server.findBestWorkingConnection());
    expect(await iterator.moveNext(), isTrue);
    expect(iterator.current.uri, uri);
    final afterRace = hits[0];

    final drained = iterator.moveNext();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(hits[0], afterRace, reason: 'no sweep probes until Home has content');

    StartupNetworkGate.instance.open('home_first_load');
    // The sweep confirms the same endpoint, so the stream ends without a
    // second emission.
    expect(await drained, isFalse);
    expect(hits[0], afterRace + 2, reason: 'one sweep measurement of two attempts');
  });
}
