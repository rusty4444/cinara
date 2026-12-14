import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plezy/database/app_database.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/screens/preroll_player_screen.dart';
import 'package:plezy/services/plex_api_cache.dart';
import 'package:plezy/services/plex_cinema_extras.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/player_streams.dart';

const _movie = MediaItem.plex(id: 'movie-1', kind: MediaKind.movie, title: 'Movie', serverId: 'srv');
const _trailer1 = MediaItem.plex(id: 't1', kind: MediaKind.clip, title: 'Trailer 1', subtype: 'trailer');
const _trailer2 = MediaItem.plex(id: 't2', kind: MediaKind.clip, title: 'Trailer 2', subtype: 'trailer');
const _preroll = MediaItem.plex(id: 'pr', kind: MediaKind.clip, title: 'Pre-roll');

const _prerollOnly = CinemaExtrasPreference(playPreroll: true, trailerCount: 0);

/// Records opens; completion and errors are driven by the test.
class _FakePlayer implements Player {
  final opened = <String>[];
  final completed = StreamController<bool>.broadcast();
  final errors = StreamController<PlayerError>.broadcast();
  bool disposed = false;

  @override
  late final PlayerStreams streams = emptyPlayerStreams(completed: completed.stream, error: errors.stream);

  @override
  Future<void> open(
    Media media, {
    bool play = true,
    bool isLive = false,
    List<SubtitleTrack>? externalSubtitles,
    Duration? timelineDuration,
    Duration timelineOffset = Duration.zero,
  }) async => opened.add(media.uri);

