import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'package:plezy/database/app_database.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/services/live_seek_accumulator.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/video_volume_controller.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:plezy/widgets/video_controls/video_controls.dart';
import 'package:plezy/widgets/video_controls/widgets/double_tap_feedback.dart';
import 'package:plezy/widgets/video_controls/widgets/player_toast_indicator.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';

/// Plex-style lightweight seeking on TV (SettingsService.tvPlexStyleSeek):
/// fixed +30 s / −10 s steps against a minimal bar overlay, playback keeps
/// running, one coalesced seek 300 ms after the last press, overlay hides 2 s
/// after the last press, OK commits and raises the chrome, Back cancels an
/// uncommitted burst. Modelled on the official Samsung app's tv-lightning
/// bundle (see parts/plex_seek.dart).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('plex-style lightweight seek', () {
    late _RecordingPlayer player;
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
      await settings.write(SettingsService.seekTimeLarge, 30);
      await settings.write(SettingsService.rewindOnResume, 5);
      await settings.write(SettingsService.tvPlexStyleSeek, true);
      // Hold-to-scan must not claim held arrows while the lightweight model
      // is on; leave it at its default (on) to prove the gating.
      TvDetectionService.debugSetAppleTVOverride(true);
      PlatformDetector.debugSetIsDesktopOSOverride(false);

      database = AppDatabase.forTesting(NativeDatabase.memory());
      player = _RecordingPlayer();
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

    Future<void> pumpControls(
      WidgetTester tester, {
      bool isLive = false,
      LiveSeekBy? onLiveSeekBy,
      List<MediaChapter>? chapters,
      String itemId = 'plex-seek',
    }) async {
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
                  metadata: testMediaItem(id: itemId),
                  toastController: toast,
                  chromeController: chrome,
                  initialChapters: chapters,
                  canNavigateMediaItems: false,
                  isLive: isLive,
                  onLiveSeekBy: onLiveSeekBy,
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
      expect(chrome.controlsVisible, isFalse);
    }

    Future<void> settle(WidgetTester tester) async {
      chrome.cancelAutoHide();
      toast.hide();
      await tester.pumpWidget(const SizedBox.shrink());
    }

    Finder overlay() => find.byKey(const ValueKey('plexSeekOverlay'));

    testWidgets('a right press shows the bar overlay and seeks +30 s after the debounce', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(chrome.controlsVisible, isFalse, reason: 'lightweight seeking must not raise the chrome');
      expect(overlay(), findsOneWidget);
      expect(find.byType(DoubleTapFeedback), findsNothing);
      expect(player.seeks, isEmpty, reason: 'the seek commits on the debounce, not the press');
      expect(player.pauseCalls, 0, reason: 'playback keeps running under the overlay');
      // The bar reads the target: 10:00 + 30 s.
      expect(find.text('10:30'), findsOneWidget);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 300));

      expect(player.seeks, [const Duration(minutes: 10, seconds: 30)]);
      expect(chrome.controlsVisible, isFalse);

      await settle(tester);
    });

    testWidgets('a left press seeks −10 s', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 300));

      expect(player.seeks, [const Duration(minutes: 9, seconds: 50)]);
      expect(player.pauseCalls, 0);

      await settle(tester);
    });

    testWidgets('held right adds one fixed step per repeat and commits a single seek', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(player.seeks, isEmpty, reason: 'no seek while the burst is still arriving');
      expect(player.pauseCalls, 0);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 300));

      // 5 presses × 30 s, no acceleration tiers.
      expect(player.seeks, [const Duration(minutes: 12, seconds: 30)]);

      await settle(tester);
    });

    testWidgets('rapid discrete presses coalesce into one seek', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 300));

      expect(player.seeks, [const Duration(minutes: 11)]);

      await settle(tester);
    });

    testWidgets('a direction flip within the burst nets the two steps', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 300));

      expect(player.seeks, [const Duration(minutes: 10, seconds: 20)]);

      await settle(tester);
    });

    testWidgets('the overlay hides 2 s after the last press', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(overlay(), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 300)); // seek commits
      expect(overlay(), findsOneWidget);
      await tester.pump(const Duration(seconds: 2)); // hide timer
      await tester.pump(const Duration(milliseconds: 50)); // fade (1 ms tokens)
      expect(overlay(), findsNothing);
      expect(chrome.controlsVisible, isFalse);

      await settle(tester);
    });

    testWidgets('a further press keeps the overlay alive and re-arms the hide timer', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(overlay(), findsOneWidget, reason: 'the second press restarted the 2 s window');
      // The first burst committed on its own debounce before the second press.
      expect(player.seeks, [const Duration(minutes: 10, seconds: 30), const Duration(minutes: 11)]);

      await settle(tester);
    });

    testWidgets('forward seeks are bounded 5 s short of the end', (tester) async {
      await pumpControls(tester);
      player.setPosition(const Duration(minutes: 44, seconds: 50));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 300));

      // 44:50 + 30 s would pass 44:55 (45:00 − 5 s); the clamp holds it there.
      expect(player.seeks, [const Duration(minutes: 44, seconds: 55)]);

      await settle(tester);
    });

    testWidgets('a press already at the forward bound shows the overlay but seeks nothing', (tester) async {
      await pumpControls(tester);
      player.setPosition(const Duration(minutes: 44, seconds: 56));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 300));

      expect(player.seeks, isEmpty);
      expect(overlay(), findsOneWidget);

      await settle(tester);
    });

    testWidgets('backward seeks clamp at zero', (tester) async {
      await pumpControls(tester);
      player.setPosition(const Duration(seconds: 5));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 300));

      expect(player.seeks, [Duration.zero]);

      await settle(tester);
    });

    testWidgets('Back cancels an uncommitted burst without seeking or exiting', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 100));
      expect(overlay(), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(player.seeks, isEmpty, reason: 'the pending target was cancelled');
      expect(overlay(), findsNothing);
      expect(chrome.controlsVisible, isFalse);

      await settle(tester);
    });

    testWidgets('Back after the commit dismisses the readout but keeps the seek', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 300));
      expect(player.seeks, [const Duration(minutes: 10, seconds: 30)]);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(player.seeks, [const Duration(minutes: 10, seconds: 30)]);
      expect(overlay(), findsNothing);

      await settle(tester);
    });

    testWidgets('OK commits the pending target and raises the full controls', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 100));

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();

      expect(player.seeks, [const Duration(minutes: 10, seconds: 30)]);
      expect(chrome.controlsVisible, isTrue);
      expect(overlay(), findsNothing);
      expect(player.playOrPauseCalls, 0, reason: 'OK while seeking is not a transport toggle');

      await settle(tester);
    });

    testWidgets('Up commits the pending target and raises the chrome', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 100));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();

      expect(player.seeks, [const Duration(minutes: 10, seconds: 30)]);
      expect(chrome.controlsVisible, isTrue);
      expect(overlay(), findsNothing);

      await settle(tester);
    });

    testWidgets('FF/RW remote keys take the same lightweight steps', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
      await tester.pump(const Duration(milliseconds: 300));
      expect(player.seeks, [const Duration(minutes: 10, seconds: 30)]);
      expect(overlay(), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
      await tester.pump(const Duration(milliseconds: 300));
      // The rewind rebases off the pinned target, not the laggy playhead.
      expect(player.seeks, [const Duration(minutes: 10, seconds: 30), const Duration(minutes: 10, seconds: 20)]);
      expect(player.pauseCalls, 0);

      await settle(tester);
    });

    testWidgets('a foreign playhead jump abandons the burst and the overlay', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 100));
      expect(overlay(), findsOneWidget);

      player.reopenAt(const Duration(minutes: 20));
      await tester.pump();

      expect(overlay(), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      expect(player.seeks, isEmpty, reason: 'the abandoned target must not land on the rebuilt stream');

      await settle(tester);
    });

    testWidgets('with the pref off the classic badged skip returns', (tester) async {
      await SettingsService.instance.write(SettingsService.tvPlexStyleSeek, false);
      await SettingsService.instance.write(SettingsService.tvHoldToScan, false);
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(overlay(), findsNothing);
      expect(find.byType(DoubleTapFeedback), findsOneWidget);
      expect(find.text('10s'), findsOneWidget);

      await settle(tester);
    });

    testWidgets('live TV keeps its own relative-skip path', (tester) async {
      final liveSkips = <int>[];
      await pumpControls(tester, isLive: true, onLiveSeekBy: (delta) {
        liveSkips.add(delta);
        return delta;
      });

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(overlay(), findsNothing);
      expect(liveSkips, [10]);

      await settle(tester);
    });

    testWidgets('Page Up jumps +10 min on the lightweight overlay', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pump();
      expect(overlay(), findsOneWidget);
      expect(find.text('20:00'), findsOneWidget);
      expect(player.seeks, isEmpty);

      await tester.pump(const Duration(milliseconds: 300));
      expect(player.seeks, [const Duration(minutes: 20)]);
      expect(player.pauseCalls, 0);

      await settle(tester);
    });

    testWidgets('Page Down jumps −10 min', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump(const Duration(milliseconds: 300));

      expect(player.seeks, [Duration.zero]);

      await settle(tester);
    });

    testWidgets('Channel Up/Down take the same 10-minute steps', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.channelUp);
      await tester.pump(const Duration(milliseconds: 300));
      expect(player.seeks, [const Duration(minutes: 20)]);

      await tester.sendKeyEvent(LogicalKeyboardKey.channelDown);
      await tester.pump(const Duration(milliseconds: 300));
      expect(player.seeks, [const Duration(minutes: 20), const Duration(minutes: 10)]);

      await settle(tester);
    });

    testWidgets('rapid Page Up presses coalesce into one 20-minute seek', (tester) async {
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pump(const Duration(milliseconds: 300));

      expect(player.seeks, [const Duration(minutes: 30)]);

      await settle(tester);
    });

    testWidgets('with chapters Page Up/Down skip chapters instead', (tester) async {
      await pumpControls(
        tester,
        chapters: [
          MediaChapter(id: 1, startTimeOffset: 0, endTimeOffset: 300000, title: 'Cold Open'),
          MediaChapter(id: 2, startTimeOffset: 300000, endTimeOffset: 1200000, title: 'The Heist'),
          MediaChapter(id: 3, startTimeOffset: 1200000, endTimeOffset: 2700000, title: 'End Credits'),
        ],
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pump();
      // Position 10:00 lies in The Heist; forward lands on End Credits.
      expect(player.seeks, [const Duration(minutes: 20)]);
      expect(overlay(), findsNothing, reason: 'chapter jumps keep the toast path');

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
      // Back from 20:00 (start of End Credits, within the restart threshold)
      // goes to the previous chapter, The Heist.
      expect(player.seeks, [const Duration(minutes: 20), const Duration(minutes: 5)]);

      await settle(tester);
    });

    testWidgets('with the pref off Page Up uses the badged 10-minute skip', (tester) async {
      await SettingsService.instance.write(SettingsService.tvPlexStyleSeek, false);
      await SettingsService.instance.write(SettingsService.tvHoldToScan, false);
      await pumpControls(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pump();
      expect(overlay(), findsNothing);
      expect(find.byType(DoubleTapFeedback), findsOneWidget);
      expect(
        find.descendant(of: find.byType(DoubleTapFeedback), matching: find.text('10:00')),
        findsOneWidget,
      );

      await tester.pump(const Duration(milliseconds: 800));
      expect(player.seeks, [const Duration(minutes: 20)]);

      await settle(tester);
    });

    testWidgets('live TV does not consume Page/Channel keys', (tester) async {
      final liveSkips = <int>[];
      await pumpControls(tester, isLive: true, onLiveSeekBy: (delta) {
        liveSkips.add(delta);
        return delta;
      });

      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pump(const Duration(milliseconds: 300));

      expect(overlay(), findsNothing);
      expect(liveSkips, isEmpty);
      expect(player.seeks, isEmpty);

      await settle(tester);
    });
  });
}

