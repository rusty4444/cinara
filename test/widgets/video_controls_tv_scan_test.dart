import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'package:plezy/database/app_database.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/video_volume_controller.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:plezy/widgets/video_controls/video_controls.dart';
import 'package:plezy/widgets/video_controls/widgets/player_toast_indicator.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/player_streams.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';

/// Remote-style TV seeking wired through [PlexVideoControls]: hold or FF/RW
/// scans (preview-then-commit), OK commits one seek, Back cancels.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _ScanPlayer player;
  late PlayerChromeController chrome;
  late PlayerToastController toast;
  late VideoVolumeController volume;
  late PlaybackStateProvider playbackState;
  late WatchTogetherProvider watchTogether;
  late AppDatabase database;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.seekTimeSmall, 10);
    await settings.write(SettingsService.rewindOnResume, 5);
    // These cases cover the classic hold-to-scan; the Plex-style lightweight
    // model supersedes it when on (video_controls_plex_seek_test.dart).
    await settings.write(SettingsService.tvPlexStyleSeek, false);
    TvDetectionService.debugSetAppleTVOverride(true);
    PlatformDetector.debugSetIsDesktopOSOverride(false);

    database = AppDatabase.forTesting(NativeDatabase.memory());
    player = _ScanPlayer();
    chrome = PlayerChromeController();
    toast = PlayerToastController();
    volume = VideoVolumeController(player: player, settings: settings, initialVolume: 100);
    playbackState = PlaybackStateProvider();
    watchTogether = WatchTogetherProvider();
  });

  tearDown(() async {
    TvDetectionService.debugSetAppleTVOverride(null);
    PlatformDetector.debugSetIsDesktopOSOverride(null);
    volume.dispose();
    playbackState.dispose();
    watchTogether.dispose();
    chrome.dispose();
    toast.dispose();
    await database.close();
    await player.dispose();
  });

  Future<void> pumpControls(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: database),
          ChangeNotifierProvider<PlaybackStateProvider>.value(value: playbackState),
          ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogether),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android, extensions: const [testMonoTokens]),
          home: Scaffold(
            body: SizedBox(
              width: 1280,
              height: 720,
              child: PlexVideoControls(
                player: player,
                volumeController: volume,
                metadata: testMediaItem(id: 'tv-scan'),
                toastController: toast,
                chromeController: chrome,
                canNavigateMediaItems: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    chrome.hide();
    chrome.markControlsHidden();
    await tester.pump();
  }

  Future<void> tearDownControls(WidgetTester tester) async {
    chrome.cancelAutoHide();
    toast.hide();
    await tester.pumpWidget(const SizedBox.shrink());
  }

  testWidgets('holding right scans at 2x, presses step up, OK commits one seek and plays', (tester) async {
    await pumpControls(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.text('Fast-forward 2×'), findsOneWidget);
    expect(player.pauseCalls, 1, reason: 'playback holds while the target moves');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.text('Fast-forward 3×'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(player.seeks, isEmpty, reason: 'the scan previews; nothing seeks until OK');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump();
    expect(player.seeks, hasLength(1));
    // The tap's pending 10 s skip seeds the scan, then 2x/3x moves it on.
    expect(player.seeks.single, greaterThan(const Duration(minutes: 10, seconds: 30)));
    expect(player.playCalls, 1);
    expect(player.seeks.single, player.state.position, reason: 'no rewind-on-resume after a scan');
    expect(find.text('Fast-forward 3×'), findsNothing);

    await tearDownControls(tester);
  });

  testWidgets('FF starts a scan and Back cancels it without seeking', (tester) async {
    await pumpControls(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Fast-forward 2×'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Fast-forward 2×'), findsNothing);
    expect(player.seeks, isEmpty);

    await tearDownControls(tester);
  });

  testWidgets('with the setting off, FF keeps the classic skip', (tester) async {
    await SettingsService.instance.write(SettingsService.tvHoldToScan, false);
    await pumpControls(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
    await tester.pump();
    expect(find.text('Fast-forward 2×'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(player.seeks, [const Duration(minutes: 10, seconds: 10)]);

    await tearDownControls(tester);
  });
}

class _ScanPlayer implements Player {
  final List<Duration> seeks = [];
  final StreamController<Duration?> _jumpController = StreamController<Duration?>.broadcast();
  int playCalls = 0;
  int pauseCalls = 0;
  bool _playing = true;
  Duration _position = const Duration(minutes: 10);

  @override
  String get playerType => 'mpv';

  @override
  PlayerState get state =>
      PlayerState(playing: _playing, position: _position, duration: const Duration(minutes: 45), seekable: true);

  @override
  PlayerStreams get streams => emptyPlayerStreams(playheadJump: _jumpController.stream);

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    _position = position;
    _jumpController.add(position);
  }

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) async {
    await _jumpController.close();
  }

  @override
  Future<void> play() async {
    playCalls++;
    _playing = true;
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    _playing = false;
  }

  @override
  Future<void> playOrPause() async => _playing ? pause() : play();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
