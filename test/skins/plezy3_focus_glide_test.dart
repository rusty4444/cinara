import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/skins/plezy3/widgets/plezy3_focusable.dart';

/// A column of 12 self-scrolling Plezy 3 controls, each 150 px in a 200 px
/// viewport, so the next one down is always partly below the edge (a Down
/// move into the next shelf).
Widget _row(ScrollController controller, {FocusTraversalPolicy? policy}) {
  return MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: 200,
        child: FocusTraversalGroup(
          policy: policy,
          child: ListView.separated(
            controller: controller,
            itemCount: 12,
            separatorBuilder: (_, _) => const SizedBox(height: 20),
            itemBuilder: (context, index) => SizedBox(
              height: 150,
              child: Plezy3Focusable(
                autofocus: index == 0,
                builder: (context, focused) => ColoredBox(color: focused ? Colors.white : Colors.grey),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Presses Down until the list has to scroll; returns the offset seen in the
/// first frame after that press and the offset once settled.
Future<(double before, double firstFrame, double settled)> _stepPastEdge(
  WidgetTester tester,
  ScrollController c,
) async {
  for (var i = 0; i < 6; i++) {
    final before = c.offset;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final firstFrame = c.offset;
    await tester.pumpAndSettle();
    if (c.offset > before + 1) return (before, firstFrame, c.offset);
  }
  fail('row never scrolled');
}

void main() {
  testWidgets('skin traversal glides into view without snapping first', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_row(controller, policy: Plezy3Focusable.traversalPolicy()));
    await tester.pump();

    final (before, firstFrame, settled) = await _stepPastEdge(tester, controller);
    expect(settled, greaterThan(before));
    // The first frame starts the glide from where the row was; it must not
    // already be most of the way there (the old zero-length ensureVisible).
    expect(firstFrame - before, lessThan((settled - before) * 0.5));
  });

  testWidgets('default traversal snaps before the glide (the behaviour replaced)', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_row(controller));
    await tester.pump();

    final (before, firstFrame, settled) = await _stepPastEdge(tester, controller);
    expect(settled, greaterThan(before));
    expect(firstFrame - before, greaterThan(0));
  });

  testWidgets('non self-scrolling controls keep the default scroll into view', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            height: 100,
            child: ListView(
              controller: controller,
              children: [
                const SizedBox(height: 200),
                Focus(focusNode: node, child: const SizedBox(height: 50)),
              ],
            ),
          ),
        ),
      ),
    );
    Plezy3Focusable.requestFocusCallback(node);
    await tester.pump();
    expect(node.hasFocus, isTrue);
    expect(controller.offset, greaterThan(0));
  });
}
