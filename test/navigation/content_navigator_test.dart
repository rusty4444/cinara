import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/focus/key_event_utils.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/navigation/content_navigator.dart';
import 'package:plezy/navigation/profile_navigation_scope.dart';
import 'package:plezy/providers/download_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/hub_detail_screen.dart';
import 'package:plezy/screens/main_screen.dart' show MainScreenBackStep, mainScreenBackStep;
import 'package:plezy/screens/media_detail_screen.dart';
import 'package:plezy/services/download_manager_service.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/dialogs.dart';
import 'package:plezy/utils/video_player_navigation.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:provider/provider.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';

/// These tests drive [ContentNavigator] inside a stand-in for MainScreen's
/// side-navigation layout ([_SideNavShell]): a rail on the left, the content
/// navigator beside it, both on a real profile-session navigator. The shell's
/// glue mirrors MainScreen's (Back via [mainScreenBackStep], rail selection
/// via [ContentNavigatorState.popToRoot], cover forwarding via RouteAware), so
/// the behaviour checked here is the one MainScreen wires up.
const _window = Size(1280, 720);
const _railWidth = 80.0;
const _contentWidth = 1200.0;

final _railHomeKey = GlobalKey(debugLabel: 'rail-home');
final _railLibraryKey = GlobalKey(debugLabel: 'rail-library');

