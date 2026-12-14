import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/tv_browse_rail.dart';

import '../test_helpers/media_items.dart';

void main() {
  group('TvBrowseRailLayout.compactCardWidth', () {
    test('fits exactly one more card across the same width', () {
      const usable = 900.0;
      const gap = 12.0;
      const card = 120.0;
      final visibleBefore = (usable + gap) / (card + gap);
      final compact = TvBrowseRailLayout.compactCardWidth(
        cardWidth: card,
        usableWidth: usable,
        itemGap: gap,
        extraVisibleCards: 1,
      );
      final visibleAfter = (usable + gap) / (compact + gap);
      expect(compact, lessThan(card));
      expect(visibleAfter, closeTo(visibleBefore + 1, 1e-9));
    });

    test('is a no-op when compact rows are off', () {
      expect(
        TvBrowseRailLayout.compactCardWidth(cardWidth: 120, usableWidth: 900, itemGap: 12, extraVisibleCards: 0),
        120,
      );
      expect(TvBrowseRailLayout.extraVisibleCardsFor(compactRows: false), 0);
      expect(TvBrowseRailLayout.extraVisibleCardsFor(compactRows: true), 1);
    });

    test('never grows a card or collapses it below one pixel', () {
      final tiny = TvBrowseRailLayout.compactCardWidth(cardWidth: 2, usableWidth: 3, itemGap: 40, extraVisibleCards: 1);
      expect(tiny, inInclusiveRange(1.0, 2.0));
    });
  });

  group('compact metrics', () {
    final movies = [
      for (var i = 0; i < 12; i++)
        testMediaItem(id: 'movie_$i', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Movie $i'),
    ];
    final hub = MediaHub(id: 'recent', title: 'Recently Added', type: 'movie', items: movies, size: 12);

    TvBrowseRailLayoutMetrics metricsFor(MediaHub hub, {required int extra}) => TvBrowseRailLayout.metricsForHub(
      hub: hub,
      availableWidth: 900,
      density: 3,
      episodePosterMode: EpisodePosterMode.seriesPoster,
      scale: 1,
      tallPosterScale: TvBrowseRailLayout.compactTallPosterScale,
      extraVisibleCards: extra,
    );

    test('compact rows shrink cards (and the row) on TV rails', () {
      final normal = metricsFor(hub, extra: 0);
      final compact = metricsFor(hub, extra: 1);
      expect(compact.cardWidth, lessThan(normal.cardWidth));
      expect(compact.height, lessThan(normal.height));
    });

    test('a row whose items run past the edge is flagged for a View All tile', () {
      final metrics = metricsFor(hub, extra: 1);
      expect(TvBrowseRailLayout.itemsOverflowViewport(hub: hub, metrics: metrics, viewportWidth: 900), isTrue);

      final short = MediaHub(id: 'short', title: 'Short', type: 'movie', items: movies.take(2).toList(), size: 2);
      final shortMetrics = metricsFor(short, extra: 1);
      expect(TvBrowseRailLayout.itemsOverflowViewport(hub: short, metrics: shortMetrics, viewportWidth: 900), isFalse);

      const empty = MediaHub(id: 'empty', title: 'Empty', type: 'movie', items: [], size: 0);
      expect(TvBrowseRailLayout.itemsOverflowViewport(hub: empty, metrics: shortMetrics, viewportWidth: 900), isFalse);
    });

    test('estimateHeight follows the compact metrics', () {
      final normal = TvBrowseRailLayout.estimateHeight(
        size: const Size(960, 540),
        hubs: [hub],
        density: 3,
        episodePosterMode: EpisodePosterMode.seriesPoster,
      );
      final compact = TvBrowseRailLayout.estimateHeight(
        size: const Size(960, 540),
        hubs: [hub],
        density: 3,
        episodePosterMode: EpisodePosterMode.seriesPoster,
        extraVisibleCards: 1,
      );
      expect(compact, lessThan(normal));
    });
  });
}
