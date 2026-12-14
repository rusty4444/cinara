import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/database/app_database.dart';
import 'package:plezy/services/plex_api_cache.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/models/transcode_quality_preset.dart';
import 'package:plezy/services/plex_client.dart';
import 'package:plezy/services/plex_transcode_subtitle_decision.dart';

import '../test_helpers/backend_client_fixtures.dart';

/// A decision body whose selected part carries [streams].
Map<String, Object?> _decision(List<Map<String, Object?>> streams) => {
  'MediaContainer': {
    'transcodeDecisionCode': 1001,
    'Metadata': [
      {
        'Media': [
          {
            'container': 'mp4',
            'protocol': 'hls',
            'selected': true,
            'Part': [
              {'id': 99, 'Stream': streams},
            ],
          },
        ],
      },
    ],
  },
};

Map<String, Object?> _subtitle(int id, {String? decision, Object? burn}) => {
  'id': id,
  'streamType': 3,
  'codec': 'srt',
  'decision': ?decision,
  'burn': ?burn,
};

void main() {
  group('burnedSubtitleStreamIdsFromDecision', () {
    test('finds subtitle streams the decision burns', () {
      final body = _decision([
        {'id': 1, 'streamType': 1, 'decision': 'transcode'},
        _subtitle(7, decision: 'burn'),
        _subtitle(8, decision: 'copy'),
        _subtitle(9, burn: '1'),
      ]);

      expect(burnedSubtitleStreamIdsFromDecision(body), {7, 9});
    });

    test('reads nothing from bodies that are not decisions', () {
      expect(burnedSubtitleStreamIdsFromDecision(null), isEmpty);
      expect(burnedSubtitleStreamIdsFromDecision('<html>'), isEmpty);
      expect(burnedSubtitleStreamIdsFromDecision({'MediaContainer': {}}), isEmpty);
    });

    test('a requested burn is not reported as unrequested', () {
      expect(unrequestedBurnedSubtitleStreamIds({7}, requestedBurnStreamId: 7), isEmpty);
      expect(unrequestedBurnedSubtitleStreamIds({7, 8}, requestedBurnStreamId: 7), {8});
      expect(unrequestedBurnedSubtitleStreamIds({7}, requestedBurnStreamId: null), {7});
      expect(unrequestedBurnedSubtitleStreamIds(const {}, requestedBurnStreamId: null), isEmpty);
    });
  });

  group('transcode start with a client-rendered subtitle (#2813)', () {
    late AppDatabase db;
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      PlexApiCache.initialize(db);
    });
    tearDown(() async => db.close());

    final externalSrt = MediaSubtitleTrack(
      id: 8,
      codec: 'srt',
      languageCode: 'spa',
      selected: true,
      forced: false,
      key: '/library/streams/8',
      external: true,
    );

    Future<({List<http.Request> requests, ({String? startPath, TranscodeDecisionOutcome outcome}) result})> run({
      required bool serverKeepsBurning,
      MediaSubtitleTrack? track,
    }) async {
      final requests = <http.Request>[];
      var cleared = false;
      final client = testPlexClient(
        serverId: ServerId('server-id'),
        handler: (request) async {
          requests.add(request);
          if (request.method == 'PUT' && request.url.path == '/library/parts/99') {
            if (request.url.queryParameters['subtitleStreamID'] == '0') cleared = true;
            return http.Response('', 200);
          }
          final burns = !cleared || serverKeepsBurning;
          return http.Response(
            jsonEncode(_decision([if (burns) _subtitle(7, decision: 'burn')])),
            200,
            headers: {'content-type': 'application/json'},
          );
        },
      );
      addTearDown(client.close);
      final result = await client.buildTranscodeStartPath(
        ratingKey: '42',
        mediaIndex: 0,
        preset: TranscodeQualityPreset.p720_3mbps,
        sessionIdentifier: 'session-id',
        transcodeSessionId: 'transcode-id',
        selectedSubtitleTrack: track,
        partId: 99,
      );
      return (requests: requests, result: result);
    }

    test('asks for no burn-in when the client renders the subtitle', () async {
      final run0 = await run(serverKeepsBurning: false, track: externalSrt);
      final firstDecision = run0.requests.first;
      expect(firstDecision.url.queryParameters['subtitles'], 'none');
    });

    test('clears a stale server-side selection that the decision burns, then re-asks once', () async {
      final r = await run(serverKeepsBurning: false, track: externalSrt);

      final puts = r.requests.where((req) => req.method == 'PUT').toList();
      expect(puts, hasLength(1));
      expect(puts.single.url.queryParameters['subtitleStreamID'], '0');
      final decisions = r.requests.where((req) => req.url.path.endsWith('/decision')).toList();
      expect(decisions, hasLength(2));
      expect(r.result.outcome, TranscodeDecisionOutcome.transcodeOk);
      expect(Uri.parse(r.result.startPath!).queryParameters['subtitles'], 'none');
    });

    test('does not loop when the server keeps burning', () async {
      final r = await run(serverKeepsBurning: true, track: externalSrt);

      expect(r.requests.where((req) => req.method == 'PUT'), hasLength(1));
      expect(r.requests.where((req) => req.url.path.endsWith('/decision')), hasLength(2));
      expect(r.result.outcome, TranscodeDecisionOutcome.transcodeOk);
    });

    test('a requested burn of an embedded track is left alone', () async {
      final embedded = MediaSubtitleTrack(id: 7, codec: 'srt', languageCode: 'eng', selected: true, forced: false);
      final r = await run(serverKeepsBurning: true, track: embedded);

      // One PUT aims the burn; nothing clears it.
      final puts = r.requests.where((req) => req.method == 'PUT').toList();
      expect(puts.map((p) => p.url.queryParameters['subtitleStreamID']), ['7']);
      expect(r.requests.where((req) => req.url.path.endsWith('/decision')), hasLength(1));
      expect(Uri.parse(r.result.startPath!).queryParameters['subtitles'], 'burn');
    });
  });
}
