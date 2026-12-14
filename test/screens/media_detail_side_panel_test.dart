import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/screens/media_detail_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/media_details_sheet.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/profile_navigation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    TvDetectionService.debugSetAppleTVOverride(true);
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  tearDown(() => TvDetectionService.debugSetAppleTVOverride(null));

  testWidgets('TV detail overview opens as a right side panel and Back returns focus', (tester) async {
    await SettingsService.getInstance();
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final summary = List.filled(40, 'A long synopsis sentence for the side panel.').join(' ');
    final movie = MediaItem.plex(
      id: 'movie_side_panel',
      kind: MediaKind.movie,
      title: 'Long Overview',
      summary: summary,
      year: 2026,
    );

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: withProfileNavigationScope(child: MediaDetailScreen(metadata: movie)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_detail_info');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    final panel = find.byType(MediaDetailsSheet);
    expect(panel, findsOneWidget);
    final rect = tester.getRect(panel);
    expect(rect.right, closeTo(1920, 0.5), reason: 'anchored to the right edge');
    expect(rect.left, greaterThan(1920 / 2), reason: 'a column, not a full-width sheet');
    expect(rect.height, closeTo(1080, 0.5), reason: 'full height');
    expect(find.descendant(of: panel, matching: find.text(summary)), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pumpAndSettle();
    expect(find.byType(MediaDetailsSheet), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv_detail_info');
  });
}
