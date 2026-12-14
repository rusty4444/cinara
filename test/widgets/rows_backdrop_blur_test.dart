import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/rows_backdrop_blur.dart';

void main() {
  group('shouldBlurRowsBackdrop', () {
    test('follows the setting', () {
      expect(shouldBlurRowsBackdrop(settingEnabled: true, reducedPerformance: false), isTrue);
      expect(shouldBlurRowsBackdrop(settingEnabled: false, reducedPerformance: false), isFalse);
    });

    test('is skipped on the reduced performance tier', () {
      expect(shouldBlurRowsBackdrop(settingEnabled: true, reducedPerformance: true), isFalse);
    });
  });

  group('rowsBlurBands', () {
    test('ramps the blur in above the rows, then blurs to the bottom', () {
      final bands = rowsBlurBands(top: 300, feather: 48, sigma: 20);
      expect(bands, hasLength(4));
      expect(bands.first.top, 252);
      for (var i = 1; i < bands.length; i++) {
        expect(bands[i].sigma, greaterThan(bands[i - 1].sigma));
      }
      expect(bands[2].top + bands[2].height, closeTo(300, 1e-9));
      expect(bands.last.top, 300);
      expect(bands.last.height, double.infinity);
      expect(bands.last.sigma, 20);
    });

    test('no feather leaves just the main band', () {
      final bands = rowsBlurBands(top: 120, feather: 0, sigma: 10);
      expect(bands, hasLength(1));
      expect(bands.single.top, 120);
    });
  });

  testWidgets('RowsBackdropBlur blurs only below its top edge and ignores pointers', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 800,
            height: 450,
            child: Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: Colors.blue)),
                Positioned.fill(child: RowsBackdropBlur(top: 300, feather: 30)),
              ],
            ),
          ),
        ),
      ),
    );

    final filters = find.byType(BackdropFilter);
    expect(filters, findsNWidgets(4));
    final mainBand = tester.getRect(filters.last);
    expect(mainBand.top, 300);
    expect(mainBand.bottom, 450);
    expect(tester.getRect(filters.first).top, 270);
    expect(find.descendant(of: find.byType(RowsBackdropBlur), matching: find.byType(IgnorePointer)), findsWidgets);
  });
}
