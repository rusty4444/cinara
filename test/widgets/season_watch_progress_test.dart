import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/widgets/focusable_tab_chip.dart';
import 'package:plezy/widgets/season_watch_progress.dart';

import '../test_helpers/media_items.dart';

void main() {
  setUpAll(() => LocaleSettings.setLocaleSync(AppLocale.en));

  group('SeasonWatchProgress.of', () {
    test('uses the season leaf counts', () {
      final season = testMediaItem(
        id: 's1',
        backend: MediaBackend.plex,
        kind: MediaKind.season,
        leafCount: 10,
        viewedLeafCount: 3,
      );
      final progress = SeasonWatchProgress.of(season)!;
      expect(progress.watched, 3);
      expect(progress.total, 10);
      expect(progress.fraction, closeTo(0.3, 1e-9));
      expect(progress.isComplete, isFalse);
      expect(progress.semanticLabel, '3 of 10 watched');
    });

    test('a season marked watched reads complete', () {
      final season = testMediaItem(
        id: 's1',
        backend: MediaBackend.plex,
        kind: MediaKind.season,
        leafCount: 8,
        viewedLeafCount: 2,
      ).withWatchedFlag(true);
      expect(SeasonWatchProgress.of(season)!.isComplete, isTrue);
    });

    test('unknown totals give no progress', () {
      final season = testMediaItem(id: 's1', backend: MediaBackend.plex, kind: MediaKind.season);
      expect(SeasonWatchProgress.of(season), isNull);
    });

    test('a fully loaded episode list counts its watched episodes', () {
      final season = testMediaItem(
        id: 's1',
        backend: MediaBackend.plex,
        kind: MediaKind.season,
        leafCount: 3,
        viewedLeafCount: 0,
      );
      final episodes = [
        for (var i = 0; i < 3; i++)
          testMediaItem(id: 'e$i', backend: MediaBackend.plex, kind: MediaKind.episode, viewCount: i == 0 ? 0 : 1),
      ];
      expect(SeasonWatchProgress.of(season, loadedEpisodes: episodes)!.watched, 2);
    });

    test('a partial episode page falls back to the season counts', () {
      final season = testMediaItem(
        id: 's1',
        backend: MediaBackend.plex,
        kind: MediaKind.season,
        leafCount: 30,
        viewedLeafCount: 5,
      );
      final episodes = [testMediaItem(id: 'e0', backend: MediaBackend.plex, kind: MediaKind.episode, viewCount: 1)];
      expect(SeasonWatchProgress.of(season, loadedEpisodes: episodes)!.watched, 5);
    });
  });

  testWidgets('tab chip draws the progress bar and announces it', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: FocusableTabChip(
              label: 'Season 1',
              isSelected: false,
              onSelect: () {},
              progress: const SeasonWatchProgress(watched: 4, total: 8),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('season_progress_bar')), findsOneWidget);
    final indicator = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
    expect(indicator.value, 0.5);
    expect(find.bySemanticsLabel(RegExp('Season 1, 4 of 8 watched')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('tab chip without progress has no bar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FocusableTabChip(label: 'Season 2', isSelected: true, onSelect: () {}),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('season_progress_bar')), findsNothing);
  });

  testWidgets('summary shows the watched/total count', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SeasonProgressSummary(progress: SeasonWatchProgress(watched: 3, total: 10), color: Colors.white),
        ),
      ),
    );
    expect(find.text('3/10'), findsOneWidget);
  });
}
