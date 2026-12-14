import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/skins/plezy3/plezy3_scale.dart';
import 'package:plezy/utils/platform_detector.dart';

void main() {
  testWidgets('a 1200x675 TV lays the skin out on the 1920 canvas and scales it down', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 675);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    var taps = 0;
    Size? canvasMediaSize;
    await tester.pumpWidget(
      MaterialApp(
        home: Plezy3Scale(
          child: Builder(
            builder: (context) {
              canvasMediaSize = MediaQuery.sizeOf(context);
              return Align(
                alignment: Alignment.topLeft,
                child: GestureDetector(
                  key: const Key('box'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                  child: const SizedBox(width: 400, height: 200),
                ),
              );
            },
          ),
        ),
      ),
    );

    expect(canvasMediaSize!.width, closeTo(1920, 0.01));
    final rect = tester.getRect(find.byKey(const Key('box')));
    expect(rect.width, closeTo(250, 0.01), reason: '400 canvas px at 0.625');
    expect(rect.height, closeTo(125, 0.01));
    await tester.tapAt(rect.center);
    expect(taps, 1);
  });

  testWidgets('a self-sized child (the rail) reports its scaled width to its parent', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 675);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const MaterialApp(
        home: Row(
          children: [
            Plezy3Scale(child: SizedBox(key: Key('rail'), width: 96, height: 300)),
            Expanded(child: SizedBox.expand(key: Key('content'))),
          ],
        ),
      ),
    );
    expect(tester.getRect(find.byKey(const Key('content'))).left, closeTo(60, 0.01));
  });

  group('any TV resolution gets the same layout', () {
    setUp(() => TvDetectionService.debugSetAppleTVOverride(true));
    tearDown(() => TvDetectionService.debugSetAppleTVOverride(null));

    for (final (label, size, expected) in [
      ('4K panel reporting 3840x2160 logical', const Size(3840, 2160), 2.0),
      ('720p TV', const Size(1280, 720), 2 / 3),
      ('1080p TV at 1.6x (1200x675)', const Size(1200, 675), 0.625),
      ('4:3 screen fits by width', const Size(1024, 768), 1024 / 1920),
    ]) {
      testWidgets(label, (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        late double scale;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                scale = Plezy3Scale.factorOf(context);
                return const SizedBox();
              },
            ),
          ),
        );
        expect(scale, closeTo(expected, 0.0001));
      });
    }
  });

  testWidgets('a large desktop window is never blown up', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(3840, 2160);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    late double scale;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            scale = Plezy3Scale.factorOf(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(scale, 1.0);
  });

  testWidgets('full-width screens are left unscaled', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      const MaterialApp(
        home: Plezy3Scale(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(key: Key('c'), width: 100, height: 10),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(const Key('c'))).width, 100);
  });
}