void main() {
  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  test('pages unwind before the rail, Home and exit chain', () {
    expect(mainScreenBackStep(contentCanPop: true, isSidebarFocused: false), MainScreenBackStep.popContent);
    expect(mainScreenBackStep(contentCanPop: true, isSidebarFocused: true), MainScreenBackStep.popContent);
    expect(mainScreenBackStep(contentCanPop: false, isSidebarFocused: false), MainScreenBackStep.focusSidebar);
    expect(mainScreenBackStep(contentCanPop: false, isSidebarFocused: true), MainScreenBackStep.mainBack);
  });

  test('content-area media query takes the area size and drops the rail-side insets', () {
    const window = MediaQueryData(
      size: _window,
      padding: EdgeInsets.fromLTRB(48, 20, 32, 10),
      viewPadding: EdgeInsets.fromLTRB(48, 20, 32, 10),
      viewInsets: EdgeInsets.only(left: 5, bottom: 300),
    );
    final content = contentAreaMediaQuery(window, const Size(_contentWidth, 720));
    expect(content.size, const Size(_contentWidth, 720));
    expect(content.padding, const EdgeInsets.fromLTRB(0, 20, 32, 10));
    expect(content.viewPadding, const EdgeInsets.fromLTRB(0, 20, 32, 10));
    expect(content.viewInsets, const EdgeInsets.only(bottom: 300));
  });

  testWidgets('a View all screen pushed from a tab keeps the side rail visible', (tester) async {
    final harness = await _Harness.pump(tester);

    await tester.tap(find.text('Open view all'));
    await tester.pumpAndSettle();

    expect(find.byType(HubDetailScreen), findsOneWidget);
    expect(find.text('Home tab'), findsNothing, reason: 'the tab is covered');
    _expectRailVisible();

    // Laid out in, and measuring, the content area beside the rail.
    final hubRect = tester.getRect(find.byType(HubDetailScreen));
    expect(hubRect.left, _railWidth);
    expect(hubRect.width, _contentWidth);
    expect(MediaQuery.sizeOf(tester.element(find.byType(HubDetailScreen))).width, _contentWidth);
    // It lives on the content navigator, not the profile-session one.
    final hubRoute = ModalRoute.of(tester.element(find.byType(HubDetailScreen)))!;
    expect(hubRoute.navigator, same(harness.content.navigator));
    expect(harness.content.hasPushedPage, isTrue);
  });

  testWidgets('a media detail page pushed from a tab keeps the side rail visible', (tester) async {
    final harness = await _Harness.pump(tester, withDownloads: true);

    await tester.tap(find.text('Open details'));
    await tester.pump();
    // The page transition, then the detail's own entrance; the page keeps a
    // loading animation going, so no pumpAndSettle.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(MediaDetailScreen), findsOneWidget);
    _expectRailVisible();
    final detailRect = tester.getRect(find.byType(MediaDetailScreen));
    expect(detailRect.left, _railWidth);
    expect(detailRect.width, _contentWidth);
    expect(ModalRoute.of(tester.element(find.byType(MediaDetailScreen)))!.navigator, same(harness.content.navigator));
  });

  testWidgets('the video player covers the whole window, rail included', (tester) async {
    final harness = await _Harness.pump(tester);
    await harness.openPage(tester);

    final pageContext = tester.element(find.byType(_TestPage));
    final navigator = fullScreenNavigatorOf(pageContext);
    expect(navigator, same(harness.profileKey.currentState));
    VideoPlayerRoute(builder: (_) => const SizedBox.expand(key: ValueKey('player'))).push(navigator);
    await tester.pump();
    await tester.pump();

    expect(tester.getRect(find.byKey(const ValueKey('player'))), Offset.zero & _window);
    expect(find.byKey(_railHomeKey), findsNothing, reason: 'the rail is under the player');
    expect(ModalRoute.of(tester.element(find.byKey(const ValueKey('player'))))!.settings.name, kVideoPlayerRouteName);

    harness.profileKey.currentState!.pop();
    await tester.pumpAndSettle();
    _expectRailVisible();
    expect(find.byType(_TestPage), findsOneWidget, reason: 'the page beside the rail is still there');
  });

  testWidgets('a page beside the rail hears full-window covers through its route observer', (tester) async {
    final harness = await _Harness.pump(tester);
    await harness.openPage(tester);
    final page = tester.state<_TestPageState>(find.byType(_TestPage));
    expect(page.events, isEmpty);

    VideoPlayerRoute(
      builder: (_) => const SizedBox.expand(),
    ).push(fullScreenNavigatorOf(tester.element(find.byType(_TestPage))));
    await tester.pump();
    await tester.pump();
    expect(page.events, ['didPushNext']);

    harness.profileKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(page.events, ['didPushNext', 'didPopNext']);

    // A page pushed over it on the content navigator is reported as usual.
    Navigator.of(tester.element(find.byType(_TestPage))).push(_pageRoute(title: 'Second'));
    await tester.pumpAndSettle();
    expect(page.events, ['didPushNext', 'didPopNext', 'didPushNext']);
  });

  testWidgets('Back pops the pushed page before MainScreen switches tab or focuses the rail', (tester) async {
    final harness = await _Harness.pump(tester);
    await harness.openPage(tester);
    expect(find.byType(_TestPage), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(_TestPage), findsNothing);
    expect(find.text('Home tab'), findsOneWidget);
    expect(harness.probe.railFocusRequests, 0);
    expect(harness.probe.mainBacks, 0);
    expect(harness.content.canPop, isFalse);
    // Focus is back on the control that opened the page.
    expect(FocusManager.instance.primaryFocus, same(harness.nodes.openPage));

    // At the tab root, Back resumes MainScreen's own chain.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(harness.probe.railFocusRequests, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(harness.probe.mainBacks, 1);
  });

  testWidgets('a page that handles Back itself is popped once, not twice', (tester) async {
    final harness = await _Harness.pump(tester);
    await harness.openPage(tester);
    Navigator.of(tester.element(find.byType(_TestPage))).push(_pageRoute(title: 'Second', handlesBack: true));
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text('Second'), findsNothing);
    expect(find.text('First'), findsOneWidget);
    expect(harness.probe.mainBacks, 0);
  });

  testWidgets('Back with the rail focused pops the page and returns focus to the content', (tester) async {
    final harness = await _Harness.pump(tester);
    await harness.openPage(tester);

    // From the page's left edge, D-pad left reaches the rail.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(harness.probe.railFocusRequests, 1);
    expect(FocusManager.instance.primaryFocus, same(harness.nodes.railHome));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(_TestPage), findsNothing);
    expect(harness.probe.mainBacks, 0);
    expect(harness.shell.railFocused, isFalse);
    expect(FocusManager.instance.primaryFocus, same(harness.nodes.openPage));
  });

  testWidgets('choosing a rail destination while a page is pushed returns to the tab root', (tester) async {
    final harness = await _Harness.pump(tester);
    await harness.openPage(tester);
    Navigator.of(tester.element(find.byType(_TestPage))).push(_pageRoute(title: 'Second'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_railLibraryKey));
    await tester.pumpAndSettle();

    expect(find.byType(_TestPage), findsNothing);
    expect(find.text('Library tab'), findsOneWidget);
    expect(harness.content.canPop, isFalse);
    _expectRailVisible();
    expect(
      FocusManager.instance.primaryFocus,
      same(harness.nodes.libraryContent),
      reason: 'the newly selected tab takes focus, not the one the pages covered',
    );

    // Re-selecting the current tab over a page goes back to that tab's root.
    await tester.tap(find.byKey(_railHomeKey));
    await tester.pumpAndSettle();
    await harness.openPage(tester);
    await tester.tap(find.byKey(_railHomeKey));
    await tester.pumpAndSettle();
    expect(find.byType(_TestPage), findsNothing);
    expect(find.text('Home tab'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(harness.nodes.openPage));
  });

  testWidgets('D-pad left moves within a page first, then to the rail; right returns to the page', (tester) async {
    final harness = await _Harness.pump(tester);
    await harness.openPage(tester);
    final page = tester.state<_TestPageState>(find.byType(_TestPage));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(page.rightNode));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(page.leftNode));
    expect(harness.probe.railFocusRequests, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, same(harness.nodes.railHome));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, same(page.leftNode));
    expect(find.byType(_TestPage), findsOneWidget);
  });

  testWidgets('D-pad left stays in a focused text field', (tester) async {
    final harness = await _Harness.pump(tester);
    await harness.openPage(tester);
    final page = tester.state<_TestPageState>(find.byType(_TestPage));
    page.fieldNode.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(harness.probe.railFocusRequests, 0);
    expect(FocusManager.instance.primaryFocus, same(page.fieldNode));
  });

  testWidgets('a dialog from a page beside the rail opens over the rail', (tester) async {
    final harness = await _Harness.pump(tester);
    await harness.openPage(tester);

    showScopedDialog<void>(
      context: tester.element(find.byType(_TestPage)),
      builder: (_) => const AlertDialog(content: Text('Dialog body')),
    );
    await tester.pumpAndSettle();

    final dialogRoute = ModalRoute.of(tester.element(find.text('Dialog body')))!;
    expect(dialogRoute.navigator, same(harness.profileKey.currentState));

    // Its barrier spans the rail: a tap there dismisses the dialog instead of
    // switching tab.
    await tester.tapAt(const Offset(_railWidth / 2, 360));
    await tester.pumpAndSettle();
    expect(find.text('Dialog body'), findsNothing);
    expect(find.byType(_TestPage), findsOneWidget);
    expect(find.text('Library tab'), findsNothing);
  });

  testWidgets('a sheet in a page beside the rail dims and disables the rail', (tester) async {
    final harness = await _Harness.pump(tester);
    await harness.openPage(tester);

    await tester.tap(find.text('Show sheet'));
    await tester.pumpAndSettle();
    expect(find.text('Sheet body'), findsOneWidget);
    expect(harness.shell.sheetActivity.hasOpenSheet, isTrue);
    final scrim = find.descendant(of: find.byType(SideRailSheetScrim), matching: find.byType(AnimatedOpacity));
    expect(tester.widget<AnimatedOpacity>(scrim).opacity, 1);

    // A tap on the dimmed rail dismisses the sheet, like its barrier would,
    // and does not select a destination.
    await tester.tap(find.byKey(_railLibraryKey), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Sheet body'), findsNothing);
    expect(find.text('Library tab'), findsNothing);
    expect(find.byType(_TestPage), findsOneWidget);
    expect(harness.shell.sheetActivity.hasOpenSheet, isFalse);
    expect(tester.widget<AnimatedOpacity>(scrim).opacity, 0);
  });

  testWidgets('navigator helpers resolve the content, modal and full-window navigators', (tester) async {
    final harness = await _Harness.pump(tester);
    final tabContext = tester.element(find.text('Home tab'));

    expect(pageNavigatorOf(tabContext), same(harness.content.navigator));
    expect(Navigator.of(tabContext), same(harness.content.navigator));
    expect(modalNavigatorOf(tabContext), same(harness.profileKey.currentState));
    expect(fullScreenNavigatorOf(tabContext), same(harness.profileKey.currentState));
    // The tabs keep measuring the window.
    expect(MediaQuery.sizeOf(tabContext), _window);

    final railContext = tester.element(find.byKey(_railHomeKey));
    expect(pageNavigatorOf(railContext), same(harness.profileKey.currentState));
    expect(modalNavigatorOf(railContext), same(harness.profileKey.currentState));
  });
}

