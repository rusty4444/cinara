import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/cinara_logo.dart';

void main() {
  testWidgets('the loading logo animates and settles nowhere (it loops)', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(child: CinaraLoadingLogo(size: 160))));
    expect(find.byType(CinaraLoadingLogo), findsOneWidget);
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(milliseconds: 1800)); // inside the glitch window
    expect(find.byType(ColorFiltered), findsNWidgets(2), reason: 'green and magenta split copies during the glitch');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ColorFiltered), findsNothing);
  });

  testWidgets('reduced motion shows the still logo', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Center(child: CinaraLoadingLogo(size: 160)),
        ),
      ),
    );
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the static logo decodes at display size', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Center(child: CinaraLogo(size: 80))));
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as ResizeImage).width, 80 * tester.view.devicePixelRatio ~/ 1);
  });

  testWidgets('the wordmark replaces the plain app name and reads as "Cinara"', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: const Center(child: CinaraWordmark(height: 40)),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    expect(((image.image as ResizeImage).imageProvider as AssetImage).assetName, kCinaraWordmarkAsset);
    expect(tester.getSize(find.byType(Image)), Size(40 * kCinaraWordmarkAspectRatio, 40));
    expect(find.bySemanticsLabel('Cinara'), findsOneWidget);
    expect(find.byType(DecoratedBox), findsNothing, reason: 'no panel on dark themes');
    semantics.dispose();
  });

  testWidgets('light themes put the wordmark on a dark panel', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        home: const Center(child: CinaraWordmark(height: 40)),
      ),
    );
    final panel = tester.widget<DecoratedBox>(
      find.ancestor(of: find.byType(Image), matching: find.byType(DecoratedBox)).first,
    );
    expect((panel.decoration as BoxDecoration).color!.computeLuminance(), lessThan(0.05));
  });

  // Review frames for the owner: CINARA_FRAMES=1 flutter test test/widgets/cinara_logo_test.dart
  testWidgets('capture animation frames', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 400);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: ColoredBox(
            color: const Color(0xFF0E0E12),
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: const ColoredBox(
                  color: Color(0xFF0E0E12),
                  child: Padding(padding: EdgeInsets.all(40), child: CinaraLoadingLogo(size: 320)),
                ),
              ),
            ),
          ),
        ),
      );
      await precacheImage(const AssetImage(kCinaraLogoAsset), tester.element(find.byType(CinaraLoadingLogo)));
    });
    final dir = Directory('build/cinara_frames')..createSync(recursive: true);
    const fps = 25;
    final frames = CinaraLoadingLogo.cycle.inMilliseconds * fps ~/ 1000;
    for (var i = 0; i < frames; i++) {
      await tester.pump(i == 0 ? Duration.zero : const Duration(milliseconds: 1000 ~/ fps));
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await boundary.toImage();
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${dir.path}/f${i.toString().padLeft(3, '0')}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
  }, skip: Platform.environment['CINARA_FRAMES'] != '1');
}
