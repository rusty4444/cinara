import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/widgets/screensaver_overlay.dart';

import '../test_helpers/media_items.dart';

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  group('IdleScreensaverController', () {
    test('starts after the timeout only while eligible', () {
      fakeAsync((async) {
        final c = IdleScreensaverController(label: 'test');
        c.updateEligibility(eligible: false, timeout: const Duration(minutes: 2));
        async.elapse(const Duration(minutes: 5));
        expect(c.isActive, isFalse);

        c.updateEligibility(eligible: true, timeout: const Duration(minutes: 2));
        async.elapse(const Duration(minutes: 1, seconds: 59));
        expect(c.isActive, isFalse);
        async.elapse(const Duration(seconds: 1));
        expect(c.isActive, isTrue);
        c.dispose();
      });
    });

    test('a null timeout (Off) never starts', () {
      fakeAsync((async) {
        final c = IdleScreensaverController(label: 'test');
        c.updateEligibility(eligible: true, timeout: null);
        async.elapse(const Duration(hours: 1));
        expect(c.isActive, isFalse);
        expect(c.hasPendingTimer, isFalse);
        c.dispose();
      });
    });

    test('activity restarts the countdown and wakes an active screensaver', () {
      fakeAsync((async) {
        final c = IdleScreensaverController(label: 'test');
        c.updateEligibility(eligible: true, timeout: const Duration(minutes: 5));
        async.elapse(const Duration(minutes: 4));
        c.recordActivity();
        async.elapse(const Duration(minutes: 4));
        expect(c.isActive, isFalse);
        async.elapse(const Duration(minutes: 1));
        expect(c.isActive, isTrue);

        c.recordActivity();
        expect(c.isActive, isFalse);
        expect(c.hasPendingTimer, isTrue);
        c.dispose();
      });
    });

    test('turning ineligible (playing again, route covered) dismisses at once', () {
      fakeAsync((async) {
        final c = IdleScreensaverController(label: 'test');
        c.updateEligibility(eligible: true, timeout: const Duration(minutes: 2));
        async.elapse(const Duration(minutes: 2));
        expect(c.isActive, isTrue);
        c.updateEligibility(eligible: false, timeout: const Duration(minutes: 2));
        expect(c.isActive, isFalse);
        expect(c.hasPendingTimer, isFalse);
        c.dispose();
      });
    });

    test('re-reporting the same eligibility does not restart the countdown', () {
      fakeAsync((async) {
        final c = IdleScreensaverController(label: 'test');
        c.updateEligibility(eligible: true, timeout: const Duration(minutes: 2));
        async.elapse(const Duration(minutes: 1));
        c.updateEligibility(eligible: true, timeout: const Duration(minutes: 2));
        async.elapse(const Duration(minutes: 1));
        expect(c.isActive, isTrue);
        c.dispose();
      });
    });

    test('a system Back while up, or just after waking, is consumed', () {
      var now = DateTime(2026, 12, 14, 22);
      fakeAsync((async) {
        final c = IdleScreensaverController(label: 'test', now: () => now);
        expect(c.consumeSystemBack(), isFalse);
        c.updateEligibility(eligible: true, timeout: const Duration(minutes: 2));
        async.elapse(const Duration(minutes: 2));
        expect(c.consumeSystemBack(), isTrue);
        expect(c.isActive, isFalse);

        // The popRoute for the key that woke it can arrive a beat later.
        now = now.add(const Duration(milliseconds: 300));
        expect(c.consumeSystemBack(), isTrue);
        now = now.add(IdleScreensaverController.wakeBackGrace);
        expect(c.consumeSystemBack(), isFalse);
        c.dispose();
      });
    });
  });

  group('ScreensaverOverlay', () {
    late IdleScreensaverController controller;
    late FocusNode buttonNode;
    late List<String> buttonKeys;

    Future<void> pumpHost(WidgetTester tester) async {
      controller = IdleScreensaverController(label: 'test');
      buttonNode = FocusNode(debugLabel: 'button');
      buttonKeys = [];
      addTearDown(() {
        controller.dispose();
        buttonNode.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            fit: StackFit.expand,
            children: [
              Focus(
                focusNode: buttonNode,
                autofocus: true,
                onKeyEvent: (node, event) {
                  buttonKeys.add('${event.runtimeType}:${event.logicalKey.keyLabel}');
                  return KeyEventResult.handled;
                },
                child: const SizedBox.expand(),
              ),
              ScreensaverOverlay(controller: controller, fadeDuration: const Duration(milliseconds: 100)),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(buttonNode.hasPrimaryFocus, isTrue);
    }

    Future<void> activate(WidgetTester tester) async {
      controller.updateEligibility(eligible: true, timeout: const Duration(minutes: 2));
      await tester.pump(const Duration(minutes: 2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(controller.isActive, isTrue);
    }

    testWidgets('fades in over the screen and takes the remote', (tester) async {
      await pumpHost(tester);
      expect(find.byKey(const ValueKey('screensaver-screen')), findsNothing);

      await activate(tester);
      expect(find.byKey(const ValueKey('screensaver-screen')), findsOneWidget);
      expect(buttonNode.hasPrimaryFocus, isFalse);
      expect(ScreensaverOverlay.isCapturingKeys, isTrue);
    });

    testWidgets('the waking key (down, repeat and up) does not reach the control underneath', (tester) async {
      await pumpHost(tester);
      await activate(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      expect(controller.isActive, isFalse);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(buttonKeys, isEmpty);
      expect(buttonNode.hasPrimaryFocus, isTrue, reason: 'focus goes back where it was');
      expect(ScreensaverOverlay.isCapturingKeys, isFalse);
      expect(find.byKey(const ValueKey('screensaver-screen')), findsNothing);

      // The next press acts normally.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(buttonKeys, ['KeyDownEvent:Arrow Right', 'KeyUpEvent:Arrow Right']);
      // Waking re-arms the idle timer; stop it so the test ends with no timer pending.
      controller.updateEligibility(eligible: false, timeout: null);
    });

    testWidgets('a tap wakes it and hands focus back', (tester) async {
      await pumpHost(tester);
      await activate(tester);

      await tester.tapAt(const Offset(100, 100));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(controller.isActive, isFalse);
      expect(buttonNode.hasPrimaryFocus, isTrue);
      expect(ScreensaverOverlay.isCapturingKeys, isFalse);
      // Waking re-arms the idle timer; stop it so the test ends with no timer pending.
      controller.updateEligibility(eligible: false, timeout: null);
    });

    testWidgets('keys while awake count as activity and keep it from starting', (tester) async {
      await pumpHost(tester);
      controller.updateEligibility(eligible: true, timeout: const Duration(minutes: 2));
      await tester.pump(const Duration(seconds: 90));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(seconds: 90));
      expect(controller.isActive, isFalse);
      expect(buttonKeys, hasLength(2), reason: 'awake keys are not swallowed');
      await tester.pump(const Duration(seconds: 30));
      expect(controller.isActive, isTrue);
    });

    testWidgets('becoming ineligible (playback resumed) drops it and restores focus', (tester) async {
      await pumpHost(tester);
      await activate(tester);
      controller.updateEligibility(eligible: false, timeout: const Duration(minutes: 2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(find.byKey(const ValueKey('screensaver-screen')), findsNothing);
      expect(buttonNode.hasPrimaryFocus, isTrue);
      expect(ScreensaverOverlay.isCapturingKeys, isFalse);
    });

    test('artwork paths prefer backdrops, then the show, then posters, without duplicates', () {
      expect(screensaverArtPathsForItem(null), isEmpty);
      final episode = testMediaItem(
        kind: MediaKind.episode,
        artPath: '/art/ep',
        grandparentArtPath: '/art/show',
        thumbPath: '/thumb/ep',
        grandparentThumbPath: '/art/show',
      );
      expect(screensaverArtPathsForItem(episode), ['/art/ep', '/art/show', '/thumb/ep']);
    });
  });

  group('Bouncing Cinara logo', () {
    test('bounceCoordinate runs 0..range and back', () {
      expect(bounceCoordinate(0, 100), 0);
      expect(bounceCoordinate(40, 100), 40);
      expect(bounceCoordinate(100, 100), 100);
      expect(bounceCoordinate(130, 100), 70);
      expect(bounceCoordinate(200, 100), 0);
      expect(bounceCoordinate(250, 100), 50);
      expect(bounceCoordinate(50, 0), 0);
    });

    testWidgets('moves over time, stays on screen, and shows no clock', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = IdleScreensaverController(label: 'test');
      addTearDown(controller.dispose);
      controller.updateEligibility(eligible: true, timeout: const Duration(minutes: 1));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScreensaverOverlay(
              controller: controller,
              bouncingLogo: true,
              fadeDuration: const Duration(milliseconds: 100),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(minutes: 1));
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.isActive, isTrue);

      final logo = find.byKey(const ValueKey('screensaver-bouncing-logo'));
      expect(logo, findsOneWidget);
      expect(find.byType(BouncingCinaraLogo), findsOneWidget);
      const screen = Rect.fromLTWH(0, 0, 1920, 1080);
      final seen = <Offset>{};
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(seconds: 5));
        final rect = tester.getRect(logo);
        expect(screen.contains(rect.topLeft) && screen.contains(rect.bottomRight - const Offset(0.01, 0.01)), isTrue);
        seen.add(rect.topLeft);
      }
      expect(seen.length, greaterThan(30));
      // Black screen with only the logo: no clock text.
      expect(find.byType(Text), findsNothing);

      controller.recordActivity();
      await tester.pump(const Duration(milliseconds: 300));
      // Waking re-arms the idle timer; stop it so the test ends with no timer pending.
      controller.updateEligibility(eligible: false, timeout: null);
    });
  });
}
