import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/media/stepped_seek.dart';
import 'package:plezy/services/bif_thumbnail_service.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/services/jellyfin_trickplay_service.dart';
import 'package:plezy/services/scrub_preview_source.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/video_volume_controller.dart';
import 'package:plezy/utils/device_identity.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/video_controls/desktop_video_controls.dart';
import 'package:plezy/widgets/video_controls/models/track_controls_state.dart';
import 'package:plezy/widgets/video_controls/widgets/video_timeline_bar.dart';
import 'package:provider/provider.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/bif_fixtures.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';
import '../test_helpers/watch_together_fakes.dart';

// Valid 1x1 transparent PNG so Image.memory decodes cleanly in widget tests.
final _sampleImageBytes = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BIF and Trickplay index parsing', () {
    test('BifThumbnailService parses frames with custom aspect ratio and binary search', () async {
      final bytes = buildBif([
        (timestamp: 0, bytes: [0x01, 0x02]),
        (timestamp: 10, bytes: [0x03, 0x04]),
        (timestamp: 20, bytes: [0x05, 0x06]),
      ]);

      final svc = BifThumbnailService();
      addTearDown(svc.dispose);
      await svc.load((_) async => bytes, aspectRatio: 2.39);

      expect(svc.isAvailable, isTrue);
      final frame = svc.getFrame(const Duration(seconds: 15)) as BytesScrubFrame?;
      expect(frame, isNotNull);
      expect(frame!.bytes, Uint8List.fromList([0x03, 0x04]));
      expect(frame.aspectRatio, closeTo(2.39, 0.001));
    });

    test('JellyfinTrickplayService selects preferred width and computes sheet/tile coordinates', () async {
      DeviceIdentityService.debugOverride(const DeviceIdentity(platform: 'Test'));
      addTearDown(() => DeviceIdentityService.debugOverride(null));

      final client = await JellyfinClient.create(
        testJellyfinConnection(
          userName: 'tester',
          accessToken: 'test-token',
          deviceId: 'device-1',
          createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
      );
      addTearDown(client.close);

      final manifest = <int, TrickplayInfo>{
        120: const TrickplayInfo(
          width: 120,
          height: 68,
          tileWidth: 5,
          tileHeight: 5,
          thumbnailCount: 40,
          interval: 5000,
          bandwidth: 0,
        ),
        320: const TrickplayInfo(
          width: 320,
          height: 180,
          tileWidth: 4,
          tileHeight: 3,
          thumbnailCount: 30,
          interval: 10000,
          bandwidth: 0,
        ),
      };

      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-42',
        mediaSourceId: 'src-1',
        manifest: manifest,
        targetTooltipWidth: 160,
        sheetImageBuilder: (_) => MemoryImage(_sampleImageBytes),
      );
      expect(svc, isNotNull);
      addTearDown(svc!.dispose);

      // 320 is the smallest width >= 160; 4x3 = 12 tiles per sheet.
      // At 145s with 10s interval -> thumbnail index 14 -> sheet 1, tileInSheet 2 -> row 0, col 2.
      final loc = svc.tileLocationFor(const Duration(seconds: 145));
      expect(loc, isNotNull);
      expect(loc!.sheetIndex, 1);
      expect(loc.tileColumn, 2);
      expect(loc.tileRow, 0);
      expect(loc.sheetColumns, 4);
      expect(loc.sheetRows, 3);
      expect(loc.sourceTileSize, const Size(320, 180));

      final frame = svc.getFrame(const Duration(seconds: 145)) as SheetScrubFrame?;
      expect(frame, isNotNull);
      expect(frame!.aspectRatio, closeTo(16 / 9, 0.001));
    });
  });

  group('TV preview-then-commit debounce logic', () {
    test('rapid steps hold hasUncommittedSeek until 600ms debounce commits once', () {
      fakeAsync((async) {
        final seeks = <Duration>[];
        final accumulator = DebouncedSeekAccumulator(
          currentPosition: () => const Duration(minutes: 2),
          duration: () => const Duration(minutes: 30),
          debounce: DesktopVideoControlsState.tvScrubCommitDebounce,
          seek: seeks.add,
        );

        accumulator.seekBy(const Duration(seconds: 10));
        expect(accumulator.hasUncommittedSeek, isTrue);
        async.elapse(const Duration(milliseconds: 300));
        accumulator.seekBy(const Duration(seconds: 10));
        async.elapse(const Duration(milliseconds: 300));
        accumulator.seekBy(const Duration(seconds: 10));

        expect(accumulator.pendingPosition, const Duration(minutes: 2, seconds: 30));
        expect(accumulator.hasUncommittedSeek, isTrue);
        expect(seeks, isEmpty, reason: 'native player must not be hammered mid-scrub');

        async.elapse(const Duration(milliseconds: 599));
        expect(seeks, isEmpty);
        expect(accumulator.hasUncommittedSeek, isTrue);

        async.elapse(const Duration(milliseconds: 1));
        expect(seeks, [const Duration(minutes: 2, seconds: 30)]);
        expect(accumulator.hasUncommittedSeek, isFalse);

        accumulator.dispose();
      });
    });

    test('immediate flush commits before debounce and cancel drops without seeking', () {
      fakeAsync((async) {
        final seeks = <Duration>[];
        final accumulator = DebouncedSeekAccumulator(
          currentPosition: () => const Duration(minutes: 5),
          duration: () => const Duration(minutes: 30),
          debounce: DesktopVideoControlsState.tvScrubCommitDebounce,
          seek: seeks.add,
        );

        accumulator.seekBy(const Duration(seconds: 20));
        expect(accumulator.hasUncommittedSeek, isTrue);
        accumulator.flush();
        expect(seeks, [const Duration(minutes: 5, seconds: 20)]);
        expect(accumulator.hasUncommittedSeek, isFalse);

        // Next scrub cancelled before debounce commits nothing.
        accumulator.seekBy(const Duration(seconds: 30));
        expect(accumulator.hasUncommittedSeek, isTrue);
        accumulator.cancel();
        expect(accumulator.hasUncommittedSeek, isFalse);
        async.elapse(const Duration(seconds: 1));
        expect(seeks, [const Duration(minutes: 5, seconds: 20)]);

        accumulator.dispose();
      });
    });
  });

  group('TV seek preview scrubbing widget behavior', () {
    late FakeSyncPlayer player;
    late VideoVolumeController volume;
    late WatchTogetherProvider watchTogether;
    late List<Duration> seekEnds;

    setUp(() async {
      LocaleSettings.setLocaleSync(AppLocale.en);
      await initializeDateFormatting('en');
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      final settings = await SettingsService.getInstance();

      TvDetectionService.debugSetAppleTVOverride(true);
      PlatformDetector.debugSetIsDesktopOSOverride(false);

      player = FakeSyncPlayer(position: const Duration(minutes: 2), duration: const Duration(minutes: 20));
      volume = VideoVolumeController(player: player, settings: settings, initialVolume: 100);
      watchTogether = WatchTogetherProvider();
      seekEnds = <Duration>[];
    });

    tearDown(() async {
      TvDetectionService.debugSetAppleTVOverride(null);
      PlatformDetector.debugSetIsDesktopOSOverride(null);
      volume.dispose();
      watchTogether.dispose();
      await player.dispose();
    });

    Future<void> pumpTvControls(WidgetTester tester, {ScrubFrame? Function(Duration)? thumbnailDataBuilder}) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ChangeNotifierProvider<WatchTogetherProvider>.value(
          value: watchTogether,
          child: MaterialApp(
            theme: ThemeData(extensions: const [testMonoTokens]),
            home: Scaffold(
              body: SizedBox(
                width: 1280,
                height: 720,
                child: DesktopVideoControls(
                  useDpadNavigation: true,
                  player: player,
                  volumeController: volume,
                  metadata: testMediaItem(id: 'tv-scrub'),
                  onPlayPause: () {},
                  chapters: const [],
                  chaptersLoaded: true,
                  seekTimeSmall: 10,
                  onSeekToPreviousChapter: () {},
                  onSeekToNextChapter: () {},
                  onSeek: (_) {},
                  onSeekEnd: seekEnds.add,
                  getReplayIcon: (_) => Icons.replay,
                  getForwardIcon: (_) => Icons.forward_10,
                  thumbnailDataBuilder: thumbnailDataBuilder,
                  trackControlsState: const TrackControlsState(canControl: true),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      tester.widget<VideoTimelineBar>(find.byType(VideoTimelineBar)).focusNode!.requestFocus();
      await tester.pump();
    }

    testWidgets('shows thumbnail + target time on D-pad tap and commits once after 600ms', (tester) async {
      final requestedTimes = <Duration>[];
      await pumpTvControls(
        tester,
        thumbnailDataBuilder: (time) {
          requestedTimes.add(time);
          return BytesScrubFrame(_sampleImageBytes, aspectRatio: 16 / 9);
        },
      );

      // Tap right 3 times with 150ms gaps — each tap updates preview without seeking.
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 150));
      }

      expect(seekEnds, isEmpty, reason: 'releasing D-pad on TV must preview rather than commit immediately');
      expect(find.byType(Image), findsOneWidget);
      expect(requestedTimes, contains(const Duration(minutes: 2, seconds: 30)));

      // After remaining debounce elapses, commits exactly one seek and hides preview.
      await tester.pump(const Duration(milliseconds: 450));
      expect(seekEnds, [const Duration(minutes: 2, seconds: 30)]);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('pressing OK commits preview immediately', (tester) async {
      await pumpTvControls(tester, thumbnailDataBuilder: (_) => BytesScrubFrame(_sampleImageBytes));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(seekEnds, isEmpty);
      expect(find.byType(Image), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pump();

      expect(seekEnds, [const Duration(minutes: 2, seconds: 10)]);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('pressing Back cancels preview without seeking', (tester) async {
      await pumpTvControls(tester, thumbnailDataBuilder: (_) => BytesScrubFrame(_sampleImageBytes));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(find.byType(Image), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(find.byType(Image), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(seekEnds, isEmpty);
    });

    testWidgets('FF/RW keys drive preview-then-commit with thumbnail on TV', (tester) async {
      await pumpTvControls(tester, thumbnailDataBuilder: (_) => BytesScrubFrame(_sampleImageBytes));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.mediaFastForward);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.mediaFastForward);
      await tester.pump();

      expect(seekEnds, isEmpty);
      expect(find.byType(Image), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 600));
      expect(seekEnds, [const Duration(minutes: 2, seconds: 10)]);
    });

    testWidgets('handleMediaSeekKey focuses timeline from another button and previews', (tester) async {
      await pumpTvControls(tester, thumbnailDataBuilder: (_) => BytesScrubFrame(_sampleImageBytes));
      final controlsState = tester.state<DesktopVideoControlsState>(find.byType(DesktopVideoControls));
      controlsState.requestPlayPauseFocus();
      await tester.pump();

      final timelineNode = tester.widget<VideoTimelineBar>(find.byType(VideoTimelineBar)).focusNode!;
      expect(timelineNode.hasFocus, isFalse);

      final result = controlsState.handleMediaSeekKey(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.mediaFastForward,
          logicalKey: LogicalKeyboardKey.mediaFastForward,
          timeStamp: Duration.zero,
        ),
      );
      await tester.pump();

      expect(result, KeyEventResult.handled);
      expect(timelineNode.hasFocus, isTrue);
      expect(seekEnds, isEmpty);
      expect(find.byType(Image), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 600));
      expect(seekEnds, [const Duration(minutes: 2, seconds: 10)]);
    });

    testWidgets('shows target time fallback when thumbnailDataBuilder is null', (tester) async {
      await pumpTvControls(tester, thumbnailDataBuilder: null);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(seekEnds, isEmpty);
      expect(find.byType(Image), findsNothing);
      // Both the timeline timestamp and the floating target-time tooltip show 2:10.
      expect(find.text('2:10'), findsNWidgets(2));

      await tester.pump(const Duration(milliseconds: 600));
      expect(seekEnds, [const Duration(minutes: 2, seconds: 10)]);
    });
  });
}
