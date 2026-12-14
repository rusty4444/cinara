import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/screens/livetv/guide_category_colours.dart';

import '../test_helpers/theme.dart';

void main() {
  group('classifyLiveTvProgram (#3290)', () {
    test('maps genre tags conservatively', () {
      expect(classifyLiveTvProgram(genres: ['Sports event']), LiveTvProgramCategory.sports);
      expect(classifyLiveTvProgram(genres: ['Rugby league']), LiveTvProgramCategory.sports);
      expect(classifyLiveTvProgram(genres: ['News']), LiveTvProgramCategory.news);
      expect(classifyLiveTvProgram(genres: ['Newsmagazine']), LiveTvProgramCategory.news);
      expect(classifyLiveTvProgram(genres: ["Children's"]), LiveTvProgramCategory.kids);
      expect(classifyLiveTvProgram(type: 'movie', genres: ['Drama']), LiveTvProgramCategory.movie);
    });

    test('leaves ambiguous genres untinted', () {
      expect(
        classifyLiveTvProgram(type: 'episode', genres: ['Family', 'Animation', 'Drama']),
        LiveTvProgramCategory.other,
      );
      expect(classifyLiveTvProgram(), LiveTvProgramCategory.other);
    });

    test('kids and sport outrank movie, as in Jellyfin', () {
      expect(classifyLiveTvProgram(type: 'movie', genres: ['Children']), LiveTvProgramCategory.kids);
      expect(classifyLiveTvProgram(type: 'movie', genres: ['Sports']), LiveTvProgramCategory.sports);
    });

    test('backend flags use the Kids > Sports > News > Movie order', () {
      expect(categoryFromFlags(isMovie: true, isKids: true), LiveTvProgramCategory.kids);
      expect(categoryFromFlags(isNews: true, isSports: true), LiveTvProgramCategory.sports);
      expect(categoryFromFlags(isMovie: true, isNews: true), LiveTvProgramCategory.news);
      expect(categoryFromFlags(isMovie: true), LiveTvProgramCategory.movie);
      expect(categoryFromFlags(), isNull);
    });
  });

  group('LiveTvProgram category', () {
    test('reads Plex genre tags from the grid JSON', () {
      final program = LiveTvProgram.fromJson({
        'title': 'Grand Final',
        'type': 'episode',
        'Genre': [
          {'tag': 'Sports event'},
          {'tag': 'Rugby league'},
        ],
      });

      expect(program.genres, ['Sports event', 'Rugby league']);
      expect(program.category, LiveTvProgramCategory.sports);
    });

    test('a flagged category wins and survives copyWith', () {
      final program = LiveTvProgram(
        title: 'Cartoons',
        type: 'episode',
        genres: const ['News'],
        flaggedCategory: LiveTvProgramCategory.kids,
      );

      expect(program.category, LiveTvProgramCategory.kids);
      expect(program.copyWith(serverName: 'Server').category, LiveTvProgramCategory.kids);
    });
  });

  group('guide colours', () {
    test('other programmes keep their fill; categories are tinted, past ones fainter', () {
      const base = Color(0xFF202020);
      expect(tintGuideCell(base, LiveTvProgramCategory.other, isPast: false), base);
      final live = tintGuideCell(base, LiveTvProgramCategory.sports, isPast: false);
      final past = tintGuideCell(base, LiveTvProgramCategory.sports, isPast: true);
      expect(live, isNot(base));
      expect(past, isNot(base));
      expect(past, isNot(live));
    });

    testWidgets('the legend lists the four categories and takes no focus', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: const Scaffold(body: GuideCategoryLegend()),
        ),
      );

      expect(find.text('Movie'), findsOneWidget);
      expect(find.text('Sport'), findsOneWidget);
      expect(find.text('News'), findsOneWidget);
      expect(find.text('Kids'), findsOneWidget);
      expect(find.byType(ExcludeFocus), findsWidgets);
    });
  });
}