  @override
  Future<void> playOrPause() async {}

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) async => disposed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('selectCinemaExtras', () {
    test('keeps the pre-roll and the requested trailers, in server order', () {
      final extras = selectCinemaExtras(
        [_trailer1, _trailer2, _preroll, _movie],
        movieId: 'movie-1',
        preference: const CinemaExtrasPreference(playPreroll: true, trailerCount: 2),
      );
      expect(extras.map((e) => e.id), ['t1', 't2', 'pr']);
    });

    test('drops the trailing pre-roll when pre-rolls are off', () {
      final extras = selectCinemaExtras(
        [_trailer1, _preroll, _movie],
        movieId: 'movie-1',
        preference: const CinemaExtrasPreference(playPreroll: false, trailerCount: 1),
      );
      expect(extras.map((e) => e.id), ['t1']);
    });

    test('a lone pre-roll is not mistaken for a trailer when the server sent no trailers', () {
      final extras = selectCinemaExtras(
        [_preroll, _movie],
        movieId: 'movie-1',
        preference: const CinemaExtrasPreference(playPreroll: false, trailerCount: 2),
      );
      expect(extras, isEmpty);
    });

    test('nothing ahead of the movie, or no movie in the queue, plays nothing', () {
      expect(selectCinemaExtras([_movie], movieId: 'movie-1', preference: _prerollOnly), isEmpty);
      expect(selectCinemaExtras([_preroll], movieId: 'movie-1', preference: _prerollOnly), isEmpty);
    });
  });

  group('launchGetsCinemaExtras', () {
    bool gets({
      MediaItem item = _movie,
      CinemaExtrasPreference preference = _prerollOnly,
      bool isOffline = false,
      bool inWatchTogether = false,
      bool fromQueue = false,
      bool resuming = false,
    }) => launchGetsCinemaExtras(
      item: item,
      preference: preference,
      isOffline: isOffline,
      inWatchTogether: inWatchTogether,
      fromQueue: fromQueue,
      resuming: resuming,
    );

    test('a Plex movie started from the beginning qualifies when opted in', () {
      expect(gets(), isTrue);
      expect(gets(preference: const CinemaExtrasPreference(playPreroll: false, trailerCount: 3)), isTrue);
    });

    test('off by default and never for resumes, downloads, rooms, queues or non-movies', () {
      expect(gets(preference: const CinemaExtrasPreference(playPreroll: false, trailerCount: 0)), isFalse);
      expect(gets(resuming: true), isFalse);
      expect(gets(isOffline: true), isFalse);
      expect(gets(inWatchTogether: true), isFalse);
      expect(gets(fromQueue: true), isFalse);
      expect(
        gets(
          item: const MediaItem.plex(id: 'e', kind: MediaKind.episode, title: 'Episode'),
        ),
        isFalse,
      );
      expect(
        gets(
          item: const MediaItem.jellyfin(id: 'm', kind: MediaKind.movie, title: 'Movie'),
        ),
        isFalse,
      );
    });
  });

  group('fetchPlexCinemaExtras', () {
    late AppDatabase db;
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      PlexApiCache.initialize(db);
    });
    tearDown(() async => db.close());

    Map<String, Object?> clip(String id, {String? subtype}) => {
      'ratingKey': id,
      'key': '/library/metadata/$id',
      'type': 'clip',
      'title': 'Clip $id',
      'subtype': ?subtype,
      'Media': [
        {
          'id': 1,
          'Part': [
            {'id': 2, 'key': '/library/parts/$id/0/file.mp4'},
          ],
        },
      ],
    };

    test('asks the server for the trailer count and plays the prefixed parts with the token', () async {
      final requests = <http.Request>[];
      final client = testPlexClient(
        serverId: ServerId('srv'),
        handler: (request) async {
          requests.add(request);
          if (request.url.path == '/') {
            return http.Response(
              jsonEncode({
                'MediaContainer': {'machineIdentifier': 'machine-1'},
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({
              'MediaContainer': {
                'playQueueID': 7,
                'playQueueVersion': 1,
                'Metadata': [
                  clip('t1', subtype: 'trailer'),
                  clip('pr'),
                  {'ratingKey': 'movie-1', 'key': '/library/metadata/movie-1', 'type': 'movie', 'title': 'Movie'},
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        },
      );
      addTearDown(client.close);

      final clips = await fetchPlexCinemaExtras(
        client,
        _movie,
        const CinemaExtrasPreference(playPreroll: true, trailerCount: 1),
      );

      final post = requests.singleWhere((r) => r.method == 'POST');
      expect(post.url.path, '/playQueues');
      expect(post.url.queryParameters['extrasPrefixCount'], '1');
      expect(post.url.queryParameters['uri'], endsWith('/library/metadata/movie-1'));
      expect(clips.map((c) => c.isTrailer), [true, false]);
      expect(clips.first.url, contains('/library/parts/t1/0/file.mp4'));
      expect(clips.first.url, contains('X-Plex-Token='));
    });

    test('a server failure means no extras, never an error', () async {
      final client = testPlexClient(serverId: ServerId('srv'), handler: (_) async => http.Response('nope', 500));
      addTearDown(client.close);

      expect(await fetchPlexCinemaExtras(client, _movie, _prerollOnly), isEmpty);
    });
  });

  group('PrerollPlayerScreen', () {
    const clips = [
      CinemaExtraClip(title: 'Trailer', url: 'http://pms/trailer.mp4', isTrailer: true),
      CinemaExtraClip(title: 'Pre-roll', url: 'http://pms/preroll.mp4', isTrailer: false),
    ];

    Future<(_FakePlayer, ValueNotifier<bool>)> pump(WidgetTester tester) async {
      final player = _FakePlayer();
      final popped = ValueNotifier(false);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PrerollPlayerScreen(
                      clips: clips,
                      playerFactory: () => player,
                      videoBuilder: (_) => const SizedBox(),
                    ),
                  ),
                );
                popped.value = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      return (player, popped);
    }

    testWidgets('plays each extra in turn and returns once the last ends', (tester) async {
      final (player, popped) = await pump(tester);
      expect(player.opened, ['http://pms/trailer.mp4']);

      player.completed.add(true);
      await tester.pumpAndSettle();
      expect(player.opened, ['http://pms/trailer.mp4', 'http://pms/preroll.mp4']);

      player.completed.add(true);
      await tester.pumpAndSettle();
      expect(player.disposed, isTrue);
      expect(popped.value, isTrue);
    });

    testWidgets('OK on the focused Skip button moves to the next extra', (tester) async {
      final (player, _) = await pump(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(player.opened.last, 'http://pms/preroll.mp4');
    });

    testWidgets('Back skips every extra and releases the player', (tester) async {
      final (player, popped) = await pump(tester);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      await navigator.maybePop();
      await tester.pumpAndSettle();

      expect(player.disposed, isTrue);
      expect(popped.value, isTrue);
      expect(player.opened, ['http://pms/trailer.mp4']);
    });
  });
}
