import '../media/ids.dart';
import '../media/library_query.dart';
import '../media/media_backend.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../utils/media_server_http_client.dart';
import 'network_sections.dart';

/// Each source pages independently. Merge before laying out cards so duplicate
/// copies never change the number or position of slots as the user scrolls.
Future<List<MediaItem>> loadNetworkShows(
  MergedNetwork network,
  MediaServerClient Function(ServerId) clientFor,
  AbortController abort,
) async {
  final lists = await Future.wait(
    network.sources.map((source) async {
      final client = clientFor(source.serverId);
      return drainPages<MediaItem>(
        (offset, limit) =>
            client.fetchLibraryPagedContent(source.libraryId, query: source.shows(offset, limit), abort: abort),
        pageSize: 200,
        abort: abort,
      );
    }),
  );
  return sortedNetworkShows(lists.expand((list) => list));
}

const networkRowLimit = 20;

Future<List<MediaItem>> loadNetworkRow(
  MergedNetwork network,
  MediaServerClient Function(ServerId) clientFor,
  AbortController abort,
) async {
  final pages = await Future.wait(
    network.sources.map((source) {
      final client = clientFor(source.serverId);
      final sort = LibrarySort(field: client.backend == MediaBackend.plex ? 'audienceRating' : 'rating');
      return client.fetchLibraryPagedContent(
        source.libraryId,
        query: source.shows(0, networkRowLimit).copyWith(sort: sort),
        abort: abort,
      );
    }),
  );
  return _uniqueShows(pages.expand((page) => page.items)).take(networkRowLimit).toList();
}

Iterable<MediaItem> _uniqueShows(Iterable<MediaItem> items) sync* {
  final ids = <String>{};
  final guids = <String>{};
  final titles = <(String, int)>{};
  for (final item in items) {
    if (item.kind != MediaKind.show || !ids.add(item.globalKey)) continue;
    final guid = item.guid;
    if (guid != null && guid.isNotEmpty && !guids.add(guid)) continue;
    final name = item.title?.trim().toLowerCase();
    if (name != null && name.isNotEmpty && item.year != null && !titles.add((name, item.year!))) continue;
    yield item;
  }
}

List<MediaItem> sortedNetworkShows(Iterable<MediaItem> items) {
  final result = _uniqueShows(items).toList();
  String key(MediaItem item) => (item.titleSort ?? item.title ?? '').toLowerCase();
  return result..sort((a, b) => key(a).compareTo(key(b)));
}
