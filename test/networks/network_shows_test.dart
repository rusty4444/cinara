import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_network.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/networks/network_sections.dart';
import 'package:plezy/networks/network_shows.dart';
import 'package:plezy/utils/media_server_http_client.dart';

class _Client extends Fake implements MediaServerClient {
  @override
  MediaBackend get backend => MediaBackend.plex;
  final queries = <(String, int)>[];
  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) async {
    queries.add((libraryId, query.offset));
    final total = libraryId == 'a' ? 201 : 1;
    final items = [
      for (var i = query.offset; i < query.offset + query.limit && i < total; i++)
        MediaItem.plex(
          id: '$libraryId$i',
          serverId: libraryId,
          kind: MediaKind.show,
          guid: 'plex://show/$i',
          title: i == 200 ? 'The Academy' : 'Drama $i',
          titleSort: i == 200 ? 'Academy' : null,
        ),
    ];
    return LibraryPage(items: items, totalCount: total, offset: query.offset);
  }
}

void main() {
  MediaItem title(int id, MediaKind kind, double? score, {String server = 'a'}) => MediaItem.plex(
    id: '$id',
    kind: kind,
    serverId: server,
    title: 'Title $id',
    year: 2025,
    rating: 10,
    raw: {'audienceRating': score},
  );

  test('rank by audience, keep the better duplicate and never merge kinds', () {
    final row = selectNetworkRow([
      title(1, MediaKind.movie, null),
      title(2, MediaKind.show, 4),
      title(2, MediaKind.movie, 7),
      title(2, MediaKind.show, 9, server: 'b'),
    ]);
    expect(row.items.map((i) => (i.kind, i.id, i.serverId)), [
      (MediaKind.show, '2', 'b'),
      (MediaKind.movie, '2', 'a'),
      (MediaKind.movie, '1', 'a'),
    ]);
    expect(row.more, isFalse);
  });

  for (final kind in [MediaKind.show, MediaKind.movie]) {
    test('reserve six places against dominant $kind, or fewer when scarce', () {
      final other = kind == MediaKind.show ? MediaKind.movie : MediaKind.show;
      for (final count in [0, 3, 9]) {
        final row = selectNetworkRow([
          for (var i = 0; i < 23; i++) title(i, kind, 9),
          for (var i = 0; i < count; i++) title(i, other, 1),
        ]);
        expect(row.items, hasLength(20));
        expect(row.more, isTrue);
        expect(row.items.where((i) => i.kind == other), hasLength(count.clamp(0, 6)));
        expect(row.items.first.kind, kind);
      }
    });
  }

  test('row keeps source order, removes duplicate GUIDs and stops at 20', () async {
    final client = _Client();
    final network = MergedNetwork('Example', null, [
      for (final id in ['b', 'a']) LibraryNetwork(serverId: ServerId(id), libraryId: id, key: '1', title: 'Example'),
    ]);
    final shows = await loadNetworkRow(network, (_) => client, AbortController());
    expect(client.queries, [('b', 0), ('a', 0)]);
    expect(shows.items.map((s) => s.id), ['b0', for (var i = 1; i < 20; i++) 'a$i']);
    expect(shows.more, isTrue);
  });

  test('pages every source, merges matching GUIDs, then orders by sort title', () async {
    final client = _Client();
    final network = MergedNetwork('Example', null, [
      for (final id in ['a', 'b']) LibraryNetwork(serverId: ServerId(id), libraryId: id, key: '1', title: 'Example'),
    ]);
    final shows = await loadNetworkShows(network, (_) => client, AbortController());
    expect(client.queries, [('a', 0), ('b', 0), ('a', 200)]);
    expect(shows, hasLength(201));
    expect(shows.first.title, 'The Academy');
  });

  test('merges the same show across servers but preserves remakes', () {
    final shows = sortedNetworkShows([
      for (final (i, year) in [2005, 2005, 2020].indexed)
        MediaItem.plex(id: '1', kind: MediaKind.show, serverId: 's$i', title: 'Example', year: year),
    ]);
    expect(shows.map((s) => s.year), unorderedEquals([2005, 2020]));
  });
}
