import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/utils/text_measure.dart';
import 'package:plezy/widgets/tv_spotlight_background.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

final _long = List.filled(14, 'A long synopsis sentence that keeps going to wrap over several lines.').join(' ');

Future<void> _pump(WidgetTester tester, {required double contentTop}) async {
  await SettingsService.getInstance();
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final item = testMediaItem(
    id: 'm1',
    backend: MediaBackend.plex,
    kind: MediaKind.movie,
    title: 'Movie',
    summary: _long,
  );
  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox.expand(
            child: TvSpotlightBackground(
              item: item,
              client: null,
              allowNetwork: false,
              contentTop: contentTop,
              contentBottom: 200,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Text _synopsis(WidgetTester tester) => tester.widget<Text>(find.text(_long));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    TvDetectionService.debugSetAppleTVOverride(true);
    LocaleSettings.setLocaleSync(AppLocale.en);
  });
  tearDown(() => TvDetectionService.debugSetAppleTVOverride(null));

  test('measureTextLines counts wrapped lines', () {
    const style = TextStyle(fontSize: 10, height: 1);
    expect(measureTextLines('', style, 100), 0);
    expect(measureTextLines('one', style, 100), 1);
    expect(measureTextLines(_long, style, 100), greaterThan(10));
  });

  testWidgets('a long synopsis uses every line that fits, past the old 4-line cap', (tester) async {
    await _pump(tester, contentTop: 40);
    final maxLines = _synopsis(tester).maxLines!;
    expect(maxLines, greaterThan(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a synopsis that cannot fit is trimmed to the space available', (tester) async {
    await _pump(tester, contentTop: 40);
    final roomy = _synopsis(tester).maxLines!;
    await _pump(tester, contentTop: 420);
    final tight = _synopsis(tester).maxLines!;
    expect(tight, lessThan(roomy));
    expect(tight, greaterThanOrEqualTo(1));
  });
}
