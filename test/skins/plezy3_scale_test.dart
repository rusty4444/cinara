import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/skins/plezy3/plezy3_scale.dart';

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
