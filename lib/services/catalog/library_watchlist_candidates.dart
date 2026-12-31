import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_server_client.dart';
import '../../models/catalog/catalog_item.dart';
import '../../utils/app_logger.dart';
import 'catalog_source.dart';

/// A watchlist-capable catalog source paired with a library item's ids in
/// that source's terms (see [resolveWatchlistCandidates]).
typedef WatchlistCandidate = ({CatalogSource source, CatalogItemIds ids});

/// The library item a watchlist entry for [item] acts on: movies and shows
/// themselves, and for a season or episode the show it belongs to
/// (watchlists hold whole titles). Null when [item] has no such title, or a
/// season/episode does not carry its show's id.
MediaItem? watchlistTargetFor(MediaItem item) {
  switch (item.kind) {
    case MediaKind.movie:
    case MediaKind.show:
      return item;
    case MediaKind.season:
    case MediaKind.episode:
      final showId = item.kind == MediaKind.episode ? item.grandparentId : item.grandparentId ?? item.parentId;
      if (showId == null || showId.isEmpty) return null;
      final showTitle = item.kind == MediaKind.episode
          ? item.grandparentTitle
          : item.grandparentTitle ?? item.parentTitle;
      // Only the id, kind and server are read downstream (external-id fetch
      // and the candidate cache key); the guid is the child's, so drop it.
      return item.copyWith(id: showId, kind: MediaKind.show, title: showTitle, guid: null);
    default:
      return null;
  }
}

/// Resolve which of [sources] can hold [item] on their watchlist, with the
/// ids each source needs for membership/mutation.
///
/// The item's external ids come from its owning server ([client]); each
/// source then maps them to its own id forms (MAL and AniList go through
/// Fribb; Plex Discover matches server-side). A source that cannot hold the
/// item (non-anime on MAL, no usable ids) is simply absent from the result.
/// Per-source resolution failures are logged and skipped so one flaky
/// provider does not hide the rest, and reported through [onSourceFailed] so a
/// caller can tell that partial answer from a complete one; a failed
/// external-id fetch throws.
Future<List<WatchlistCandidate>> resolveWatchlistCandidates({
  required MediaServerClient? client,
  required MediaItem item,
  required List<CatalogSource> sources,
  void Function(CatalogSource source)? onSourceFailed,
}) async {
  if (client == null || sources.isEmpty) return const [];
  final ids = await client.fetchExternalIds(item.id);
  if (!ids.hasAny) return const [];
  final candidates = <WatchlistCandidate>[];
  for (final source in sources) {
    try {
      final resolved = await source.resolveItemIds(item.kind, ids);
      if (resolved != null) candidates.add((source: source, ids: resolved));
    } catch (e, stackTrace) {
      appLogger.d('Watchlist external-id resolution failed for ${source.id.name}', error: e, stackTrace: stackTrace);
      onSourceFailed?.call(source);
    }
  }
  return candidates;
}

/// Watchlist mutations keyed by source+item so surfaces without a per-screen
/// guard (context menus, which outlive their tap) can't double-fire while
/// one is still in flight.
final Set<String> _watchlistMutationsInFlight = {};

/// Add or remove [candidate]'s item on its source's watchlist.
///
/// Returns false when the identical mutation is already in flight (nothing
/// ran). API failures propagate to the caller, which owns user feedback.
Future<bool> mutateWatchlistMembership(MediaKind kind, WatchlistCandidate candidate, {required bool add}) async {
  final key = '${candidate.source.id.name}/${kind.id}/${candidate.ids.canonicalKey ?? ''}';
  if (!_watchlistMutationsInFlight.add(key)) return false;
  try {
    if (add) {
      await candidate.source.addToWatchlist(kind, candidate.ids);
    } else {
      await candidate.source.removeFromWatchlist(kind, candidate.ids);
    }
    return true;
  } finally {
    _watchlistMutationsInFlight.remove(key);
  }
}
