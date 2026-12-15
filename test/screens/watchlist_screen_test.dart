import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/models/catalog/catalog_metadata.dart';
import 'package:plezy/screens/watchlist_screen.dart';

void main() {
  final now = DateTime(2026, 12, 14);

  CatalogItem item(String title, MediaKind kind, {DateTime? release, DateTime? nextAir}) => CatalogItem(
    source: CatalogSourceId.plex,
    kind: kind,
    title: title,
    ids: CatalogItemIds(plex: title),
    releaseDate: release,
    nextEpisode: nextAir == null ? null : CatalogNextEpisode(airsAt: nextAir),
  );

  test('groups watchlist into recently added, released and coming soon shelves', () {
    final items = [
      item('Future Film', MediaKind.movie, release: DateTime(2027, 3, 1)),
      item('New Film', MediaKind.movie, release: DateTime(2026, 11, 1)),
      item('Airing Show', MediaKind.show, release: DateTime(2020), nextAir: DateTime(2026, 12, 20)),
      item('Old Film', MediaKind.movie, release: DateTime(2001)),
      item('Recent Film', MediaKind.movie, release: DateTime(2026, 12, 1)),
      item('Soon Film', MediaKind.movie, release: DateTime(2026, 12, 25)),
    ].map((i) => i.toMediaItem()).toList();

    final grouped = groupWatchlist(items, now: now);
    List<String?> titles(WatchlistShelf s) => grouped[s]!.map((i) => i.title).toList();

    // Recently added keeps the watchlist's own (newest-first) order.
    expect(titles(WatchlistShelf.recentMovies), ['Future Film', 'New Film', 'Old Film', 'Recent Film', 'Soon Film']);
    expect(titles(WatchlistShelf.recentShows), ['Airing Show']);
    expect(titles(WatchlistShelf.recentlyReleased), ['Recent Film', 'New Film']);
    expect(titles(WatchlistShelf.comingSoon), ['Airing Show', 'Soon Film', 'Future Film']);
  });

  test('sorts a watchlist grid; missing keys go last', () {
    final items = [
      item('b film', MediaKind.movie, release: DateTime(2020)),
      item('A film', MediaKind.movie),
      item('C film', MediaKind.movie, release: DateTime(2024)),
    ].map((i) => i.toMediaItem()).toList();
    List<String?> sorted(WatchlistSort s, bool desc) =>
        sortWatchlist(items, s, descending: desc).map((i) => i.title).toList();

    expect(sorted(WatchlistSort.dateAdded, true), ['b film', 'A film', 'C film']);
    expect(sorted(WatchlistSort.dateAdded, false), ['C film', 'A film', 'b film']);
    expect(sorted(WatchlistSort.title, false), ['A film', 'b film', 'C film']);
    expect(sorted(WatchlistSort.releaseDate, true), ['C film', 'b film', 'A film']);
    expect(sorted(WatchlistSort.releaseDate, false), ['b film', 'C film', 'A film']);
  });

  test('only a title the source agreed on and then dropped counts as removed', () {
    final items = [
      item('Kept', MediaKind.movie),
      item('Removed', MediaKind.movie),
      item('Never in snapshot', MediaKind.show),
      item('Unknown', MediaKind.show),
    ].map((i) => i.toMediaItem()).toList();
    final onList = <String, bool?>{'Kept': true, 'Removed': true, 'Never in snapshot': false, 'Unknown': null};
    bool? lookup(CatalogItem item) => onList[item.title];
    final known = <String, bool?>{};

    // First pass only records what the source says.
    expect(takeRemovedWatchlistIds(items, known, lookup), isEmpty);

    onList['Removed'] = false;
    onList['Unknown'] = false;
    final removed = takeRemovedWatchlistIds(items, known, lookup);
    expect(removed, {items[1].id});

    // Reported once: the next change does not report it again.
    expect(takeRemovedWatchlistIds(items, known, lookup), isEmpty);
  });
}
