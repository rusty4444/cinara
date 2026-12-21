/// A critic or Plex community user review attached to a film or show.
///
/// Critic reviews come from Plex `Review` elements on
/// `/library/metadata/{id}?includeReviews=1` (Rotten Tomatoes text and
/// verdict). Plex user reviews come from `https://community.plex.tv/api`.
enum ReviewVerdict { fresh, rotten, unknown }

enum MediaReviewKind { critic, plexUser }

class MediaReview {
  /// The reviewer's name (critic `tag` or Plex user `displayName` / `username`).
  final String reviewer;

  /// The publication for critic reviews, e.g. "Variety" (Plex `source`).
  final String? source;

  /// The review text / quote.
  final String text;

  /// The full review online, when the server gives one (critic reviews).
  final String? link;

  final ReviewVerdict verdict;

  final MediaReviewKind kind;

  /// Plex user avatar URL (for [MediaReviewKind.plexUser]).
  final String? avatarUrl;

  /// Timestamp of a Plex user review.
  final DateTime? date;

  /// Star rating on a 0–5 scale (may be fractional, e.g. 4.5).
  final double? starRating;

  final int reactionsCount;
  final int commentCount;
  final bool hasSpoilers;
  final bool isSelf;
  final bool isFriend;

  bool get isPlexUser => kind == MediaReviewKind.plexUser;

  const MediaReview({
    required this.reviewer,
    required this.text,
    this.source,
    this.link,
    this.verdict = .unknown,
    this.kind = .critic,
    this.avatarUrl,
    this.date,
    this.starRating,
    this.reactionsCount = 0,
    this.commentCount = 0,
    this.hasSpoilers = false,
    this.isSelf = false,
    this.isFriend = false,
  });

  /// Parses the `Review` list from a Plex metadata JSON object. Entries with
  /// no quote are dropped; reviewer falls back to the source.
  static List<MediaReview> listFromPlex(Map<String, dynamic>? metadata) {
    final raw = metadata?['Review'];
    if (raw is! List) return const [];
    final reviews = <MediaReview>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final text = _clean(entry['text']);
      if (text == null) continue;
      final source = _clean(entry['source']);
      final reviewer = _clean(entry['tag']) ?? source;
      if (reviewer == null) continue;
      reviews.add(
        MediaReview(
          reviewer: reviewer,
          source: source == reviewer ? null : source,
          text: text,
          link: _clean(entry['link']),
          verdict: verdictFromImage(entry['image']),
        ),
      );
    }
    return reviews;
  }

  /// Parses a Plex community GraphQL `Activity` node (`ActivityReview` or
  /// `ActivityWatchReview`) into a [MediaReview] with [MediaReviewKind.plexUser].
  ///
  /// Returns `null` when the node is not a review type, has an empty message,
  /// has a non-published status, or lacks a reviewer name.
  static MediaReview? fromCommunityActivity(
    Map<dynamic, dynamic> json, {
    bool isSelf = false,
    bool isFriend = false,
  }) {
    final typename = json['__typename'];
    if (typename is String &&
        typename.isNotEmpty &&
        typename != 'ActivityReview' &&
        typename != 'ActivityWatchReview') {
      return null;
    }

    final status = _clean(json['status']);
    if (status != null && status.toUpperCase() != 'PUBLISHED') {
      return null;
    }

    final message = _cleanMessage(json['message']);
    if (message == null) return null;

    final user = json['userV2'];
    if (user is! Map) return null;
    final reviewer = _clean(user['displayName']) ?? _clean(user['username']);
    if (reviewer == null) return null;

    final avatarUrl = _clean(user['avatar']);
    final rawDate = json['date'];
    final date = rawDate is String ? DateTime.tryParse(rawDate) : null;
    final starRating = _parseStarRating(json['reviewRating'] ?? json['rating']);

    return MediaReview(
      reviewer: reviewer,
      text: message,
      kind: .plexUser,
      avatarUrl: avatarUrl,
      date: date,
      starRating: starRating,
      reactionsCount: _parseInt(json['reactionsCount']),
      commentCount: _parseInt(json['commentCount']),
      hasSpoilers: json['hasSpoilers'] == true,
      isSelf: isSelf,
      isFriend: isFriend,
    );
  }

  /// `rottentomatoes://image.review.fresh` / `.rotten`.
  static ReviewVerdict verdictFromImage(Object? image) {
    if (image is! String) return .unknown;
    final lower = image.toLowerCase();
    if (lower.endsWith('.fresh')) return .fresh;
    if (lower.endsWith('.rotten')) return .rotten;
    return .unknown;
  }

  static String? _clean(Object? value) {
    if (value is! String) return null;
    final trimmed = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String? _cleanMessage(Object? value) {
    if (value is! String) return null;
    final normalized = value.replaceAll('\r\n', '\n').trim();
    return normalized.isEmpty ? null : normalized;
  }

  static double? _parseStarRating(Object? value) {
    final double? parsed;
    if (value is num) {
      parsed = value.toDouble();
    } else if (value is String) {
      parsed = double.tryParse(value);
    } else {
      parsed = null;
    }
    if (parsed == null || !parsed.isFinite) return null;
    return parsed.clamp(0.0, 5.0).toDouble();
  }

  static int _parseInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}
