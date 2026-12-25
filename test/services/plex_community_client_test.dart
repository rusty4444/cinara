import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/media/media_review.dart';
import 'package:plezy/services/plex_community_client.dart';

MediaReview _userReview(String id, {bool isSelf = false, bool isFriend = false}) => MediaReview(
  reviewer: id,
  text: 'Review $id',
  kind: MediaReviewKind.plexUser,
  starRating: 4.0,
  isSelf: isSelf,
  isFriend: isFriend,
);

MediaReview _criticReview(String id) =>
    MediaReview(reviewer: id, source: 'Pub $id', text: 'Critic $id', verdict: ReviewVerdict.fresh);

List<MediaReview> _makeUsers(String prefix, int count, {bool isFriend = false}) =>
    List.generate(count, (i) => _userReview('$prefix$i', isFriend: isFriend));

List<MediaReview> _makeCritics(int count) => List.generate(count, (i) => _criticReview('c$i'));

void main() {
  group('own Plex reviews', () {
    const activity = {
      '__typename': 'ActivityWatchReview',
      'id': 'r1',
      'message': 'Wonderful film',
      'hasSpoilers': true,
      'reviewRating': 9,
    };

    for (final update in [false, true]) {
      final operation = update ? 'updateReview' : 'createReview';
      test('$operation sends the account token and exact mutation variables', () async {
        late http.Request sent;
        final client = PlexCommunityClient(
          httpClient: MockClient((request) async {
            sent = request;
            return http.Response(
              jsonEncode({
                'data': {
                  operation: {...activity, 'hasSpoilers': update},
                },
              }),
              200,
            );
          }),
        );
        final result = await client.saveReview(
          metadataId: 'movie',
          accountToken: 'account',
          reviewId: update ? 'r1' : null,
          message: 'Wonderful film',
          rating: 9,
          hasSpoilers: update,
        );
        expect(sent.method, 'POST');
        expect(sent.url.toString(), 'https://community.plex.tv/api');
        expect(sent.headers['X-Plex-Token'], 'account');
        expect(sent.headers['Accept'], 'application/graphql+json, application/json');
        expect(sent.headers['Content-Type'], startsWith('application/json'));
        final body = jsonDecode(sent.body) as Map<String, dynamic>;
        final query = update
            ? r'mutation updateReview($id: ID!, $input: UpdateReviewInput!) { updateReview(id: $id, input: $input) { __typename id date reviewRating: rating message hasSpoilers status } }'
            : r'mutation createReview($input: CreateReviewInput!) { createReview(input: $input) { __typename id date privacy reviewRating: rating message hasSpoilers status } }';
        expect(
          {...body, 'query': (body['query'] as String).replaceAll(RegExp(r'\s+'), ' ').trim()},
          {
            'operationName': operation,
            'query': query,
            'variables': {
              if (update) 'id': 'r1',
              'input': {'metadata': 'movie', 'hasSpoilers': update, 'message': 'Wonderful film', 'rating': 9},
            },
          },
        );
        expect(result.id, 'r1');
        expect(result.rating, 9);
        expect(result.hasSpoilers, update);
      });
    }

    Future<PlexOwnReview?> load(Object? response, {int status = 200}) {
      return PlexCommunityClient(
        httpClient: MockClient((_) async => http.Response(jsonEncode(response), status)),
      ).fetchOwnReview(metadataId: 'movie', accountToken: 'account');
    }

    test('a review with an odd rating or no spoiler flag still loads, so it is edited and not duplicated', () async {
      final review = await load({
        'data': {
          'metadataReviewV2': {
            '__typename': 'ActivityReview',
            'id': 'r7',
            'message': 'Wonderful film',
            'reviewRating': 8.0,
          },
        },
      });
      expect(review!.id, 'r7');
      expect(review.rating, 8);
      expect(review.hasSpoilers, isFalse);
    });

    test('GetReview returns text and distinguishes absent reviews from missing fields', () async {
      late http.Request sent;
      final client = PlexCommunityClient(
        httpClient: MockClient((request) async {
          sent = request;
          return http.Response(
            jsonEncode({
              'data': {'metadataReviewV2': activity},
            }),
            200,
          );
        }),
      );
      final review = await client.fetchOwnReview(metadataId: 'movie', accountToken: 'account');
      expect(sent.headers['X-Plex-Token'], 'account');
      expect(jsonDecode(sent.body)['operationName'], 'GetReview');
      expect(jsonDecode(sent.body)['variables'], {'metadataID': 'movie'});
      expect(review!.message, 'Wonderful film');
      expect(review.rating, 9);
      expect(review.hasSpoilers, isTrue);
      for (final type in [null, 'ActivityRating', 'ActivityWatchRating']) {
        expect(
          await load({
            'data': {
              'metadataReviewV2': type == null ? null : {'__typename': type},
            },
          }),
          isNull,
        );
      }
      await expectLater(load({'data': {}}), throwsA(isA<PlexCommunityException>()));
      await expectLater(load({}, status: 500), throwsA(isA<PlexCommunityException>()));
      await expectLater(
        load({
          'errors': [
            {'message': 'Failed'},
          ],
          'data': {'metadataReviewV2': null},
        }),
        throwsA(isA<PlexCommunityException>()),
      );
    });

    for (final error in ['Rate limit exceeded!', 'Failed', null]) {
      test('save fails on ${error ?? 'missing mutation data'}', () async {
        final client = PlexCommunityClient(
          httpClient: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'data': {if (error != null) 'createReview': activity},
                if (error != null)
                  'errors': [
                    {'message': error},
                  ],
              }),
              200,
            ),
          ),
        );
        await expectLater(
          client.saveReview(metadataId: 'movie', accountToken: 'account', message: 'Wonderful film', rating: 9),
          throwsA(
            isA<PlexCommunityException>().having((e) => e.rateLimited, 'rateLimited', error == 'Rate limit exceeded!'),
          ),
        );
      });
    }
  });

  group('plexDiscoverIdFromGuid', () {
    test('extracts the last path segment from plex:// movie and show GUIDs', () {
      expect(plexDiscoverIdFromGuid('plex://movie/5d77682454c0f0001f301a49'), '5d77682454c0f0001f301a49');
      expect(plexDiscoverIdFromGuid('plex://show/5d9c086fe9d5a1001f4d7a10'), '5d9c086fe9d5a1001f4d7a10');
      expect(plexDiscoverIdFromGuid('plex://movie/abc123/'), 'abc123');
      expect(plexDiscoverIdFromGuid('plex://movie/abc123?foo=bar'), 'abc123');
    });

    test('returns null for null, empty, incomplete, or non-plex GUIDs', () {
      expect(plexDiscoverIdFromGuid(null), isNull);
      expect(plexDiscoverIdFromGuid(''), isNull);
      expect(plexDiscoverIdFromGuid('   '), isNull);
      expect(plexDiscoverIdFromGuid('plex://'), isNull);
      expect(plexDiscoverIdFromGuid('plex://movie/'), isNull);
      expect(plexDiscoverIdFromGuid('com.plexapp.agents.imdb://tt0133093?lang=en'), isNull);
      expect(plexDiscoverIdFromGuid('tmdb://603'), isNull);
    });
  });

  group('MediaReview.fromCommunityActivity', () {
    test('parses name, avatar, date, rating, message, and metadata fields', () {
      final review = MediaReview.fromCommunityActivity({
        '__typename': 'ActivityWatchReview',
        'id': 'act-1',
        'date': '2025-04-07T14:30:00Z',
        'reactionsCount': 12,
        'commentCount': 3,
        'reviewRating': 9,
        'message': '  Loved the cinematography.\n\nA real standout.  ',
        'hasSpoilers': true,
        'status': 'PUBLISHED',
        'userV2': {
          'id': 'u1',
          'username': 'samr',
          'displayName': 'Sam Russell',
          'avatar': 'https://plex.tv/users/abc/avatar',
        },
      }, isFriend: true);

      expect(review, isNotNull);
      expect(review!.kind, MediaReviewKind.plexUser);
      expect(review.isPlexUser, isTrue);
      expect(review.reviewer, 'Sam Russell');
      expect(review.avatarUrl, 'https://plex.tv/users/abc/avatar');
      expect(review.date, DateTime.utc(2025, 4, 7, 14, 30));
      expect(review.starRating, 4.5);
      expect(review.text, 'Loved the cinematography.\n\nA real standout.');
      expect(review.reactionsCount, 12);
      expect(review.commentCount, 3);
      expect(review.hasSpoilers, isTrue);
      expect(review.isFriend, isTrue);
      expect(review.isSelf, isFalse);
      expect(review.verdict, ReviewVerdict.unknown);
    });

    test('falls back to username when displayName is missing or blank', () {
      final review = MediaReview.fromCommunityActivity({
        '__typename': 'ActivityReview',
        'reviewRating': 6,
        'message': 'Solid watch.',
        'userV2': {'username': 'moviebuff99', 'displayName': '   '},
      }, isSelf: true);

      expect(review, isNotNull);
      expect(review!.reviewer, 'moviebuff99');
      expect(review.starRating, 3.0);
      expect(review.isSelf, isTrue);
    });

    test('drops nodes with empty or missing message (bare ratings)', () {
      final base = {
        '__typename': 'ActivityReview',
        'reviewRating': 10,
        'userV2': {'displayName': 'Alex'},
      };
      expect(MediaReview.fromCommunityActivity(base), isNull);
      expect(MediaReview.fromCommunityActivity({...base, 'message': ''}), isNull);
      expect(MediaReview.fromCommunityActivity({...base, 'message': '   \n\t  '}), isNull);
    });

    test('drops non-published status and allows absent status', () {
      final base = {
        '__typename': 'ActivityReview',
        'reviewRating': 8,
        'message': 'Great film.',
        'userV2': {'displayName': 'Alex'},
      };
      expect(MediaReview.fromCommunityActivity(base), isNotNull);
      expect(MediaReview.fromCommunityActivity({...base, 'status': 'PUBLISHED'}), isNotNull);
      expect(MediaReview.fromCommunityActivity({...base, 'status': 'PENDING'}), isNull);
      expect(MediaReview.fromCommunityActivity({...base, 'status': 'REJECTED'}), isNull);
    });

    test('drops non-review activity types and missing userV2', () {
      expect(
        MediaReview.fromCommunityActivity({
          '__typename': 'ActivityWatchRating',
          'message': 'Should be ignored.',
          'userV2': {'displayName': 'Alex'},
        }),
        isNull,
      );
      expect(MediaReview.fromCommunityActivity({'__typename': 'ActivityReview', 'message': 'No user here.'}), isNull);
    });
  });

  group('mergeDetailReviews', () {
    test('returns empty list for empty inputs', () {
      expect(mergeDetailReviews(), isEmpty);
    });

    test('branch 1 (T + C < 10): keeps all top and critics, fills remaining up to 20 with friends', () {
      final self = _userReview('self', isSelf: true);
      final merged = mergeDetailReviews(
        selfReview: self,
        friends: _makeUsers('f', 15, isFriend: true),
        top: _makeUsers('t', 3),
        critics: _makeCritics(4),
      );

      // friendCount = min(15, 20 - 7) = 13, userCount = 3, criticCount = 4 (+ self = 21)
      expect(merged.length, 21);
      expect(merged.first.reviewer, 'self');
      expect(merged.sublist(1, 14).map((r) => r.reviewer), List.generate(13, (i) => 'f$i'));
      expect(merged.sublist(14, 17).map((r) => r.reviewer), ['t0', 't1', 't2']);
      expect(merged.sublist(17, 21).map((r) => r.reviewer), ['c0', 'c1', 'c2', 'c3']);
    });

    test('branch 2 (T + C >= 10, T < 5): caps friends at 15-T and fills remainder with critics', () {
      final merged = mergeDetailReviews(
        friends: _makeUsers('f', 20, isFriend: true),
        top: _makeUsers('t', 2),
        critics: _makeCritics(15),
      );

      // friendCount = min(20, 13) = 13, userCount = 2, criticCount = min(15, 5) = 5
      expect(merged.length, 20);
      expect(merged.where((r) => r.isFriend), hasLength(13));
      expect(merged.where((r) => r.isPlexUser && !r.isFriend), hasLength(2));
      expect(merged.where((r) => !r.isPlexUser), hasLength(5));

      final noFriends = mergeDetailReviews(top: _makeUsers('t', 2), critics: _makeCritics(15));
      // friendCount = 0, userCount = 2, criticCount = min(15, 18) = 15
      expect(noFriends.length, 17);
      expect(noFriends.take(2).map((r) => r.reviewer), ['t0', 't1']);
      expect(noFriends.skip(2).length, 15);
    });

    test('branch 3 (T + C >= 10, T >= 5, C < 5): caps friends at 15-C and fills remainder with top', () {
      final merged = mergeDetailReviews(
        friends: _makeUsers('f', 20, isFriend: true),
        top: _makeUsers('t', 15),
        critics: _makeCritics(3),
      );

      // friendCount = min(20, 12) = 12, criticCount = 3, userCount = min(15, 5) = 5
      expect(merged.length, 20);
      expect(merged.sublist(0, 12).map((r) => r.reviewer), List.generate(12, (i) => 'f$i'));
      expect(merged.sublist(12, 17).map((r) => r.reviewer), List.generate(5, (i) => 't$i'));
      expect(merged.sublist(17, 20).map((r) => r.reviewer), ['c0', 'c1', 'c2']);

      final fewFriends = mergeDetailReviews(
        friends: _makeUsers('f', 2, isFriend: true),
        top: _makeUsers('t', 20),
        critics: _makeCritics(3),
      );
      // friendCount = 2, criticCount = 3, userCount = min(20, 15) = 15
      expect(fewFriends.length, 20);
      expect(fewFriends.where((r) => r.isFriend), hasLength(2));
      expect(fewFriends.where((r) => r.isPlexUser && !r.isFriend), hasLength(15));
      expect(fewFriends.where((r) => !r.isPlexUser), hasLength(3));
    });

    test('branch 4 (T >= 5, C >= 5, F < 10): takes all friends, up to 15-F top, remainder critics', () {
      final merged = mergeDetailReviews(
        friends: _makeUsers('f', 3, isFriend: true),
        top: _makeUsers('t', 15),
        critics: _makeCritics(10),
      );

      // friendCount = 3, userCount = min(15, 12) = 12, criticCount = min(10, 5) = 5
      expect(merged.length, 20);
      expect(merged.sublist(0, 3).map((r) => r.reviewer), ['f0', 'f1', 'f2']);
      expect(merged.sublist(3, 15).map((r) => r.reviewer), List.generate(12, (i) => 't$i'));
      expect(merged.sublist(15, 20).map((r) => r.reviewer), List.generate(5, (i) => 'c$i'));

      final moderateTop = mergeDetailReviews(top: _makeUsers('t', 8), critics: _makeCritics(20));
      // friendCount = 0, userCount = 8, criticCount = min(20, 12) = 12
      expect(moderateTop.length, 20);
      expect(moderateTop.where((r) => r.isPlexUser), hasLength(8));
      expect(moderateTop.where((r) => !r.isPlexUser), hasLength(12));
    });

    test('branch 5 (F >= 10, T >= 5, C >= 5): caps at 10 friends, 5 top, 5 critics in order', () {
      final self = _userReview('me', isSelf: true);
      final merged = mergeDetailReviews(
        selfReview: self,
        friends: _makeUsers('f', 14, isFriend: true),
        top: _makeUsers('t', 12),
        critics: _makeCritics(11),
      );

      expect(merged.length, 21);
      expect(merged[0].reviewer, 'me');
      expect(merged.sublist(1, 11).map((r) => r.reviewer), List.generate(10, (i) => 'f$i'));
      expect(merged.sublist(11, 16).map((r) => r.reviewer), List.generate(5, (i) => 't$i'));
      expect(merged.sublist(16, 21).map((r) => r.reviewer), List.generate(5, (i) => 'c$i'));
    });
  });

  group('PlexCommunityClient.fetchReviews', () {
    test('posts GetPrePlayReviews GraphQL query with plex account token and parses buckets', () async {
      late http.Request captured;
      final mockClient = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'data': {
              'selfReview': {
                '__typename': 'ActivityReview',
                'date': '2025-05-01T10:00:00Z',
                'reviewRating': 10,
                'message': 'My own review.',
                'userV2': {'displayName': 'Me', 'username': 'me'},
              },
              'friendsReviews': {
                'nodes': [
                  {
                    '__typename': 'ActivityWatchReview',
                    'date': '2025-04-20T10:00:00Z',
                    'reviewRating': 9,
                    'message': 'Friend review.',
                    'userV2': {'displayName': 'Friend One'},
                  },
                  {
                    '__typename': 'ActivityWatchReview',
                    'reviewRating': 8,
                    'message': '',
                    'userV2': {'displayName': 'Bare Rating Friend'},
                  },
                ],
              },
              'topReviews': {
                'nodes': [
                  {
                    '__typename': 'ActivityReview',
                    'reviewRating': 7,
                    'message': 'Top community review.',
                    'status': 'PUBLISHED',
                    'userV2': {'username': 'cinephile'},
                  },
                  {
                    '__typename': 'ActivityReview',
                    'reviewRating': 2,
                    'message': 'Rejected review.',
                    'status': 'REJECTED',
                    'userV2': {'username': 'spammer'},
                  },
                ],
              },
            },
          }),
          200,
        );
      });
      addTearDown(mockClient.close);

      final client = PlexCommunityClient(httpClient: mockClient);
      final result = await client.fetchReviews(
        metadataId: '5d77682454c0f0001f301a49',
        accountToken: 'secret-account-token',
      );

      expect(captured.method, 'POST');
      expect(captured.url.toString(), 'https://community.plex.tv/api');
      expect(captured.headers['X-Plex-Token'], 'secret-account-token');
      expect(captured.headers['Content-Type'], contains('application/json'));
      expect(captured.headers['Accept'], contains('application/graphql+json'));

      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['operationName'], 'GetPrePlayReviews');
      expect(body['variables'], {
        'metadataID': '5d77682454c0f0001f301a49',
        'first': 20,
        'skipPlexReviews': false,
        'ignoreFutureMetadata': true,
      });

      expect(result.selfReview?.reviewer, 'Me');
      expect(result.selfReview?.isSelf, isTrue);
      expect(result.friends, hasLength(1));
      expect(result.friends.single.reviewer, 'Friend One');
      expect(result.friends.single.isFriend, isTrue);
      expect(result.top, hasLength(1));
      expect(result.top.single.reviewer, 'cinephile');
      expect(result.top.single.starRating, 3.5);
    });

    test('returns empty gracefully on HTTP error, network error, or blank credentials', () async {
      final errorClient = MockClient((_) async => http.Response('Server error', 500));
      addTearDown(errorClient.close);
      expect(
        (await PlexCommunityClient(
          httpClient: errorClient,
        ).fetchReviews(metadataId: 'abc', accountToken: 'tok')).isEmpty,
        isTrue,
      );

      final throwingClient = MockClient((_) async => throw Exception('offline'));
      addTearDown(throwingClient.close);
      expect(
        (await PlexCommunityClient(
          httpClient: throwingClient,
        ).fetchReviews(metadataId: 'abc', accountToken: 'tok')).isEmpty,
        isTrue,
      );

      expect((await const PlexCommunityClient().fetchReviews(metadataId: '', accountToken: 'tok')).isEmpty, isTrue);
      expect((await const PlexCommunityClient().fetchReviews(metadataId: 'abc', accountToken: '')).isEmpty, isTrue);
    });
  });
}
