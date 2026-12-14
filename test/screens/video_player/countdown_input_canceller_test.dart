import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/screens/video_player/countdown_input_canceller.dart';

void main() {
  testWidgets('the first key press reports once and is not consumed', (tester) async {
    var fired = 0;
    final keysSeen = <LogicalKeyboardKey>[];
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Focus(
          focusNode: focusNode,
          autofocus: true,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent) keysSeen.add(event.logicalKey);
            return KeyEventResult.handled;
          },
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();

    final canceller = CountdownInputCanceller(onInput: () => fired++);
    addTearDown(canceller.dispose);
    canceller.arm();
    expect(canceller.armed, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(fired, 1);
    expect(canceller.armed, isFalse);
    expect(keysSeen, [LogicalKeyboardKey.arrowLeft], reason: 'the press still reaches the focused control');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(fired, 1, reason: 'one report per arm');
  });

  testWidgets('a tap reports', (tester) async {
    var fired = 0;
    await tester.pumpWidget(const MaterialApp(home: SizedBox.expand()));
    final canceller = CountdownInputCanceller(onInput: () => fired++);
    addTearDown(canceller.dispose);
    canceller.arm();
    await tester.tapAt(const Offset(10, 10));
    expect(fired, 1);
  });

  testWidgets('disarm stops listening', (tester) async {
    var fired = 0;
    await tester.pumpWidget(const MaterialApp(home: SizedBox.expand()));
    final canceller = CountdownInputCanceller(onInput: () => fired++);
    canceller.arm();
    canceller.disarm();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.tapAt(const Offset(10, 10));
    expect(fired, 0);
  });
}
