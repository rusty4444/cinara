import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/watchlist_fly_animation.dart';

/// A shell with an optional Watchlist entry on the left and an "add" button
/// on the right, like the sidebar beside a detail page.
Widget _shell({required bool showTarget, bool reduceMotion = false, required void Function(BuildContext) onAdd}) {
  return MaterialApp(
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: Scaffold(
          body: Row(
            children: [
              if (showTarget)
                const SizedBox(
                  width: 72,
                  child: Center(
                    child: WatchlistFlyTarget(child: Icon(Icons.bookmark, key: Key('target'))),
                  ),
                ),
              Expanded(
                child: Center(
                  child: Builder(
                    builder: (buttonContext) => SizedBox(
                      width: 120,
                      height: 180,
                      child: ElevatedButton(
                        key: const Key('add'),
                        onPressed: () => onAdd(buttonContext),
                        child: const Text('Add'),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Finder get _flight => find.byWidgetPredicate((w) => w.runtimeType.toString() == '_WatchlistFlight');

void main() {
  testWidgets('flies into the Watchlist entry when it is visible', (tester) async {
    var launched = false;
    await tester.pumpWidget(_shell(showTarget: true, onAdd: (c) => launched = WatchlistFlyAnimation.launch(c)));

    await tester.tap(find.byKey(const Key('add')));
    await tester.pump();

    expect(launched, isTrue);
    expect(_flight, findsOneWidget);

    // Partway through, the artwork has left the button and is fading in place.
    await tester.pump(kWatchlistFlyDuration ~/ 2);
    expect(_flight, findsOneWidget);

    // Lands, removes itself and pulses the entry.
    await tester.pump(kWatchlistFlyDuration);
    await tester.pump();
    expect(_flight, findsNothing);
    final scale = tester.widget<ScaleTransition>(
      find.ancestor(of: find.byKey(const Key('target')), matching: find.byType(ScaleTransition)).first,
    );
    await tester.pump(kWatchlistPulseDuration ~/ 3);
    expect(scale.scale.value, greaterThan(1.0));
    await tester.pumpAndSettle();
    expect(scale.scale.value, 1.0);
  });

  testWidgets('does nothing when the Watchlist entry is hidden', (tester) async {
    var launched = true;
    await tester.pumpWidget(_shell(showTarget: false, onAdd: (c) => launched = WatchlistFlyAnimation.launch(c)));

    await tester.tap(find.byKey(const Key('add')));
    await tester.pump();

    expect(launched, isFalse);
    expect(_flight, findsNothing);
  });

  testWidgets('does nothing when reduced motion is on', (tester) async {
    var launched = true;
    await tester.pumpWidget(
      _shell(showTarget: true, reduceMotion: true, onAdd: (c) => launched = WatchlistFlyAnimation.launch(c)),
    );

    await tester.tap(find.byKey(const Key('add')));
    await tester.pump();

    expect(launched, isFalse);
    expect(_flight, findsNothing);
  });

  testWidgets('the add runs straight away and is never held up by the flight', (tester) async {
    var addCalls = 0;
    var addFinished = false;
    await tester.pumpWidget(
      _shell(
        showTarget: true,
        onAdd: (c) {
          WatchlistFlyAnimation.alongside(c, () async {
            addCalls++;
            addFinished = true;
          });
        },
      ),
    );

    await tester.tap(find.byKey(const Key('add')));
    // Before any animation frame has run, the add has already happened.
    expect(addCalls, 1);
    await tester.pump();
    expect(addFinished, isTrue);
    expect(_flight, findsOneWidget);
    await tester.pumpAndSettle();
    expect(_flight, findsNothing);
    expect(addCalls, 1);
  });

  testWidgets('skips the flight when the source has no size', (tester) async {
    var launched = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const WatchlistFlyTarget(child: Icon(Icons.bookmark)),
              Builder(
                builder: (c) => SizedBox.shrink(
                  child: Builder(
                    builder: (inner) {
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => launched = WatchlistFlyAnimation.launch(inner),
                      );
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(launched, isFalse);
  });

  testWidgets('flies the poster already on screen, not a placeholder', (tester) async {
    final poster = await tester.runAsync(() => createTestImage(width: 40, height: 60));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const SizedBox(
                width: 72,
                child: Center(child: WatchlistFlyTarget(child: Icon(Icons.bookmark))),
              ),
              Expanded(
                child: Center(
                  child: Builder(
                    builder: (cardContext) => GestureDetector(
                      key: const Key('card'),
                      onTap: () => WatchlistFlyAnimation.launch(cardContext),
                      child: SizedBox(
                        width: 120,
                        height: 180,
                        child: RawImage(image: poster, fit: BoxFit.cover),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('card')));
    await tester.pump();

    final flying = find.descendant(of: _flight, matching: find.byType(RawImage));
    expect(flying, findsOneWidget);
    expect(tester.widget<RawImage>(flying).image!.isCloneOf(poster!), isTrue);
    await tester.pumpAndSettle();
    expect(_flight, findsNothing);
  });
}
