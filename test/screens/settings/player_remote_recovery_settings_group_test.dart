import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/screens/settings/player_remote_recovery_settings_group.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  tearDown(() => TvDetectionService.debugSetAppleTVOverride(null));

  Future<void> pumpGroup(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: monoTheme(MonoPalette.dark),
        home: const Scaffold(body: SingleChildScrollView(child: PlayerRemoteRecoverySettingsGroup())),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('defaults: recovery and TV scan on, Up Next cancel-on-input off', () {
    final settings = SettingsService.instance;
    expect(settings.read(SettingsService.offerTranscodeOnPlaybackFailure), isTrue);
    expect(settings.read(SettingsService.reconnectAfterStreamDrop), isTrue);
    expect(settings.read(SettingsService.upNextCancelOnInput), isFalse);
    expect(settings.read(SettingsService.tvHoldToScan), isTrue);
    expect(settings.read(SettingsService.tvPlexStyleSeek), isTrue);
  });

  testWidgets('shows the recovery and Up Next rows and toggles them', (tester) async {
    await pumpGroup(tester);
    expect(find.text("Offer transcoding when a file won't play"), findsOneWidget);
    expect(find.text('Reconnect automatically after a dropped stream'), findsOneWidget);
    expect(find.text('Hold to fast-forward and rewind'), findsNothing, reason: 'TV only');
    expect(find.text('Plex-style seeking'), findsNothing, reason: 'TV only');

    await tester.tap(find.text('Stop the Up Next countdown on any button press'));
    await tester.pumpAndSettle();
    expect(SettingsService.instance.read(SettingsService.upNextCancelOnInput), isTrue);
  });

  testWidgets('shows the scan row on TV', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    await pumpGroup(tester);
    expect(find.text('Hold to fast-forward and rewind'), findsOneWidget);
    expect(find.text('Plex-style seeking'), findsOneWidget);
  });
}
