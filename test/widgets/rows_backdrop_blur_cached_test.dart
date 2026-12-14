import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/rows_backdrop_blur.dart';

/// Sharp, high-contrast stand-in for spotlight artwork.
class _Checker extends CustomPainter {
  const _Checker();

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 20.0;
    for (var y = 0.0; y < size.height; y += cell) {
      for (var x = 0.0; x < size.width; x += cell) {
        final on = ((x + y) / cell).round().isEven;
        canvas.drawRect(
          Rect.fromLTWH(x, y, cell, cell),
          Paint()..color = on ? Color.lerp(Colors.red, Colors.blue, x / size.width)! : Colors.yellow,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Checker oldDelegate) => false;
}

const _size = Size(400, 240);
const _top = 140.0;
const _artwork = CustomPaint(painter: _Checker(), size: _size);

Future<ByteData> _render(WidgetTester tester, Widget overlayStack) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: key,
          child: SizedBox.fromSize(size: _size, child: overlayStack),
        ),
      ),
    ),
  );
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!;
  }))!;
}

/// Mean absolute channel difference over rows [fromY, toY).
double _meanDiff(ByteData a, ByteData b, int fromY, int toY) {
  final width = _size.width.toInt();
  var total = 0;
  var count = 0;
  for (var y = fromY; y < toY; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      for (var c = 0; c < 3; c++) {
        total += (a.getUint8(i + c) - b.getUint8(i + c)).abs();
        count++;
      }
    }
  }
  return total / count;
}

void main() {
  testWidgets('cached rows blur matches the live backdrop blur', (tester) async {
    final sharp = await _render(tester, const Stack(fit: StackFit.expand, children: [_artwork]));
    final live = await _render(
      tester,
      const Stack(
        fit: StackFit.expand,
        children: [
          _artwork,
          RowsBackdropBlur(top: _top, sigma: 12, feather: 30),
        ],
      ),
    );
    final cached = await _render(
      tester,
      const Stack(
        fit: StackFit.expand,
        children: [
          _artwork,
          CachedRowsBlur(top: _top, sigma: 12, feather: 30, artwork: _artwork),
        ],
      ),
    );

    // Above the feather both are untouched artwork.
    expect(_meanDiff(cached, sharp, 0, 100), 0);
    // In the rows region the cached copy is blurred (far from the sharp
    // artwork) and matches the live backdrop filter closely.
    final blurredVsSharp = _meanDiff(cached, sharp, _top.toInt(), _size.height.toInt());
    final cachedVsLive = _meanDiff(cached, live, _top.toInt(), _size.height.toInt());
    final featherVsLive = _meanDiff(cached, live, (_top - 30).toInt(), _top.toInt());
    expect(blurredVsSharp, greaterThan(40));
    expect(cachedVsLive, lessThan(blurredVsSharp / 10));
    expect(featherVsLive, lessThan(blurredVsSharp / 10));
  });

  testWidgets('cached rows blur uses no backdrop filter and isolates each band', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 400,
          height: 240,
          child: CachedRowsBlur(top: _top, feather: 30, artwork: _artwork),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ImageFiltered), findsNWidgets(4));
    for (final element in find.byType(ImageFiltered).evaluate()) {
      expect(
        element.findAncestorWidgetOfExactType<RepaintBoundary>(),
        isNotNull,
        reason: 'each band must keep its own layer so the blur is reused between frames',
      );
    }
    expect(find.descendant(of: find.byType(CachedRowsBlur), matching: find.byType(IgnorePointer)), findsWidgets);
  });

  test('band clipper covers its strip and runs to the bottom when open-ended', () {
    const size = Size(100, 200);
    expect(const RowsBlurBandClipper(top: 20, height: 30).getClip(size), const Rect.fromLTRB(0, 20, 100, 50));
    expect(
      const RowsBlurBandClipper(top: 150, height: double.infinity).getClip(size),
      const Rect.fromLTRB(0, 150, 100, 200),
    );
    expect(const RowsBlurBandClipper(top: -10, height: 20).getClip(size), const Rect.fromLTRB(0, 0, 100, 10));
    expect(
      const RowsBlurBandClipper(top: 20, height: 30, overscan: 15).getClip(size),
      const Rect.fromLTRB(0, 5, 100, 65),
    );
  });
}
