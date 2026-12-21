import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../media/media_review.dart';
import '../utils/app_logger.dart';

/// Plex community GraphQL response split by bucket: the user's own review,
/// friends' reviews, and top community reviews.
class PlexCommunityReviews {
  final MediaReview? selfReview;
  final List<MediaReview> friends;
  final List<MediaReview> top;

  const PlexCommunityReviews({
    this.selfReview,
    this.friends = const [],
    this.top = const [],
  });

  static const empty = PlexCommunityReviews();

  bool get isEmpty => selfReview == null && friends.isEmpty && top.isEmpty;
}

/// Extracts the Plex Discover metadata ID from a `plex://` GUID
/// (e.g. `plex://movie/5d7768...` -> `5d7768...`).
///
/// Returns `null` when [guid] is null, empty, does not start with `plex://`,
/// or lacks an ID segment.
String? plexDiscoverIdFromGuid(String? guid) {
  if (guid == null) return null;
  final trimmed = guid.trim();
  if (!trimmed.startsWith('plex://')) return null;
  final withoutQuery = trimmed.split('?').first.split('#').first;
  final segments = withoutQuery.split('/').where((s) => s.isNotEmpty).toList();
  // Expect at least `plex:`, type (e.g. `movie` / `show`), and the id segment.
  if (segments.length < 3) return null;
  return segments.last;
}

/// Merges Plex community reviews and Rotten Tomatoes critic reviews using the
/// official Plex Tizen detail-screen allocator and ordering:
/// `[selfReview (if present), ...friends, ...top, ...critics]`.
List<MediaReview> mergeDetailReviews({
  MediaReview? selfReview,
  List<MediaReview> friends = const [],
  List<MediaReview> top = const [],
  List<MediaReview> critics = const [],
}) {
  final f = friends.length;
  final t = top.length;
  final c = critics.length;

  final int friendCount;
  final int userCount;
  final int criticCount;

  if (t + c < 10) {
    friendCount = math.min(f, 20 - (t + c));
    userCount = t;
    criticCount = c;
  } else if (t < 5) {
    friendCount = math.min(f, 15 - t);
    userCount = t;
    criticCount = math.min(c, 20 - (friendCount + userCount));
  } else if (c < 5) {
    friendCount = math.min(f, 15 - c);
    criticCount = c;
    userCount = math.min(t, 20 - (friendCount + criticCount));
  } else if (f < 10) {
    friendCount = f;
    userCount = math.min(t, 15 - friendCount);
    criticCount = math.min(c, 20 - (friendCount + userCount));
  } else {
    friendCount = math.min(f, 10);
    userCount = math.min(t, 5);
    criticCount = math.min(c, 5);
  }

  return [
    ?selfReview,
    ...friends.take(friendCount),
    ...top.take(userCount),
    ...critics.take(criticCount),
  ];
}

/// Minimal GraphQL client for `https://community.plex.tv/api`.
class PlexCommunityClient {
  static final Uri _endpoint = Uri.parse('https://community.plex.tv/api');

  static const String _operationName = 'GetPrePlayReviews';

  static const String _getPrePlayReviewsQuery = '''
query GetPrePlayReviews(\$metadataID: ID!, \$first: PaginationInt, \$skipPlexReviews: Boolean = false, \$ignoreFutureMetadata: Boolean = true) {
  selfReview: metadataReviewV2(metadata: {id: \$metadataID}, ignoreFutureMetadata: \$ignoreFutureMetadata) {
    ...reviewFields
  }
  topReviews: metadataReviewsV2(metadata: {id: \$metadataID}, type: TOP, first: \$first) @skip(if: \$skipPlexReviews) {
    nodes { ...reviewFields }
  }
  friendsReviews: metadataReviewsV2(metadata: {id: \$metadataID}, type: FRIENDS, first: \$first) @skip(if: \$skipPlexReviews) {
    nodes { ...reviewFields }
  }
}
fragment reviewFields on Activity {
  __typename
  ... on Activity {
    id
    date
    privacy
    reactionsCount
    reactionsTypes
    commentCount
    userV2 { id username displayName avatar }
  }
  ... on ActivityReview { reviewRating: rating message hasSpoilers status }
  ... on ActivityWatchReview { reviewRating: rating message hasSpoilers status }
}
''';

  final http.Client? httpClient;
  final Duration requestTimeout;

  const PlexCommunityClient({
    this.httpClient,
    this.requestTimeout = const Duration(seconds: 15),
  });

  /// Fetches self, friends, and top Plex user reviews for [metadataId] using
  /// the plex.tv [accountToken]. Returns [PlexCommunityReviews.empty] on any
  /// network, HTTP, or payload error.
  Future<PlexCommunityReviews> fetchReviews({
    required String metadataId,
    required String accountToken,
    int first = 20,
  }) async {
    if (metadataId.isEmpty || accountToken.isEmpty) {
      return PlexCommunityReviews.empty;
    }

    final ownsClient = httpClient == null;
    final client = httpClient ?? http.Client();
    try {
      final response = await client
          .post(
            _endpoint,
            headers: {
              'X-Plex-Token': accountToken,
              'Content-Type': 'application/json',
              'Accept': 'application/graphql+json, application/json',
            },
            body: jsonEncode({
              'operationName': _operationName,
              'query': _getPrePlayReviewsQuery,
              'variables': {
                'metadataID': metadataId,
                'first': first,
                'skipPlexReviews': false,
                'ignoreFutureMetadata': true,
              },
            }),
          )
          .timeout(requestTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        appLogger.d('Plex community reviews HTTP ${response.statusCode} for $metadataId');
        return PlexCommunityReviews.empty;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return PlexCommunityReviews.empty;
      final data = decoded['data'];
      if (data is! Map) return PlexCommunityReviews.empty;

      final rawSelf = data['selfReview'];
      final selfReview = rawSelf is Map
          ? MediaReview.fromCommunityActivity(rawSelf, isSelf: true)
          : null;

      final friends = _parseNodes(data['friendsReviews'], isFriend: true);
      final top = _parseNodes(data['topReviews']);

      appLogger.i(
        'Plex community reviews for $metadataId: '
        'self=${selfReview != null ? 1 : 0}, friends=${friends.length}, top=${top.length}',
      );

      return PlexCommunityReviews(
        selfReview: selfReview,
        friends: friends,
        top: top,
      );
    } catch (e) {
      appLogger.d('Plex community reviews unavailable for $metadataId', error: e);
      return PlexCommunityReviews.empty;
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  static List<MediaReview> _parseNodes(Object? connection, {bool isFriend = false}) {
    if (connection is! Map) return const [];
    final nodes = connection['nodes'];
    if (nodes is! List) return const [];
    final reviews = <MediaReview>[];
    for (final node in nodes) {
      if (node is! Map) continue;
      final parsed = MediaReview.fromCommunityActivity(node, isFriend: isFriend);
      if (parsed != null) reviews.add(parsed);
    }
    return reviews;
  }
}