class _RecordingPlayer implements Player {
  final List<Duration> seeks = [];
  final StreamController<Duration?> _jumpController = StreamController<Duration?>.broadcast();
  int playCalls = 0;
  int pauseCalls = 0;
  int playOrPauseCalls = 0;

  bool _playing = true;
  Duration _position = const Duration(minutes: 10);

  void setPosition(Duration value) => _position = value;

  /// Mirrors [PlayerBase.resetPlaybackProgress]: an in-place reload rebuilds
  /// the stream at a resume position without ever calling [seek].
  void reopenAt(Duration value) {
    _position = value;
    _jumpController.add(value);
  }

  @override
  String get playerType => 'mpv';

  @override
  PlayerState get state =>
      PlayerState(playing: _playing, position: _position, duration: const Duration(minutes: 45), seekable: true);

  @override
  PlayerStreams get streams => PlayerStreams(
    playing: const Stream<bool>.empty(),
    completed: const Stream<bool>.empty(),
    buffering: const Stream<bool>.empty(),
    position: const Stream<Duration>.empty(),
    playheadJump: _jumpController.stream,
    duration: const Stream<Duration>.empty(),
    seekable: const Stream<bool>.empty(),
    buffer: const Stream<Duration>.empty(),
    volume: const Stream<double>.empty(),
    rate: const Stream<double>.empty(),
    tracks: const Stream<Tracks>.empty(),
    track: const Stream<TrackSelection>.empty(),
    log: const Stream<PlayerLog>.empty(),
    error: const Stream<PlayerError>.empty(),
    audioDevice: const Stream<AudioDevice>.empty(),
    audioDevices: const Stream<List<AudioDevice>>.empty(),
    bufferRanges: const Stream<List<BufferRange>>.empty(),
    playbackRestart: const Stream<void>.empty(),
    backendSwitched: const Stream<void>.empty(),
  );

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
  Future<void> playOrPause() async {
    playOrPauseCalls++;
    _playing = !_playing;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}