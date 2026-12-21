import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_review.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:plezy/widgets/review_strip.dart';
import 'package:plezy/widgets/tv_browse_rail.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

const _reviews = [
  MediaReview(
    reviewer: 'Peter Debruge',
    source: 'Variety',
    text: 'A gorgeous, generous film that earns every one of its tears.',
    verdict: ReviewVerdict.fresh,
  ),
  MediaReview(reviewer: 'Some Critic', source: 'The Paper', text: 'Long and dull.', verdict: ReviewVerdict.rotten),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MediaReview.listFromPlex', () {
    test('reads Plex Review elements with the Rotten Tomatoes verdict', () {
      final reviews = MediaReview.listFromPlex({
        'ratingKey': '1',
        'Review': [
          {
            'id': 1,
            'filter': 'art=1',
            'tag': 'Peter Debruge',
            'source': 'Variety',
            'text': '  A gorgeous,\n generous film.  ',
            'image': 'rottentomatoes://image.review.fresh',
            'link': 'https://variety.com/review',
          },
          {
            'tag': 'Some Critic',
            'source': 'The Paper',
            'text': 'Dull.',
            'image': 'rottentomatoes://image.review.rotten',
          },
          {'tag': 'No Verdict', 'text': 'Fine.'},
        ],
      });

      expect(reviews, hasLength(3));
      expect(reviews[0].reviewer, 'Peter Debruge');
      expect(reviews[0].source, 'Variety');
      expect(reviews[0].text, 'A gorgeous, generous film.');
      expect(reviews[0].link, 'https://variety.com/review');
      expect(reviews[0].verdict, ReviewVerdict.fresh);
      expect(reviews[1].verdict, ReviewVerdict.rotten);
      expect(reviews[2].verdict, ReviewVerdict.unknown);
      expect(reviews[2].source, isNull);
    });

    test('drops entries with no quote and falls back to the publication for the name', () {
      final reviews = MediaReview.listFromPlex({
        'Review': [
          {'tag': 'Empty', 'text': '   '},
          {'source': 'Empire', 'text': 'Great.'},
          'not a map',
          {'text': 'Nobody wrote this.'},
        ],
      });

      expect(reviews, hasLength(1));
      expect(reviews.single.reviewer, 'Empire');
      expect(reviews.single.source, isNull);
    });

    test('no Review element gives an empty list', () {
      expect(MediaReview.listFromPlex({'ratingKey': '1'}), isEmpty);
      expect(MediaReview.listFromPlex(null), isEmpty);
    });
  });

  group('ReviewStrip', () {
    setUp(() async {
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      await SettingsService.getInstance();
      TvDetectionService.debugSetAppleTVOverride(true);
    });

    tearDown(() => TvDetectionService.debugSetAppleTVOverride(null));

    Future<GlobalKey<ReviewStripState>> pumpStrip(WidgetTester tester, {VoidCallback? up, VoidCallback? down}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final key = GlobalKey<ReviewStripState>();
      await tester.pumpWidget(
        MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Scaffold(
            body: ReviewStrip(key: key, reviews: _reviews, onNavigateUp: up, onNavigateDown: down),
          ),
        ),
      );
      return key;
    }

    testWidgets('shows critic, publication, quote and verdict', (tester) async {
      await pumpStrip(tester);
      expect(find.text('Peter Debruge'), findsOneWidget);
      expect(find.text('Variety'), findsOneWidget);
      expect(find.textContaining('gorgeous, generous'), findsOneWidget);
      expect(find.byKey(const ValueKey('review-verdict-fresh')), findsOneWidget);
      expect(find.byKey(const ValueKey('review-verdict-rotten')), findsOneWidget);
    });

    testWidgets('renders Plex user review with stars, avatar initial, date, and name alongside critic verdict', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final mixed = [
        MediaReview(
          reviewer: 'Jordan Taylor',
          text: 'An absolute triumph from start to finish.',
          kind: MediaReviewKind.plexUser,
          starRating: 4.5,
          date: DateTime(2025, 4, 7),
        ),
        _reviews.first,
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Scaffold(body: ReviewStrip(reviews: mixed)),
        ),
      );

      final userCard = find.byKey(const ValueKey('review-card-0'));
      final criticCard = find.byKey(const ValueKey('review-card-1'));

      // Plex user card: name, avatar fallback initial, 5 stars (4 full + 1 half), date, message; no RT verdict.
      expect(find.descendant(of: userCard, matching: find.text('Jordan Taylor')), findsOneWidget);
      expect(find.descendant(of: userCard, matching: find.byKey(const ValueKey('review-user-avatar'))), findsOneWidget);
      expect(find.descendant(of: userCard, matching: find.text('J')), findsOneWidget);
      expect(find.descendant(of: userCard, matching: find.byKey(const ValueKey('review-star-rating'))), findsOneWidget);
      expect(find.descendant(of: userCard, matching: find.textContaining('2025')), findsOneWidget);
      expect(find.descendant(of: userCard, matching: find.textContaining('absolute triumph')), findsOneWidget);
      expect(find.descendant(of: userCard, matching: find.byType(ReviewVerdictIcon)), findsNothing);

      final starIcons = tester
          .widgetList<AppIcon>(find.descendant(of: userCard, matching: find.byType(AppIcon)))
          .toList();
      expect(starIcons, hasLength(5));
      expect(starIcons.where((icon) => icon.icon == Symbols.star_rounded && icon.fill == 1), hasLength(4));
      expect(starIcons.where((icon) => icon.icon == Symbols.star_half_rounded && icon.fill == 1), hasLength(1));

      // Critic card: verdict icon + critic name + publication; no star rating.
      expect(find.descendant(of: criticCard, matching: find.byKey(const ValueKey('review-verdict-fresh'))), findsOneWidget);
      expect(find.descendant(of: criticCard, matching: find.text('Peter Debruge')), findsOneWidget);
      expect(find.descendant(of: criticCard, matching: find.byKey(const ValueKey('review-star-rating'))), findsNothing);

      // Tapping the Plex user card opens the full review dialog with stars and avatar.
      await tester.tap(userCard);
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('Jordan Taylor')), findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.byKey(const ValueKey('review-star-rating'))), findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.byKey(const ValueKey('review-user-avatar'))), findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('An absolute triumph from start to finish.')), findsOneWidget);
    });

    testWidgets('owns left and right, hands up and down to the page, select opens the review', (tester) async {
      var up = 0;
      var down = 0;
      final key = await pumpStrip(tester, up: () => up++, down: () => down++);

      key.currentState!.requestFocus();
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'review_row');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // already at the end
      await tester.pump();
      expect(key.currentState!.focusedIndex, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      expect(up, 1);
      expect(down, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Long and dull.')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.select); // Close is focused
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('TV review rail', () {
    test('a review row is laid out wide whatever its placeholder items are', () {
      final items = [testMediaItem(id: 'r0', backend: MediaBackend.plex, kind: MediaKind.unknown, title: 'Critic')];
      final hub = MediaHub(
        id: 'detail_reviews',
        title: 'Reviews',
        type: TvBrowseRailLayout.reviewHubType,
        items: items,
        size: 1,
      );
      final metrics = TvBrowseRailLayout.metricsForHub(
        hub: hub,
        availableWidth: 1040,
        density: LibraryDensity.defaultValue,
        episodePosterMode: EpisodePosterMode.seriesPoster,
        scale: 0.85,
      );
      expect(metrics.useWideLayout, isTrue);
      expect(metrics.isPersonHub, isFalse);
      expect(metrics.isMixedHub, isFalse);
      expect(metrics.posterHeight, closeTo(metrics.posterWidth * 9 / 16, 0.01));
    });
  });
}
