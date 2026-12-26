import 'package:collection/collection.dart';

import '../media/ids.dart';
import '../media/library_network.dart';
import '../media/library_query.dart';
import '../media/media_backend.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../utils/app_logger.dart';
import '../utils/media_server_http_client.dart';
import 'network_brand.dart';
import 'network_sections.dart';

const networkRowLimit = 20;
typedef NetworkRow = ({List<MediaItem> items, bool more});

/// Owned by one library session. Concurrent rows share the lookup, not the
/// row's cancellation token. A failed lookup can be retried.
class NetworkMovieLibrary {
  NetworkMovieLibrary(this.client, this.id);
  final MediaServerClient client;
  final String id;
  Future<List<LibraryNetwork>>? _studios;

  Future<List<LibraryNetwork>> _lookup() async {
    try {
      return await client.fetchLibraryNetworks(id, movieStudios: true);
    } catch (_) {
      _studios = null;
      rethrow;
    }
  }

  Future<List<LibraryQuery>> queries(Set<String> names) async {
    final studios = await (_studios ??= _lookup());
    final values = {
      for (final studio in studios)
        if (names.contains(normaliseNetworkName(studio.title))) studio.key,
    };
    if (values.isEmpty) return [];
    final plex = client.backend == MediaBackend.plex;
    LibraryQuery query(List<String> keys) => LibraryQuery(
      kind: MediaKind.movie,
      filters: [LibraryFilter(field: plex ? 'studio' : 'network', values: keys)],
    );
    // Plex joins values before URL encoding. Do not mix a literal comma
    // with OR separators in the same parameter.
    if (plex && values.any((value) => value.contains(','))) {
      return [
        for (final value in values) query([value]),
      ];
    }
    return [query(values.toList())];
  }
}

Future<List<MediaItem>> loadNetworkShows(
  MergedNetwork network,
  MediaServerClient Function(ServerId) clientFor,
  AbortController abort, {
  Iterable<NetworkMovieLibrary> movies = const [],
}) async {
  final result = await _load(network, clientFor, abort, movies, row: false);
  return sortedNetworkShows(result.items);
}

Future<NetworkRow> loadNetworkRow(
  MergedNetwork network,
  MediaServerClient Function(ServerId) clientFor,
  AbortController abort, {
  Iterable<NetworkMovieLibrary> movies = const [],
}) async {
  final result = await _load(network, clientFor, abort, movies, row: true);
  return selectNetworkRow(result.items, more: result.more);
}

Future<NetworkRow> _load(
  MergedNetwork network,
  MediaServerClient Function(ServerId) clientFor,
  AbortController abort,
  Iterable<NetworkMovieLibrary> movies, {
  required bool row,
}) async {
  var more = false;
  Future<List<MediaItem>> fetch(MediaServerClient client, String id, LibraryQuery query) async {
    abort.throwIfAborted();
    if (!row) {
      return drainPages<MediaItem>(
        (offset, limit) => client.fetchLibraryPagedContent(
          id,
          query: query.copyWith(offset: offset, limit: limit),
          abort: abort,
        ),
        pageSize: 200,
        abort: abort,
      );
    }
    final sort = LibrarySort(field: client.backend == MediaBackend.plex ? 'audienceRating' : 'rating');
    final page = await client.fetchLibraryPagedContent(
      id,
      query: query.copyWith(sort: sort, limit: networkRowLimit),
      abort: abort,
    );
    if (page.totalCount > page.items.length) more = true;
    return page.items;
  }

  Object? failure;
  Future<List<MediaItem>?> attempt(String kind, Future<List<MediaItem>> Function() load) async {
    try {
      return await load();
    } catch (error, stack) {
      abort.throwIfAborted();
      failure ??= error;
      appLogger.w('Networks ${network.name}: could not load $kind', error: error, stackTrace: stack);
      return null;
    }
  }

  final names = network.brand?.movieStudios.map(normaliseNetworkName).toSet() ?? <String>{};
  final lists = await Future.wait([
    for (final source in network.sources)
      attempt('shows', () => fetch(clientFor(source.serverId), source.libraryId, source.shows(0, networkRowLimit))),
    if (names.isNotEmpty)
      for (final library in movies)
        attempt('movies', () async {
          final queries = await library.queries(names);
          final batches = await Future.wait(queries.map((query) => fetch(library.client, library.id, query)));
          return batches.expand((batch) => batch).toList();
        }),
  ]);
  abort.throwIfAborted();
  if (failure != null && lists.nonNulls.isEmpty) throw failure!;
  return (items: lists.nonNulls.expand((list) => list).toList(), more: more);
}

Iterable<MediaItem> _uniqueTitles(Iterable<MediaItem> items) sync* {
  final ids = <(MediaKind, String)>{};
  final guids = <(MediaKind, String)>{};
  final titles = <(MediaKind, String, int)>{};
  for (final item in items) {
    final kind = item.kind;
    if (kind != MediaKind.show && kind != MediaKind.movie) continue;
    if (!ids.add((kind, item.globalKey))) continue;
    final guid = item.guid;
    if (guid != null && guid.isNotEmpty && !guids.add((kind, guid))) continue;
    final name = item.title?.trim().toLowerCase();
    if (name != null && name.isNotEmpty && item.year != null && !titles.add((kind, name, item.year!))) continue;
    yield item;
  }
}

double _score(MediaItem item) {
  if (item.backend != MediaBackend.plex) return item.rating ?? -1;
  // Plex's headline rating is a critic score. Listing DTOs retain the
  // audience field separately, even when its badge is IMDb or TMDB.
  return (item.raw?['audienceRating'] as num?)?.toDouble() ?? -1;
}

NetworkRow selectNetworkRow(Iterable<MediaItem> items, {bool more = false}) {
  final ranked = items.toList();
  mergeSort(ranked, compare: (a, b) => _score(b).compareTo(_score(a)));
  final unique = _uniqueTitles(ranked).toList();
  final shows = unique.where((item) => item.kind == MediaKind.show).length;
  final movies = unique.length - shows;
  // Leave up to six places for the other kind, then fill in rating order.
  var showSlots = networkRowLimit - movies.clamp(0, 6);
  var movieSlots = networkRowLimit - shows.clamp(0, 6);
  final selected = unique
      .where((item) => item.kind == MediaKind.show ? showSlots-- > 0 : movieSlots-- > 0)
      .take(networkRowLimit)
      .toList();
  return (items: selected, more: more || unique.length > selected.length);
}

List<MediaItem> sortedNetworkShows(Iterable<MediaItem> items) {
  final result = _uniqueTitles(items).toList();
  String key(MediaItem item) => (item.titleSort ?? item.title ?? '').toLowerCase();
  return result..sort((a, b) => key(a).compareTo(key(b)));
}
