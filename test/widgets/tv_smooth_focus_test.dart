import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/smooth_focus.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/media_image_helper.dart';
import 'package:plezy/widgets/optimized_media_image.dart';
import 'package:plezy/widgets/rows_backdrop_blur.dart';
import 'package:plezy/widgets/tv_spotlight_background.dart';
import 'package:plezy/widgets/tv_spotlight_scaffold.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

class _SyncImage extends ImageProvider<_SyncImage> {
  const _SyncImage(this.url, this.image);
  final String url;
  final ui.Image image;

  @override
  Future<_SyncImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_SyncImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: image.clone())));

  @override
  bool operator ==(Object other) => other is _SyncImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

Future<void> _stubArtwork(WidgetTester tester) async {
  final image = (await tester.runAsync(() => createTestImage(width: 32, height: 48)))!;
  MediaImageHelper.debugServerArtworkProviderOverride = (url) => _SyncImage(url, image);
  addTearDown(() {
    MediaImageHelper.debugServerArtworkProviderOverride = null;
    imageCache.clear();
    image.dispose();
  });
}

final _movie = testMediaItem(
  id: 'm1',
  backend: MediaBackend.plex,
  kind: MediaKind.movie,
  title: 'Movie',
  artPath: 'https://img.test/m1/art.jpg',
);

Widget _spotlight({Widget? preview}) => MaterialApp(
  home: TvSpotlightBackground(item: _movie, client: null, showInfo: false, rowsBlurTop: 300, previewVideo: preview),
);

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });
  tearDown(() => SmoothFocus.debugEnabledOverride = null);

  group('SmoothFocus', () {
    test('defaults on and switches the settle delay and grid easing', () async {
      expect(SettingsService.tvSmoothFocus.defaultValue, isTrue);
      expect(SmoothFocus.enabled, isTrue);
      expect(SmoothFocus.settleDelay, SmoothFocus.spotlightSettleDelay);
      expect(SmoothFocus.gridCurve, Curves.easeOutCubic);

      await SettingsService.instance.write(SettingsService.tvSmoothFocus, false);
      expect(SmoothFocus.enabled, isFalse);
      expect(SmoothFocus.settleDelay, const Duration(milliseconds: 150));
      expect(SmoothFocus.gridCurve, Curves.easeInOut);
    });
  });

  group('TvSpotlightController', () {
    testWidgets('waits for focus to rest for the setting-driven delay', (tester) async {
      final controller = TvSpotlightController();
      addTearDown(controller.dispose);
      final a = testMediaItem(id: 'a', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'A');
      final b = testMediaItem(id: 'b', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'B');

      controller.select(a);
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.value, isNull, reason: '150 ms (the old delay) is no longer enough to swap');
      controller.select(b); // a held key: keeps deferring
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.value, isNull);
      await tester.pump(const Duration(milliseconds: 30));
      expect(controller.value, same(b));

      SmoothFocus.debugEnabledOverride = false;
      controller.select(a);
      await tester.pump(const Duration(milliseconds: 160));
      expect(controller.value, same(a));
    });

    test('refresh notifies without changing the item', () {
      final controller = TvSpotlightController(settleDelay: Duration.zero);
      addTearDown(controller.dispose);
      controller.select(_movie);
      var notified = 0;
      controller.addListener(() => notified++);
      controller.refresh();
      expect(notified, 1);
      expect(controller.value, same(_movie));
    });
  });

  group('spotlight rows blur', () {
    testWidgets('uses the cached blur of the artwork, not a live backdrop filter', (tester) async {
      await _stubArtwork(tester);
      await tester.pumpWidget(_spotlight());
      await tester.pumpAndSettle();
      expect(find.byType(CachedRowsBlur), findsOneWidget);
      expect(find.byType(RowsBackdropBlur), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      // The blur bands draw the same artwork image as the backdrop.
      expect(find.descendant(of: find.byType(CachedRowsBlur), matching: find.byType(RawImage)), findsNWidgets(4));
    });

    testWidgets('setting off restores the live backdrop blur', (tester) async {
      SmoothFocus.debugEnabledOverride = false;
      await _stubArtwork(tester);
      await tester.pumpWidget(_spotlight());
      await tester.pumpAndSettle();
      expect(find.byType(CachedRowsBlur), findsNothing);
      expect(find.byType(RowsBackdropBlur), findsOneWidget);
    });

    testWidgets('a trailer preview keeps the live blur so the video is blurred too', (tester) async {
      await _stubArtwork(tester);
      await tester.pumpWidget(_spotlight(preview: const ColoredBox(color: Colors.red)));
      await tester.pumpAndSettle();
      expect(find.byType(CachedRowsBlur), findsNothing);
      expect(find.byType(RowsBackdropBlur), findsOneWidget);
    });
  });

  testWidgets('artwork dim retints the image without rebuilding it', (tester) async {
    await _stubArtwork(tester);
    final dim = AnimationController(vsync: const TestVSync(), duration: const Duration(milliseconds: 500));
    addTearDown(dim.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: OptimizedMediaImage(
            imagePath: 'https://img.test/poster.jpg',
            width: 100,
            height: 150,
            artworkDim: dim,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final imageWidget = tester.widget<Image>(find.byType(Image));
    final renderImage = tester.renderObject<RenderImage>(find.byType(RawImage));
    expect(renderImage.color, isNull);

    // Mid-glide frames retint the image in place: no Image rebuild.
    final first = dim.animateTo(0.4);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(renderImage.color, isNotNull);
    expect(renderImage.colorBlendMode, BlendMode.srcATop);
    expect(tester.widget<Image>(find.byType(Image)), same(imageWidget), reason: 'tint is applied at paint time');
    await tester.pumpAndSettle();
    await first;
    expect(renderImage.color, Colors.black.withValues(alpha: 0.4));

    final back = dim.animateTo(0);
    await tester.pumpAndSettle();
    await back;
    expect(renderImage.color, isNull);

    // Mid-glide ticks only repaint; once settled, the Image's own config
    // carries the final tint, so a later image rebuild keeps it.
    final animation = dim.animateTo(0.25);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.widget<Image>(find.byType(Image)).color, isNull);
    expect(renderImage.color, isNotNull);
    await tester.pumpAndSettle();
    await animation;
    expect(tester.widget<Image>(find.byType(Image)).color, Colors.black.withValues(alpha: 0.25));
    tester.element(find.byType(Image)).markNeedsBuild();
    await tester.pump();
    expect(tester.renderObject<RenderImage>(find.byType(RawImage)).color, Colors.black.withValues(alpha: 0.25));
  });
}
