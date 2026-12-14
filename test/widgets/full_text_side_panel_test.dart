import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/collapsible_text.dart';
import 'package:plezy/widgets/full_text_side_panel.dart';
import 'package:plezy/widgets/overlay_sheet.dart';

final _longText = List.filled(60, 'A long overview sentence that keeps going so the panel has to scroll.').join(' ');

void main() {
  setUpAll(() => LocaleSettings.setLocaleSync(AppLocale.en));

  setUp(() => TvDetectionService.debugSetAppleTVOverride(true));
  tearDown(() => TvDetectionService.debugSetAppleTVOverride(null));

  Future<FocusNode> pumpOverview(WidgetTester tester, {bool withHost = true}) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final focusNode = FocusNode(debugLabel: 'overview');
    addTearDown(focusNode.dispose);

    Widget body = Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          child: CollapsibleText(
            text: _longText,
            maxLines: 2,
            focusNode: focusNode,
            skipTraversal: false,
            panelTitle: 'The Artist',
          ),
        ),
      ),
    );
    if (withHost) body = OverlaySheetHost(child: body);
    await tester.pumpWidget(MaterialApp(home: body));
    focusNode.requestFocus();
    await tester.pump();
    return focusNode;
  }

  testWidgets('on TV, OK on a truncated overview opens the right side panel', (tester) async {
    final focusNode = await pumpOverview(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    final panel = find.byType(FullTextPanel);
    expect(panel, findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('The Artist')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text(_longText)), findsOneWidget);

    // A full-height column against the right edge.
    final rect = tester.getRect(panel);
    expect(rect.right, closeTo(1920, 0.5));
    expect(rect.height, closeTo(1080, 0.5));
    expect(rect.width, lessThan(1920 * 0.5));

    // Down scrolls the text instead of moving focus out of the panel.
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: find.byKey(const ValueKey('full_text_panel_scroll')), matching: find.byType(Scrollable)),
    );
    expect(scrollable.position.pixels, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, greaterThan(0));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, 0);

    // Back closes it and focus returns to the overview.
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pumpAndSettle();
    expect(find.byType(FullTextPanel), findsNothing);
    expect(FocusManager.instance.primaryFocus, focusNode);
  });

  testWidgets('without a sheet host the panel still opens and closes with Back', (tester) async {
    final focusNode = await pumpOverview(tester, withHost: false);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(FullTextPanel), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(FullTextPanel), findsNothing);
    expect(FocusManager.instance.primaryFocus, focusNode);
  });

  testWidgets('off TV the overview still expands inline', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(null);
    await pumpOverview(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(FullTextPanel), findsNothing);
  });

  test('side panel width stays a readable column', () {
    expect(tvSidePanelConstraints(const Size(1920, 1080)).maxWidth, 760);
    expect(tvSidePanelConstraints(const Size(1280, 720)).maxWidth, 512);
    expect(tvSidePanelConstraints(const Size(800, 600)).maxWidth, 360);
  });
}
