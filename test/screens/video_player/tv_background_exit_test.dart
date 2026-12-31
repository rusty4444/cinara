import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/screens/video_player/tv_background_suspend_policy.dart';
import 'package:plezy/screens/video_player_screen.dart';
import 'package:plezy/services/playback_coordinator.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/video_player_navigation.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/watch_together_fakes.dart';

/// Samsung/LG TV: Home or switching the TV off stops the video and closes the
/// player, like the official Plex app, instead of leaving it paused in place.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });

  tearDown(() => debugExitPlayerOnTvBackgroundPlatformOverride = null);

  test('only a Samsung/LG TV build with the setting on leaves the player', () {
    expect(shouldExitPlayerOnTvBackground(isLinuxTv: true, enabled: true, continuesInPip: false), isTrue);
    expect(shouldExitPlayerOnTvBackground(isLinuxTv: true, enabled: false, continuesInPip: false), isFalse);
    expect(shouldExitPlayerOnTvBackground(isLinuxTv: false, enabled: true, continuesInPip: false), isFalse);
    expect(shouldExitPlayerOnTvBackground(isLinuxTv: true, enabled: true, continuesInPip: true), isFalse);
  });

  test('the setting is on by default', () {
    expect(SettingsService.instance.read(SettingsService.stopPlaybackOnTvBackground), isTrue);
  });

  testWidgets('hiding the app stops playback and closes the player', (tester) async {
    debugExitPlayerOnTvBackgroundPlatformOverride = true;
    final player = _StopCountingPlayer();
    final key = await _pushHeldPlayer(tester, player);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    expect(player.stopCalls, 1, reason: 'the stream is released as the app hides, not on the way back');
    expect(player.commandLog, isNot(contains('pause')), reason: 'stopped, not parked paused');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(key.currentState, isNull, reason: 'the player route is gone');
    expect(find.text('Browse'), findsOneWidget);
    expect(player.stopCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with the setting off the player stays open, paused', (tester) async {
    debugExitPlayerOnTvBackgroundPlatformOverride = true;
    await SettingsService.instance.write(SettingsService.stopPlaybackOnTvBackground, false);
    final player = _StopCountingPlayer();
    final key = await _pushHeldPlayer(tester, player);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(player.stopCalls, 0);
    expect(key.currentState, isNotNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  });

  testWidgets('other platforms keep the player open when hidden', (tester) async {
    final player = _StopCountingPlayer();
    final key = await _pushHeldPlayer(tester, player);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(player.stopCalls, 0);
    expect(key.currentState, isNotNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  });
}

class _StopCountingPlayer extends FakeSyncPlayer {
  _StopCountingPlayer() : super(playing: true, position: const Duration(minutes: 10));

  int stopCalls = 0;

  @override
  Future<void> updateFrame() async {}

  @override
  Future<void> stop() async {
    stopCalls++;
  }
}

/// Mounts a player route over a `Browse` root with startup held by music
/// arbitration and [player] already installed (see player_route_exit_test).
Future<GlobalKey<VideoPlayerScreenState>> _pushHeldPlayer(WidgetTester tester, FakeSyncPlayer player) async {
  final key = GlobalKey<VideoPlayerScreenState>();
  final navigator = GlobalKey<NavigatorState>();
  final initializationHold = Completer<void>();
  Future<void> holdInitialization() => initializationHold.future;
  PlaybackCoordinator.instance.registerMusicSession(stopAndDispose: holdInitialization);
  addTearDown(() async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox.shrink());
    PlaybackCoordinator.instance.unregisterMusicSession(holdInitialization);
    if (!initializationHold.isCompleted) initializationHold.complete();
    await tester.pump();
  });
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => PlaybackStateProvider(),
      child: MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(body: Text('Browse')),
      ),
    ),
  );
  unawaited(
    VideoPlayerRoute(
      builder: (_) => VideoPlayerScreen(key: key, metadata: testMediaItem(), isOffline: true),
    ).push(navigator.currentState!),
  );
  await tester.pump();
  key.currentState!.player = player;
  return key;
}
