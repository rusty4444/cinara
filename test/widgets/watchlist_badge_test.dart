import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:plezy/widgets/fitted_metadata_line.dart';
import 'package:plezy/widgets/watchlist_badge.dart';

void main() {
  test('extracts the Discover key from Plex movie and show guids only', () {
    expect(plexDiscoverKeyFromGuid('plex://movie/5d77682e6f4521001ea9abd0'), '5d77682e6f4521001ea9abd0');
    expect(plexDiscoverKeyFromGuid('plex://show/5d9c086c46115600200aa2fe'), '5d9c086c46115600200aa2fe');
    expect(plexDiscoverKeyFromGuid('plex://episode/5d9c086c46115600200aa2fe'), isNull);
    expect(plexDiscoverKeyFromGuid('com.plexapp.agents.imdb://tt0111161?lang=en'), isNull);
    expect(plexDiscoverKeyFromGuid(null), isNull);
  });

  testWidgets('a badge part sits after the year without a bullet', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FittedMetadataLine(
            textStyle: TextStyle(fontSize: 16),
            parts: [
              MetadataLineText('Movie', dropPriority: 3),
              MetadataLineText('2004', dropPriority: 0),
              MetadataLineBadge(kWatchlistBadgeIcon, kWatchlistBadgeColor, dropPriority: 0),
            ],
          ),
        ),
      ),
    );
    expect(find.text('2004'), findsOneWidget);
    // One bullet (between Movie and 2004), none before the badge.
    expect(find.text(FittedMetadataLine.separator), findsOneWidget);
    final badge = find.byWidgetPredicate((w) => w is AppIcon && w.color == kWatchlistBadgeColor);
    expect(badge, findsOneWidget);
  });
}
