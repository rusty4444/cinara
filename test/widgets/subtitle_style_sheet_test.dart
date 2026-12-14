import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/mpv/tizen_subtitle_style.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:plezy/widgets/video_controls/models/track_controls_state.dart';
import 'package:plezy/widgets/video_controls/sheets/subtitle_style_sheet.dart';
import 'package:plezy/widgets/video_controls/sheets/track_sheet.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';
import '../test_helpers/watch_together_fakes.dart';

class _StyleRecordingPlayer extends FakeSyncPlayer {
  _StyleRecordingPlayer({required this.backendType});

  final String backendType;
  final List<Map<String, Object?>> nativeStyleCalls = [];
  final List<(String, String)> propertyCalls = [];

  @override
  String get playerType => backendType;

  @override
  bool get supportsSecondarySubtitles => false;

  @override
  Future<void> setSubtitleStyle({
    required double fontSize,
    required String textColor,
    required double borderSize,
    required String borderColor,
    required String bgColor,
    required int bgOpacity,
    int subtitlePosition = 100,
    bool bold = false,
    bool italic = false,
    bool anchorToScreen = false,
  }) async {
    nativeStyleCalls.add({'fontSize': fontSize, 'subtitlePosition': subtitlePosition, 'bgOpacity': bgOpacity});
  }

  @override
  Future<void> setProperty(String name, String value) async {
    propertyCalls.add((name, value));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsService settings;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    settings = await SettingsService.getInstance();
  });

  testWidgets('TrackSheet opens SubtitleStyleSheet from subtitle menu footer', (tester) async {
    final player = _StyleRecordingPlayer(backendType: 'tizen');
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [testMonoTokens]),
        home: OverlaySheetHost(
          child: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  OverlaySheetController.of(context).show(
                    builder: (_) => TrackSheet(
                      player: player,
                      trackControlsState: const TrackControlsState(subtitleSearchSupported: false),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text(t.videoControls.subtitleAppearance), findsOneWidget);
    await tester.tap(find.text(t.videoControls.subtitleAppearance));
    await tester.pumpAndSettle();

    expect(find.byType(SubtitleStyleSheet), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('Bottom'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
  });

  testWidgets('D-pad adjusts size, position, and background opacity live and persists settings on Tizen', (
    tester,
  ) async {
    final player = _StyleRecordingPlayer(backendType: 'tizen');
    addTearDown(player.dispose);
    final sizeFocus = FocusNode();
    addTearDown(sizeFocus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [testMonoTokens]),
        home: OverlaySheetHost(
          child: Scaffold(
            body: SizedBox(
              width: 760,
              child: SubtitleStyleSheet(player: player, sizeFocusNode: sizeFocus, settingsService: settings),
            ),
          ),
        ),
      ),
    );
    sizeFocus.requestFocus();
    await tester.pump();

    // Increase size from 100% -> 110%.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();

    expect(find.text('110%'), findsOneWidget);
    expect(settings.read(SettingsService.subtitleFontSize), TizenSubtitleStyle.percentToFontSize(110));
    expect(player.nativeStyleCalls.last['fontSize'], TizenSubtitleStyle.percentToFontSize(110).toDouble());

    // Move down to Position slider and decrease 100% -> 95%.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();

    expect(find.text('95%'), findsOneWidget);
    expect(settings.read(SettingsService.subtitlePosition), 95);
    expect(player.nativeStyleCalls.last['subtitlePosition'], 95);

    // Move down to Background Opacity slider and increase 0% -> 10%.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();

    expect(find.text('10%'), findsOneWidget);
    expect(settings.read(SettingsService.subtitleBackgroundOpacity), 10);
    expect(player.nativeStyleCalls.last['bgOpacity'], 10);

    // Tap Reset button to restore defaults.
    await tester.tap(find.byTooltip(t.common.reset));
    await tester.pump();

    expect(settings.read(SettingsService.subtitleFontSize), SettingsService.subtitleFontSize.defaultValue);
    expect(settings.read(SettingsService.subtitlePosition), SettingsService.subtitlePosition.defaultValue);
    expect(
      settings.read(SettingsService.subtitleBackgroundOpacity),
      SettingsService.subtitleBackgroundOpacity.defaultValue,
    );
    expect(player.nativeStyleCalls.last['fontSize'], 38.0);
    expect(player.nativeStyleCalls.last['subtitlePosition'], 100);
    expect(player.nativeStyleCalls.last['bgOpacity'], 0);
  });

  testWidgets('mpv backend receives live sub-* property updates including border-style toggle', (tester) async {
    final player = _StyleRecordingPlayer(backendType: 'mpv');
    addTearDown(player.dispose);
    final sizeFocus = FocusNode();
    addTearDown(sizeFocus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [testMonoTokens]),
        home: OverlaySheetHost(
          child: Scaffold(
            body: SizedBox(
              width: 760,
              child: SubtitleStyleSheet(player: player, sizeFocusNode: sizeFocus, settingsService: settings),
            ),
          ),
        ),
      ),
    );
    sizeFocus.requestFocus();
    await tester.pump();

    // Navigate down twice to Background Opacity and raise to 10%, then back to 0%.
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }

    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(player.propertyCalls, contains(('sub-border-style', 'background-box')));

    player.propertyCalls.clear();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(player.propertyCalls, contains(('sub-border-style', 'outline-and-shadow')));
  });
}
