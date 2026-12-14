import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_sort.dart';
import 'package:plezy/utils/merged_recent_hubs.dart';
import 'package:plezy/widgets/sort_control.dart';

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));

  const title = MediaSort(key: 'titleSort', descKey: 'titleSort:desc', title: 'Title', defaultDirection: 'asc');
  const added = MediaSort(key: 'addedAt', descKey: 'addedAt:desc', title: 'Date Added', defaultDirection: 'desc');

  group('normaliseSortResult', () {
    test('drops a pick that changes nothing', () {
      expect(normaliseSortResult((sort: title, descending: false, cleared: false), title, false), isNull);
      expect(normaliseSortResult((sort: null, descending: false, cleared: false), title, false), isNull);
    });

    test('passes a new field, a flipped direction and a clear through', () {
      expect(normaliseSortResult((sort: added, descending: true, cleared: false), title, false)?.sort, added);
      expect(normaliseSortResult((sort: title, descending: true, cleared: false), title, false)?.descending, isTrue);
      expect(normaliseSortResult((sort: null, descending: false, cleared: true), title, false)?.cleared, isTrue);
    });
  });

  test('label is the active sort, or Sort', () {
    expect(sortControlLabel(added), 'Date Added');
    expect(sortControlLabel(null), t.libraries.sort);
  });

  group('Recently Added View All', () {
    MediaHub hub({required String id, String? identifier}) =>
        MediaHub(id: id, identifier: identifier, title: 'Row', type: 'movie', items: const []);

    test('recognises Plex, merged and Jellyfin Recently Added rows', () {
      expect(
        isRecentlyAddedHub(hub(id: '/hubs/home/recentlyAdded?type=1', identifier: 'movie.recentlyAdded.1')),
        isTrue,
      );
      expect(isRecentlyAddedHub(hub(id: '/hubs/sections/1/recentlyadded', identifier: 'movie.recentlyadded')), isTrue);
      expect(isRecentlyAddedHub(hub(id: mergedRecentlyAddedHubId)), isTrue);
      expect(isRecentlyAddedHub(hub(id: 'home.recent', identifier: 'home.recent')), isTrue);
      expect(isRecentlyAddedHub(hub(id: 'library.7.recent', identifier: 'library.7.recent')), isTrue);
      expect(isRecentlyAddedHub(hub(id: 'continue_watching', identifier: 'home.continue')), isFalse);
      expect(isRecentlyAddedHub(hub(id: 'x', identifier: 'library.7.recentlyplayed')), isFalse);
    });

    test('opens newest first by Date Added when the setting is on', () {
      final recent = hub(id: '/hubs/home/recentlyAdded?type=1', identifier: 'movie.recentlyAdded.1');
      final initial = initialViewAllSort(hub: recent, sortOptions: const [title, added], newestFirst: true);
      expect(initial?.sort, added);
      expect(initial?.descending, isTrue);
    });

    test('keeps server order when the setting is off, the row is not Recently Added, or no Date Added sort', () {
      final recent = hub(id: '/hubs/home/recentlyAdded?type=1', identifier: 'movie.recentlyAdded.1');
      expect(initialViewAllSort(hub: recent, sortOptions: const [title, added], newestFirst: false), isNull);
      expect(
        initialViewAllSort(
          hub: hub(id: 'continue_watching', identifier: 'home.continue'),
          sortOptions: const [title, added],
          newestFirst: true,
        ),
        isNull,
      );
      expect(initialViewAllSort(hub: recent, sortOptions: const [title], newestFirst: true), isNull);
    });
  });

  testWidgets('SortControlChip shows the label and reports taps', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SortControlChip(label: 'Date Added', focused: false, onPressed: () => taps++),
        ),
      ),
    );
    expect(find.text('Date Added'), findsOneWidget);
    await tester.tap(find.text('Date Added'));
    expect(taps, 1);
  });
}
