// Measures the per-focus-move cost of the Classic TV Home: the spotlight
// scaffold (hero art, info block, blurred rows backdrop) behind a TvBrowseRail
// of 6 hubs x 20 cards on the Samsung logical canvas (1200x675 @1.6x).
//
// Counts come from FlutterTimeline with build/paint profiling on (one timed
// block per widget build and per render-object paint), plus frames pumped
// until the tree is idle. Run with PLEZY_FOCUS_BENCH=1 to print the table.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/focus/locked_hub_controller.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/media_image_helper.dart';
import 'package:plezy/widgets/tv_browse_rail.dart';
import 'package:plezy/widgets/tv_spotlight_scaffold.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';

final bool _print = Platform.environment['PLEZY_FOCUS_BENCH'] == '1';

class FocusCost {
  FocusCost(this.builds, this.paints, this.frames, this.blurPaints);
  final int builds;
  final int paints;
  final int frames;

  /// Paints of blur render objects (live backdrop filters or cached blur
  /// bands): each one is a full blur pass on the GPU for a backdrop filter.
  final int blurPaints;
  @override
  String toString() => 'builds=$builds paints=$paints frames=$frames blurPaints=$blurPaints';
}

List<MediaHub> _hubs() => List.generate(6, (h) {
  final items = List.generate(
    20,
    (i) => testMediaItem(
      id: 'm_${h}_$i',
      backend: MediaBackend.plex,
      kind: MediaKind.movie,
      title: 'Movie $h-$i',
      summary: 'A summary for movie $h-$i that runs to a couple of lines in the spotlight.',
      year: 2000 + i,
      thumbPath: 'https://img.test/$h/$i/thumb.jpg',
      artPath: 'https://img.test/$h/$i/art.jpg',
      durationMs: 5400000,
    ),
  );
  return MediaHub(id: 'hub_$h', title: 'Hub $h', type: 'movie', items: items, size: items.length);
});

/// Network artwork stand-in: completes synchronously from one in-memory
/// image, keyed by URL so every card and backdrop is a distinct image.
class _SyncTestImage extends ImageProvider<_SyncTestImage> {
  const _SyncTestImage(this.url, this.image);
  final String url;
  final ui.Image image;

  @override
  Future<_SyncTestImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_SyncTestImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: image.clone())));

  @override
  bool operator ==(Object other) => other is _SyncTestImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

Future<void> stubNetworkArtwork(WidgetTester tester) async {
  final image = (await tester.runAsync(() => createTestImage(width: 64, height: 96)))!;
  MediaImageHelper.debugServerArtworkProviderOverride = (url) => _SyncTestImage(url, image);
  addTearDown(() {
    MediaImageHelper.debugServerArtworkProviderOverride = null;
    imageCache.clear();
    image.dispose();
  });
}

