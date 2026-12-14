import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/livetv/guide_header_controls.dart';

void main() {
  group('guideNowLineLeft', () {
    final start = DateTime(2026, 12, 14, 18);
    final end = start.add(const Duration(hours: 6));

    double? left(DateTime now, {double scroll = 0}) => guideNowLineLeft(
      now: now,
      gridStart: start,
      gridEnd: end,
      minutesPerSlot: 30,
      slotWidth: 180,
      scrollOffset: scroll,
      channelColumnWidth: 132,
    );

    test('places the line by the second across the programme area', () {
      expect(left(start), 132);
      expect(left(start.add(const Duration(minutes: 30))), 132 + 180);
      // 180px per 30 minutes, so 45 seconds in is 4.5px along.
      expect(left(start.add(const Duration(seconds: 45))), closeTo(132 + 4.5, 1e-9));
    });

    test('follows the horizontal scroll and hides behind the channel column', () {
      final now = start.add(const Duration(hours: 1));
      expect(left(now, scroll: 100), 132 + 360 - 100);
      expect(left(now, scroll: 400), isNull);
    });

    test('is absent outside the loaded window', () {
      expect(left(start.subtract(const Duration(minutes: 1))), isNull);
      expect(left(end), isNull);
    });
  });

  test('header controls need both the slot and the setting', () {
    expect(guideUsesHeaderControls(hasSlot: true, settingEnabled: true), isTrue);
    expect(guideUsesHeaderControls(hasSlot: false, settingEnabled: true), isFalse);
    expect(guideUsesHeaderControls(hasSlot: true, settingEnabled: false), isFalse);
  });

  testWidgets('host renders the published controls, redraws on change and stays out of focus traversal', (
    tester,
  ) async {
    final slot = GuideHeaderControlsSlot();
    final revision = ValueNotifier(0);
    addTearDown(slot.dispose);
    addTearDown(revision.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [GuideHeaderControlsHost(slot: slot)]),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('controls')), findsNothing);

    slot.value = GuideHeaderControls(
      listenable: revision,
      builder: (context) =>
          TextButton(key: const ValueKey('controls'), onPressed: () {}, child: Text('window ${revision.value}')),
    );
    await tester.pump();
    expect(find.text('window 0'), findsOneWidget);
    expect(
      find.ancestor(of: find.byKey(const ValueKey('controls')), matching: find.byType(ExcludeFocus)),
      findsWidgets,
    );

    revision.value = 1;
    await tester.pump();
    expect(find.text('window 1'), findsOneWidget);

    slot.value = null;
    await tester.pump();
    expect(find.byKey(const ValueKey('controls')), findsNothing);
  });
}
