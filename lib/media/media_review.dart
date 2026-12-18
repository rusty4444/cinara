/// A critic review attached to a film or show (Plex `Review` elements, from
/// `/library/metadata/{id}?includeReviews=1`; the text and verdict come from
/// Rotten Tomatoes).
enum ReviewVerdict { fresh, rotten, unknown }

class MediaReview {
  /// The critic's name (Plex `tag`).
  final String reviewer;

  /// The publication, e.g. "Variety" (Plex `source`).
  final String? source;

  /// The review quote.
  final String text;

  /// The full review online, when the server gives one.
  final String? link;

  final ReviewVerdict verdict;

  const MediaReview({required this.reviewer, required this.text, this.source, this.link, this.verdict = .unknown});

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
}