Future<TvSpotlightController> pumpClassicHome(WidgetTester tester, {HubFocusMemory? memory}) async {
  await stubNetworkArtwork(tester);
  tester.view.devicePixelRatio = 1.6;
  tester.view.physicalSize = const Size(1920, 1080);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final hubs = _hubs();
  final spotlight = TvSpotlightController();
  addTearDown(spotlight.dispose);
  final rail = TvBrowseRail(
    hubs: hubs,
    focusMemory: memory ?? HubFocusMemory(),
    autofocus: true,
    iconForHub: (_, _) => Icons.movie_rounded,
    onFocusedItemChanged: spotlight.select,
    tallPosterScale: TvBrowseRailLayout.compactTallPosterScale,
    widePosterScale: TvBrowseRailLayout.compactEpisodeThumbnailScale,
    compactRows: true,
  );
  await tester.pumpWidget(
    ChangeNotifierProvider<MultiServerProvider>(
      create: (_) => testMultiServerProvider(MultiServerManager()),
      child: InputModeTracker(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Scaffold(
            body: TvSpotlightScaffold(
              hubs: hubs,
              spotlightListenable: spotlight,
              resolveSpotlight: () => spotlight.resolve(hubs),
              resolveClient: (_) => null,
              compactRows: true,
              foreground: Stack(
                fit: StackFit.expand,
                children: [Positioned(left: 0, right: 0, bottom: 0, child: rail)],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  tester.state<TvBrowseRailState>(find.byType(TvBrowseRail)).requestFocus();
  await _settle(tester);
  return spotlight;
}

Future<int> _settle(WidgetTester tester, {int maxFrames = 200}) async {
  var frames = 0;
  // Let debounce timers fire too: keep pumping until no frame is pending and
  // a further 300 ms of fake time produces none.
  for (var idle = 0; idle < 2 && frames < maxFrames;) {
    if (tester.binding.hasScheduledFrame) {
      await tester.pump(const Duration(milliseconds: 16));
      frames++;
      idle = 0;
    } else {
      await tester.pump(const Duration(milliseconds: 150));
      if (tester.binding.hasScheduledFrame) {
        frames++;
      } else {
        idle++;
      }
    }
  }
  return frames;
}

class PhaseCost {
  PhaseCost(this.moving, this.settling);

  /// While keys are going down (frames between presses, before the
  /// spotlight's settle delay can fire).
  final FocusCost moving;

  /// After the last press until idle (spotlight swap, crossfades).
  final FocusCost settling;
  @override
  String toString() => 'moving[$moving] settling[$settling]';
}

FocusCost _collect(int frames, String label) {
  final timings = FlutterTimeline.debugCollect();
  FlutterTimeline.debugReset();
  var builds = 0;
  var paints = 0;
  final byName = <String, int>{};
  for (final block in timings.timedBlocks) {
    final name = block.name;
    if (name.startsWith('Render') || name.startsWith('_Render')) {
      paints++;
    } else if (!name.contains(' ') && !name.contains('.') && name.toUpperCase() != name) {
      builds++;
    } else {
      continue;
    }
    byName[name] = (byName[name] ?? 0) + 1;
  }
  if (_print && Platform.environment['PLEZY_FOCUS_BENCH_NAMES'] == '1') {
    final top = byName.entries.where((e) => !e.key.contains('Render')).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    // ignore: avoid_print
    print('  $label top: ${top.take(30).map((e) => '${e.key}=${e.value}').join(', ')}');
  }
  final blurPaints = (byName['RenderBackdropFilter'] ?? 0) + (byName['_ImageFilterRenderObject'] ?? 0);
  return FocusCost(builds, paints, frames, blurPaints);
}

/// Runs [moves] D-pad presses [interval] apart (a held key repeats about
/// every 80 ms on Samsung remotes), then settles; returns build/paint/frame
/// totals for the moving and settling phases.
Future<PhaseCost> measureMoves(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  int moves = 1,
  Duration interval = const Duration(milliseconds: 80),
  String label = '',
}) async {
  debugProfileBuildsEnabled = true;
  debugProfilePaintsEnabled = true;
  FlutterTimeline.debugCollectionEnabled = true;
  FlutterTimeline.debugReset();
  try {
    var frames = 0;
    for (var i = 0; i < moves; i++) {
      await tester.sendKeyEvent(key);
      final steps = interval.inMilliseconds ~/ 16;
      for (var s = 0; s < steps; s++) {
        await tester.pump(const Duration(milliseconds: 16));
        frames++;
      }
    }
    final moving = _collect(frames, '$label moving');
    final settleFrames = await _settle(tester);
    final settling = _collect(settleFrames, '$label settling');
    return PhaseCost(moving, settling);
  } finally {
    FlutterTimeline.debugCollectionEnabled = false;
    debugProfileBuildsEnabled = false;
    debugProfilePaintsEnabled = false;
  }
}

/// Repaint boundaries (by render object) whose layer content changes across
/// one [action]: the layers the frame actually re-recorded.
Future<List<RenderObject>> repaintedBoundaries(WidgetTester tester, Future<void> Function() action) async {
  Map<RenderObject, Layer?> snapshot() {
    final out = <RenderObject, Layer?>{};
    void walk(RenderObject node) {
      if (node.isRepaintBoundary && node.debugLayer != null) {
        out[node] = node.debugLayer!.firstChild;
      }
      node.visitChildren(walk);
    }

    walk(tester.binding.renderView);
    return out;
  }

  final before = snapshot();
  await action();
  final after = snapshot();
  return [
    for (final entry in after.entries)
      if (!before.containsKey(entry.key) || !identical(before[entry.key], entry.value)) entry.key,
  ];
}

int countLayers<T extends Layer>(WidgetTester tester) {
  var count = 0;
  void visit(Layer? layer) {
    while (layer != null) {
      if (layer is T) count++;
      if (layer is ContainerLayer) visit(layer.firstChild);
      layer = layer.nextSibling;
    }
  }

  visit(tester.binding.renderView.debugLayer);
  return count;
}

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });

  testWidgets('classic TV Home focus-move cost', (tester) async {
    final spotlight = await pumpClassicHome(tester);
    var spotlightChanges = 0;
    spotlight.addListener(() => spotlightChanges++);

    final backdropFilters = countLayers<BackdropFilterLayer>(tester);
    // Warm up (budgeted card inflation, first scroll) so the counts are the
    // steady state of browsing.
    await measureMoves(tester, LogicalKeyboardKey.arrowRight, moves: 2);
    await measureMoves(tester, LogicalKeyboardKey.arrowLeft, moves: 2);
    spotlightChanges = 0;
    if (Platform.environment['PLEZY_FOCUS_BENCH_RB'] == '1') {
      final dirty = await repaintedBoundaries(tester, () async {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 16));
      });
      for (final node in dirty) {
        // ignore: avoid_print
        print('RB repainted: ${node.debugCreator.toString().split('\n').first}');
      }
      await _settle(tester);
    }
    final single = await measureMoves(tester, LogicalKeyboardKey.arrowRight, label: '1x right');
    final singleSpotlight = spotlightChanges;
    spotlightChanges = 0;
    final burst = await measureMoves(tester, LogicalKeyboardKey.arrowRight, moves: 10, label: '10x right');
    final burstSpotlight = spotlightChanges;
    spotlightChanges = 0;
    final slow = await measureMoves(
      tester,
      LogicalKeyboardKey.arrowLeft,
      moves: 5,
      interval: const Duration(milliseconds: 192),
      label: '5x left slow',
    );
    final slowSpotlight = spotlightChanges;
    spotlightChanges = 0;
    final down = await measureMoves(tester, LogicalKeyboardKey.arrowDown, label: '1x down');
    final up = await measureMoves(tester, LogicalKeyboardKey.arrowUp, label: '1x up');
    final downAgain = await measureMoves(tester, LogicalKeyboardKey.arrowDown, label: 'down again');

    if (_print) {
      // ignore: avoid_print
      print(
        'FOCUS-BENCH classic: backdropFilterLayers=$backdropFilters\n'
        '  1x right : $single spotlightSwaps=$singleSpotlight\n'
        '  10x right: $burst spotlightSwaps=$burstSpotlight\n'
        '  5x left @192ms: $slow spotlightSwaps=$slowSpotlight\n'
        '  1x down  : $down\n'
        '  1x up    : $up\n'
        '  down again: $downAgain',
      );
    }
    // Smooth Focus Movement budgets (the numbers in the lane report):
    // no live backdrop filter, so moving between tiles never re-blurs.
    expect(backdropFilters, 0);
    for (final cost in [single, burst, slow, down, up, downAgain]) {
      expect(cost.moving.blurPaints, 0);
    }
    // A held key (fast or slow repeat) swaps the spotlight once, at rest.
    expect(burstSpotlight, 1);
    expect(slowSpotlight, 1);
    // The hub dim retints images at paint time: an Up move into already
    // built rows rebuilds only the focus wrappers (was ~490).
    expect(up.moving.builds, lessThan(250));
  });

  testWidgets('setting off keeps the previous live blur and spotlight timing', (tester) async {
    await SettingsService.instance.write(SettingsService.tvSmoothFocus, false);
    final spotlight = await pumpClassicHome(tester);
    var spotlightChanges = 0;
    spotlight.addListener(() => spotlightChanges++);
    expect(countLayers<BackdropFilterLayer>(tester), 4);
    final slow = await measureMoves(
      tester,
      LogicalKeyboardKey.arrowRight,
      moves: 5,
      interval: const Duration(milliseconds: 192),
    );
    expect(slow.moving.blurPaints, greaterThan(0));
    expect(spotlightChanges, 5);
  });
}