void _expectRailVisible() {
  expect(find.byKey(_railHomeKey).hitTestable(), findsOneWidget);
  expect(find.byKey(_railLibraryKey).hitTestable(), findsOneWidget);
}

Route<void> _pageRoute({required String title, bool handlesBack = false}) {
  return MaterialPageRoute<void>(
    builder: (_) => _TestPage(title: title, handlesBack: handlesBack),
  );
}

class _ShellProbe {
  int railFocusRequests = 0;
  int mainBacks = 0;
}

class _FocusNodes {
  final openPage = FocusNode(debugLabel: 'open-page');
  final libraryContent = FocusNode(debugLabel: 'library-content');
  final railHome = FocusNode(debugLabel: 'rail-home');
  final railLibrary = FocusNode(debugLabel: 'rail-library');

  void dispose() {
    openPage.dispose();
    libraryContent.dispose();
    railHome.dispose();
    railLibrary.dispose();
  }
}

class _Harness {
  _Harness(this.tester, this.profileKey, this.probe, this.nodes);

  final WidgetTester tester;
  final GlobalKey<NavigatorState> profileKey;
  final _ShellProbe probe;
  final _FocusNodes nodes;

  _SideNavShellState get shell => tester.state<_SideNavShellState>(find.byType(_SideNavShell));
  ContentNavigatorState get content => shell.contentKey.currentState!;

