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

  const PlexCommunityReviews({this.selfReview, this.friends = const [], this.top = const []});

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

  return [?selfReview, ...friends.take(friendCount), ...top.take(userCount), ...critics.take(criticCount)];
}

class PlexCommunityException implements Exception {
  final bool rateLimited;

  const PlexCommunityException({this.rateLimited = false});
}

class PlexOwnReview {
  final String id;
  final String message;
  final bool hasSpoilers;
  final int rating;

  const PlexOwnReview({required this.id, required this.message, required this.hasSpoilers, required this.rating});

  /// Reads a review activity. Lenient about everything except the id and the
  /// text: a review Plex returns with an unexpected rating or spoiler shape
  /// must still be editable, or the user could only ever post a duplicate.
  /// [fallbackRating] and [fallbackSpoilers] are what was just sent, for a
  /// mutation response that leaves them out.
  static PlexOwnReview? _tryParse(Object? activity, {int fallbackRating = 0, bool fallbackSpoilers = false}) {
    if (activity is! Map) return null;
    final id = activity['id'];
    final message = activity['message'];
    if (id is! String || id.isEmpty || message is! String || message.trim().isEmpty) return null;
    final rawRating = activity['reviewRating'] ?? activity['rating'];
    final rating = rawRating is num && rawRating.isFinite ? rawRating.round().clamp(0, 10).toInt() : fallbackRating;
    final spoilers = activity['hasSpoilers'];
    return PlexOwnReview(
      id: id,
      message: message,
      hasSpoilers: spoilers is bool ? spoilers : fallbackSpoilers,
      rating: rating,
    );
  }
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

  const PlexCommunityClient({this.httpClient, this.requestTimeout = const Duration(seconds: 15)});

  static const _getReview = r'''
query GetReview($metadataID: ID!) {
  metadataReviewV2(metadata: {id: $metadataID}, ignoreFutureMetadata: true) {
    __typename
    ... on Activity { id date privacy }
    ... on ActivityReview { reviewRating: rating message hasSpoilers status }
    ... on ActivityWatchReview { reviewRating: rating message hasSpoilers status }
  }
}
''';

  static const _createReview = r'''
mutation createReview($input: CreateReviewInput!) {
  createReview(input: $input) { __typename id date privacy reviewRating: rating message hasSpoilers status }
}
''';

  static const _updateReview = r'''
mutation updateReview($id: ID!, $input: UpdateReviewInput!) {
  updateReview(id: $id, input: $input) { __typename id date reviewRating: rating message hasSpoilers status }
}
''';

  Future<Map<String, dynamic>> _request(
    String accountToken,
    String operation,
    String query,
    Map<String, Object> variables,
  ) async {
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
            body: jsonEncode({'operationName': operation, 'query': query, 'variables': variables}),
          )
          .timeout(requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) throw const PlexCommunityException();
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final errors = decoded['errors'];
      if (errors is List && errors.isNotEmpty) {
        throw PlexCommunityException(
          rateLimited: errors.any((e) => e is Map && e['message'] == 'Rate limit exceeded!'),
        );
      }
      return decoded['data'] as Map<String, dynamic>;
    } on PlexCommunityException {
      rethrow;
    } catch (_) {
      throw const PlexCommunityException();
    } finally {
      if (httpClient == null) client.close();
    }
  }

  Future<PlexOwnReview?> fetchOwnReview({required String metadataId, required String accountToken}) async {
    final data = await _request(accountToken, 'GetReview', _getReview, {'metadataID': metadataId});
    if (!data.containsKey('metadataReviewV2')) throw const PlexCommunityException();
    // Null, a rating-only activity or anything else without text: no review yet.
    return PlexOwnReview._tryParse(data['metadataReviewV2']);
  }

  Future<PlexOwnReview> saveReview({
    required String metadataId,
    required String accountToken,
    String? reviewId,
    required String message,
    required int rating,
    bool hasSpoilers = false,
  }) async {
    if (rating < 1 || rating > 10 || message.trim().length < 7) throw const PlexCommunityException();
    final operation = reviewId == null ? 'createReview' : 'updateReview';
    final data = await _request(accountToken, operation, reviewId == null ? _createReview : _updateReview, {
      'id': ?reviewId,
      'input': {'metadata': metadataId, 'hasSpoilers': hasSpoilers, 'message': message, 'rating': rating},
    });
    final saved = PlexOwnReview._tryParse(data[operation], fallbackRating: rating, fallbackSpoilers: hasSpoilers);
    if (saved == null) throw const PlexCommunityException();
    return saved;
  }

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

    try {
      final data = await _request(accountToken, _operationName, _getPrePlayReviewsQuery, {
        'metadataID': metadataId,
        'first': first,
        'skipPlexReviews': false,
        'ignoreFutureMetadata': true,
      });

      final rawSelf = data['selfReview'];
      final selfReview = rawSelf is Map ? MediaReview.fromCommunityActivity(rawSelf, isSelf: true) : null;

      final friends = _parseNodes(data['friendsReviews'], isFriend: true);
      final top = _parseNodes(data['topReviews']);

      appLogger.i(
        'Plex community reviews for $metadataId: '
        'self=${selfReview != null ? 1 : 0}, friends=${friends.length}, top=${top.length}',
      );

      return PlexCommunityReviews(selfReview: selfReview, friends: friends, top: top);
    } catch (e) {
      appLogger.d('Plex community reviews unavailable for $metadataId', error: e);
      return PlexCommunityReviews.empty;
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