  static Future<_Harness> pump(WidgetTester tester, {bool withDownloads = false}) async {
    await SettingsService.getInstance();
    DownloadProvider? downloads;
    if (withDownloads) {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final downloadManager = DownloadManagerService(
        database: database,
        storageService: DownloadStorageService.instance,
        clientResolver: (serverId, {clientScopeId}) => null,
      )..recoveryFuture = Future<void>.value();
      final provider = DownloadProvider.forTesting(downloadManager: downloadManager, database: database);
      await tester.runAsync(provider.ensureInitialized);
      downloads = provider;
      addTearDown(() async {
        provider.dispose();
        downloadManager.dispose();
        await database.close();
      });
    }
    tester.view.physicalSize = _window;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final provider = testMultiServer().provider;
    final profileKey = GlobalKey<NavigatorState>(debugLabel: 'profile');
    final profileObserver = RouteObserver<PageRoute<dynamic>>();
    final probe = _ShellProbe();
    final nodes = _FocusNodes();
    addTearDown(nodes.dispose);

    Widget withProviders(Widget child) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<MultiServerProvider>.value(value: provider),
          if (downloads != null) ChangeNotifierProvider<DownloadProvider>.value(value: downloads),
        ],
        child: child,
      );
    }

    await tester.pumpWidget(
      TranslationProvider(
        child: withProviders(
          InputModeTracker(
            child: MaterialApp(
              theme: monoTheme(MonoPalette.dark),
              home: ProfileNavigationScope(
                navigatorKey: profileKey,
                routeObserver: profileObserver,
                mainScaffoldMessengerKey: GlobalKey<ScaffoldMessengerState>(),
                child: Navigator(
                  key: profileKey,
                  observers: [profileObserver],
                  onGenerateRoute: (settings) => MaterialPageRoute<void>(
                    settings: settings,
                    builder: (_) => _SideNavShell(probe: probe, nodes: nodes),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return _Harness(tester, profileKey, probe, nodes);
  }

  /// Focuses the tab's "Open page" control and activates it with the keyboard,
  /// as a D-pad user would.
  Future<void> openPage(WidgetTester tester) async {
    nodes.openPage.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(_TestPage), findsOneWidget);
  }
}

enum _Tab { home, library }

/// Stand-in for MainScreen's side-navigation layout.
class _SideNavShell extends StatefulWidget {
  const _SideNavShell({required this.probe, required this.nodes});

  final _ShellProbe probe;
  final _FocusNodes nodes;

  @override
  State<_SideNavShell> createState() => _SideNavShellState();
}

class _SideNavShellState extends State<_SideNavShell> with RouteAware {
  final contentKey = GlobalKey<ContentNavigatorState>();
  final contentScope = FocusScopeNode(debugLabel: 'content');
  final railScope = FocusScopeNode(debugLabel: 'rail');
  final sheetActivity = OverlaySheetActivity();
  _Tab tab = _Tab.home;
  bool railFocused = false;
  RouteObserver<PageRoute<dynamic>>? _observer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final observer = ProfileNavigationScope.of(context).routeObserver;
    if (observer == _observer) return;
    _observer?.unsubscribe(this);
    _observer = observer..subscribe(this, ModalRoute.of(context)! as PageRoute<dynamic>);
  }

  @override
  void dispose() {
    _observer?.unsubscribe(this);
    contentScope.dispose();
    railScope.dispose();
    sheetActivity.dispose();
    super.dispose();
  }

  // MainScreen.didPushNext / didPopNext forward covers the same way.
  @override
  void didPushNext() => contentKey.currentState?.setCoveredFromOutside(true);

  @override
  void didPopNext() => contentKey.currentState?.setCoveredFromOutside(false);

  void focusRail() {
    widget.probe.railFocusRequests++;
    setState(() => railFocused = true);
    widget.nodes.railHome.requestFocus();
  }

  // Mirrors MainScreen._focusContent.
  void focusContent({bool restorePreviousFocus = true}) {
    setState(() => railFocused = false);
    if (restorePreviousFocus) contentScope.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final content = contentKey.currentState;
      if (content != null && content.hasPushedPage) {
        content.focusTopRoute();
        return;
      }
      if (restorePreviousFocus && contentScope.focusedChild != null) return;
      (tab == _Tab.home ? widget.nodes.openPage : widget.nodes.libraryContent).requestFocus();
    });
  }

  // Mirrors MainScreen's onDestinationSelected + _selectTab.
  void select(_Tab next) {
    final sameTab = next == tab;
    contentKey.currentState!.popToRoot(restoreRootFocus: sameTab);
    setState(() => tab = next);
    focusContent(restorePreviousFocus: sameTab);
  }

  // Mirrors MainScreen._handleBackKey.
  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    final content = contentKey.currentState!;
    switch (mainScreenBackStep(contentCanPop: content.canPop, isSidebarFocused: railFocused)) {
      case MainScreenBackStep.popContent:
        return handleBackKeyAction(event, () {
          final refocus = railFocused;
          content.popForBack();
          if (refocus) WidgetsBinding.instance.addPostFrameCallback((_) => focusContent());
        });
      case MainScreenBackStep.focusSidebar:
        return handleBackKeyAction(event, focusRail);
      case MainScreenBackStep.mainBack:
        return handleBackKeyAction(event, () => widget.probe.mainBacks++);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      onKeyEvent: _handleKey,
      child: Stack(
        children: [
          Positioned(
            left: _railWidth,
            top: 0,
            bottom: 0,
            width: _contentWidth,
            child: FocusScope(
              node: contentScope,
              child: ContentNavigator(
                key: contentKey,
                onFocusSidebar: focusRail,
                sheetActivity: sheetActivity,
                child: IndexedStack(
                  index: tab.index,
                  children: [
                    _HomeTab(openPageNode: widget.nodes.openPage),
                    _LibraryTab(contentNode: widget.nodes.libraryContent),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: _railWidth,
            child: SideRailSheetScrim(
              activity: sheetActivity,
              child: FocusScope(
                node: railScope,
                child: Focus(
                  onKeyEvent: (node, event) {
                    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowRight) {
                      focusContent();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: Material(
                    child: Column(
                      children: [
                        TextButton(
                          key: _railHomeKey,
                          focusNode: widget.nodes.railHome,
                          onPressed: () => select(_Tab.home),
                          child: const Text('Home'),
                        ),
                        TextButton(
                          key: _railLibraryKey,
                          focusNode: widget.nodes.railLibrary,
                          onPressed: () => select(_Tab.library),
                          child: const Text('Library'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeTab extends StatelessWidget {
  const _HomeTab({required this.openPageNode});

  final FocusNode openPageNode;

  @override
  Widget build(BuildContext context) {
    return Material(
      child: Column(
        children: [
          const Text('Home tab'),
          TextButton(
            focusNode: openPageNode,
            onPressed: () => Navigator.of(context).push(_pageRoute(title: 'First')),
            child: const Text('Open page'),
          ),
          // The shape of HubSection's "View all".
          TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => HubDetailScreen(
                  hub: MediaHub(
                    id: 'continue_watching',
                    title: 'Recently Added',
                    type: 'movie',
                    items: [
                      for (var i = 0; i < 3; i++)
                        testMediaItem(id: 'movie_$i', backend: MediaBackend.jellyfin, title: 'Movie $i'),
                    ],
                  ),
                ),
              ),
            ),
            child: const Text('Open view all'),
          ),
          TextButton(
            onPressed: () => Navigator.push(
              context,
              mediaDetailRoute(
                metadata: testMediaItem(
                  id: 'movie_detail',
                  backend: MediaBackend.jellyfin,
                  kind: MediaKind.movie,
                  title: 'Detail Movie',
                  summary: 'A page that should sit beside the rail.',
                ),
              ),
            ),
            child: const Text('Open details'),
          ),
        ],
      ),
    );
  }
}

class _LibraryTab extends StatelessWidget {
  const _LibraryTab({required this.contentNode});

  final FocusNode contentNode;

  @override
  Widget build(BuildContext context) {
    return Material(
      child: Column(
        children: [
          const Text('Library tab'),
          TextButton(focusNode: contentNode, onPressed: () {}, child: const Text('Library item')),
        ],
      ),
    );
  }
}

/// A content page: two buttons in a row (the left one starts focused), a text
/// field, a hosted sheet, and a route-observer subscription like media
/// details'.
class _TestPage extends StatefulWidget {
  const _TestPage({required this.title, this.handlesBack = false});

  final String title;
  final bool handlesBack;

  @override
  State<_TestPage> createState() => _TestPageState();
}

class _TestPageState extends State<_TestPage> with RouteAware {
  final leftNode = FocusNode(debugLabel: 'page-left');
  final rightNode = FocusNode(debugLabel: 'page-right');
  final fieldNode = FocusNode(debugLabel: 'page-field');
  final events = <String>[];
  RouteObserver<PageRoute<dynamic>>? _observer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final observer = routeObserverOf(context);
    if (observer == _observer) return;
    _observer?.unsubscribe(this);
    _observer = observer..subscribe(this, ModalRoute.of(context)! as PageRoute<dynamic>);
  }

  @override
  void dispose() {
    _observer?.unsubscribe(this);
    leftNode.dispose();
    rightNode.dispose();
    fieldNode.dispose();
    super.dispose();
  }

  @override
  void didPushNext() => events.add('didPushNext');

  @override
  void didPopNext() => events.add('didPopNext');

  @override
  Widget build(BuildContext context) {
    Widget page = OverlaySheetHost(
      child: Builder(
        builder: (hostContext) => Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title),
              Row(
                children: [
                  TextButton(focusNode: leftNode, autofocus: true, onPressed: () {}, child: const Text('Left')),
                  const SizedBox(width: 40),
                  TextButton(focusNode: rightNode, onPressed: () {}, child: const Text('Right')),
                ],
              ),
              SizedBox(width: 300, child: TextField(focusNode: fieldNode)),
              TextButton(
                onPressed: () => OverlaySheetController.of(hostContext).show<void>(
                  builder: (_) => const Padding(padding: EdgeInsets.all(24), child: Text('Sheet body')),
                ),
                child: const Text('Show sheet'),
              ),
            ],
          ),
        ),
      ),
    );
    if (widget.handlesBack) {
      page = Focus(onKeyEvent: (_, event) => handleBackKeyNavigation(context, event), child: page);
    }
    return page;
  }
}
